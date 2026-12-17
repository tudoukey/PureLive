import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/hongguo_gateway.dart';
import 'package:swipe_flow/features/hongguo/hongguo_account_page.dart';
import 'package:swipe_flow/features/hongguo/hongguo_cover.dart';
import 'package:swipe_flow/features/hongguo/hongguo_feed.dart';
import 'package:swipe_flow/features/hongguo/hongguo_marks.dart';
import 'package:swipe_flow/features/hongguo/hongguo_player_page.dart';
import 'package:swipe_flow/features/hongguo/hongguo_series_page.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:swipe_flow/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_flow/shared/adaptive/glass_app_bar.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// Hongguo short dramas (stage 2, Android only). Opens straight into
/// the clip feed like the Douyin feed: one highlight preview per
/// series, swiping moves to another series' clip, and tapping through
/// opens the full series. There is no upstream clip/algorithm feed
/// endpoint, so the feed is assembled locally from the recommended
/// series list with on-device affinity ranking (see hongguo_feed.dart).
/// The browse grid (discover channels, rank boards, search, follows)
/// is one overlay tap away. All anonymous through the local hg-bridge
/// gateway.
class HongguoPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<HongguoPage> createState() => _HongguoPageState();
}

enum _Tab { discover, rank, followed }

class _HongguoPageState extends ConsumerState<HongguoPage> {
  _Tab _tab = _Tab.discover;
  String _channel = HongguoChannels.recommend;
  List<HgSeries> _items = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  List<HgRankContent> _rankContents = const [];
  String _rankContent = '';
  String _rankBoard = '';
  List<HgRankItem> _rankItems = const [];
  String? _rankCursor;
  bool _rankHasMore = false;

  List<HgSeries> _followed = const [];
  String? _selectedId;

  /// Clip feed: previews built so far, the ranked series still queued
  /// to become clips, and the discover cursor for more candidates.
  List<HongguoClip> _clips = const [];
  List<HgSeries> _clipQueue = const [];
  String? _clipCursor;
  bool _clipHasMore = false;
  bool _clipLoadingMore = false;
  bool _feedLoading = true;
  bool _browsing = false;
  Map<String, double> _affinity = {};
  Set<String> _seen = {};
  final Set<String> _clipIds = {};

  HongguoGatewayClient get _client => ref.read(hongguoGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadFeed());
    unawaited(_loadDiscover(reset: true));
  }

  /// Opening Hongguo plays at once: the clip feed, assembled from the
  /// recommended series list and ranked by on-device affinity.
  /// Failure falls back to the browse grid with its retry.
  Future<void> _loadFeed() async {
    try {
      _affinity = await HongguoMarks.clipAffinity(ref);
      _seen = await HongguoMarks.clipSeen(ref);
      // Signed in: favorites/cloud-history categories and tags add
      // account affinity on top of the on-device signals. Upstream
      // has no algorithmic feed even for accounts, so this weighting
      // is how the account shapes the local clip feed.
      try {
        final signals = await _client.accountSignals();
        final account = hongguoAccountAffinity(favorites: signals.favorites, history: signals.history, reservations: signals.reservations);
        for (final entry in account.entries) {
          _affinity[entry.key] = (_affinity[entry.key] ?? 0) + entry.value;
        }
      } on Object {
        // Signed out or account API unavailable: local signals only.
      }
      final page = await _client.discover(channel: HongguoChannels.recommend);
      if (page.items.isEmpty) throw StateError('no recommendations');
      _clipCursor = page.cursor;
      _clipHasMore = page.hasMore;
      _clipQueue = hongguoRankClips(page.items, affinity: _affinity, seen: _seen);
      await _buildClips(5);
      if (_clips.isEmpty) throw StateError('no clips');
      if (mounted) setState(() => _feedLoading = false);
    } on Object {
      if (mounted) {
        setState(() {
          _feedLoading = false;
          _browsing = true;
        });
      }
    }
  }

  /// Turns the next [count] queued series into playable clips.
  Future<void> _buildClips(int count) async {
    final batch = <HgSeries>[];
    while (batch.length < count && _clipQueue.isNotEmpty) {
      final series = _clipQueue.first;
      _clipQueue = _clipQueue.sublist(1);
      if (_clipIds.add(series.id)) batch.add(series);
    }
    if (batch.isEmpty) return;
    final details = await Future.wait([
      for (final series in batch)
        _client.series(series.id).then<HgSeriesDetail?>((detail) => detail, onError: (Object _) => null),
    ]);
    final built = [
      for (final detail in details)
        if (detail != null && detail.episodes.isNotEmpty)
          HongguoClip(detail: detail, position: hongguoClipPosition(detail)),
    ];
    if (!mounted) return;
    setState(() => _clips = [..._clips, ...built]);
  }

  /// Nearing the feed's end: build more clips, fetching the next
  /// recommended page when the queue runs dry.
  Future<void> _loadMoreClips() async {
    if (_clipLoadingMore) return;
    _clipLoadingMore = true;
    try {
      if (_clipQueue.isEmpty && _clipHasMore) {
        final page = await _client.discover(channel: HongguoChannels.recommend, cursor: _clipCursor);
        _clipCursor = page.cursor;
        _clipHasMore = page.hasMore;
        _clipQueue = hongguoRankClips(page.items, affinity: _affinity, seen: _seen);
      }
      await _buildClips(5);
    } on Object {
      // The feed simply ends; browsing still works.
    } finally {
      _clipLoadingMore = false;
    }
  }

  void _onClipSignal(HgSeries series, Duration dwell, bool entered) {
    _seen = {..._seen, series.id};
    unawaited(
      HongguoMarks.recordClipSignal(ref, series, dwell: dwell, entered: entered).then((affinity) {
        _affinity = affinity;
        _clipQueue = hongguoRankClips(_clipQueue, affinity: _affinity, seen: _seen);
      }).catchError((Object _) {}),
    );
  }

  Future<void> _watchSeries(HgSeriesDetail detail) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: detail.series.id)),
    );
  }

  Future<void> _loadDiscover({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _cursor = null;
        _error = null;
      }
    });
    try {
      final page = await _client.discover(channel: _channel, cursor: reset ? null : _cursor);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is HongguoGatewayException ? e.message : '$e';
      });
    }
  }

  Future<void> _loadRank({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _rankItems = const [];
        _rankCursor = null;
        _error = null;
      }
    });
    try {
      final rank = await _client.rank(content: _rankContent, board: _rankBoard, cursor: reset ? null : _rankCursor);
      if (!mounted) return;
      setState(() {
        if (rank.contents.isNotEmpty) _rankContents = rank.contents;
        _rankItems = reset ? rank.page.items : [..._rankItems, ...rank.page.items];
        _rankCursor = rank.page.cursor;
        _rankHasMore = rank.page.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is HongguoGatewayException ? e.message : '$e';
      });
    }
  }

  Future<void> _loadFollowed() async {
    final followed = await HongguoMarks.followed(ref);
    if (mounted) setState(() => _followed = followed);
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    switch (tab) {
      case _Tab.discover:
        if (_items.isEmpty) unawaited(_loadDiscover(reset: true));
      case _Tab.rank:
        if (_rankItems.isEmpty) unawaited(_loadRank(reset: true));
      case _Tab.followed:
        unawaited(_loadFollowed());
    }
  }

  /// Opens the account page; when the sign-in state changed, rebuilds
  /// the clip feed so account affinity applies at once.
  Future<void> _openAccount() async {
    final changed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const HongguoAccountPage()));
    if (changed != true || !mounted) return;
    setState(() {
      _clips = const [];
      _clipQueue = const [];
      _clipIds.clear();
      _clipCursor = null;
      _clipHasMore = false;
      _feedLoading = true;
      _browsing = false;
    });
    await _loadFeed();
  }

  void _openSeries(String id) {
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selectedId = id);
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: id))).then((_) {
        if (_tab == _Tab.followed) unawaited(_loadFollowed());
      }),
    );
  }

  void _closeDetail() {
    setState(() => _selectedId = null);
    if (_tab == _Tab.followed) unawaited(_loadFollowed());
  }

  @override
  Widget build(BuildContext context) {
    if (!_browsing) {
      if (_clips.isNotEmpty) {
        return HongguoPlayerPage.clips(
          key: const ValueKey('hongguo-clip-feed'),
          clips: _clips,
          onBrowse: () => setState(() => _browsing = true),
          onWatchSeries: _watchSeries,
          onClipSignal: _onClipSignal,
          onNeedMoreClips: () => unawaited(_loadMoreClips()),
        );
      }
      if (_feedLoading) {
        return const Scaffold(
          backgroundColor: OnVideoColors.ground,
          body: Center(child: CircularProgressIndicator()),
        );
      }
    }
    final glass = vodGlassTopBarEnabled(ref);
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        title: Text(i18n('hongguo_title')),
        actions: [
          if (_clips.isNotEmpty)
            IconButton(
              icon: const Icon(AppIcons.vodCatalog),
              tooltip: i18n('hongguo_back_to_feed'),
              onPressed: () => setState(() => _browsing = false),
            ),
          IconButton(
            icon: const Icon(AppIcons.account),
            tooltip: i18n('hongguo_account'),
            onPressed: () => unawaited(_openAccount()),
          ),
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('hongguo_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const HongguoSearchPage())),
          ),
        ],
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: AdaptiveListDetail(
          list: Column(
            children: [
              SegmentedButton<_Tab>(
                segments: [
                  ButtonSegment(value: _Tab.discover, label: Text(i18n('hongguo_tab_discover'))),
                  ButtonSegment(value: _Tab.rank, label: Text(i18n('hongguo_tab_rank'))),
                  ButtonSegment(value: _Tab.followed, label: Text(i18n('hongguo_tab_followed'))),
                ],
                selected: {_tab},
                onSelectionChanged: (selection) => _selectTab(selection.single),
              ),
              if (_tab == _Tab.discover)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    children: [
                      for (final channel in HongguoChannels.all)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(channel),
                            selected: channel == _channel,
                            onSelected: (_) {
                              setState(() => _channel = channel);
                              unawaited(_loadDiscover(reset: true));
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              if (_tab == _Tab.rank && _rankContents.isNotEmpty) _rankBoards(),
              Expanded(child: _body()),
            ],
          ),
          detail: _selectedId == null ? null : HongguoSeriesPage(key: ValueKey(_selectedId), seriesId: _selectedId!),
          onCloseDetail: _closeDetail,
        ),
      ),
    );
  }

  Widget _rankBoards() {
    final content = _rankContents.where((c) => c.id == _rankContent).firstOrNull ?? _rankContents.first;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          for (final board in content.boards)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(board.name),
                selected: board.id == _rankBoard || (_rankBoard.isEmpty && board.selected),
                onSelected: (_) {
                  setState(() {
                    _rankContent = content.id;
                    _rankBoard = board.id;
                  });
                  unawaited(_loadRank(reset: true));
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_tab == _Tab.followed) {
      if (_followed.isEmpty) return Center(child: Text(i18n('hongguo_followed_empty')));
      return _seriesGrid(_followed, hasMore: false, onMore: null);
    }
    if (_loading && _items.isEmpty && _rankItems.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => unawaited(_tab == _Tab.rank ? _loadRank(reset: true) : _loadDiscover(reset: true)),
              child: Text(i18n('retry')),
            ),
          ],
        ),
      );
    }
    if (_tab == _Tab.rank) {
      if (_rankItems.isEmpty) return Center(child: Text(i18n('hongguo_empty')));
      return ListView.builder(
        itemCount: _rankItems.length + (_rankHasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _rankItems.length) {
            return TextButton(
              onPressed: _loading ? null : () => unawaited(_loadRank()),
              child: Text(i18n('load_more')),
            );
          }
          final item = _rankItems[index];
          return ListTile(
            leading: SizedBox(width: 48, height: 64, child: HongguoCover(url: item.coverUrl)),
            title: Text('${item.position}. ${item.title}'),
            subtitle: Text(
              [
                if (item.score.isNotEmpty) item.score,
                if (item.actor.isNotEmpty) item.actor,
                if (item.episodeCount > 0) i18n('hongguo_episodes', args: {'count': '${item.episodeCount}'}),
              ].join(' · '),
            ),
            onTap: () => _openSeries(item.seriesId),
          );
        },
      );
    }
    if (_items.isEmpty) return Center(child: Text(i18n('hongguo_empty')));
    return _seriesGrid(_items, hasMore: _hasMore, onMore: _loading ? null : () => unawaited(_loadDiscover()));
  }

  Widget _seriesGrid(List<HgSeries> items, {required bool hasMore, required VoidCallback? onMore}) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 0.52,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                HongguoSeriesCard(series: items[index], onTap: () => _openSeries(items[index].id)),
          ),
        ),
        if (hasMore)
          SliverToBoxAdapter(
            child: TextButton(onPressed: onMore, child: Text(i18n('load_more'))),
          ),
      ],
    );
  }
}

/// One series card: cover, title, score/status line.
class HongguoSeriesCard extends StatelessWidget {
  /// Creates a card.
  const new({required this.series, required this.onTap, super.key});

  /// The series.
  final HgSeries series;

  /// Opens the series.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: HongguoCover(url: series.coverUrl),
            ),
          ),
          const SizedBox(height: 6),
          Text(series.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            [
              if (series.score.isNotEmpty) series.score,
              if (series.displayStatus.isNotEmpty) series.displayStatus,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Search page: hot words first, then keyword results.
class HongguoSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<HongguoSearchPage> createState() => _HongguoSearchPageState();
}

class _HongguoSearchPageState extends ConsumerState<HongguoSearchPage> {
  final TextEditingController _query = TextEditingController();
  HgHotSearch? _hot;
  List<HgSeries> _items = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  HongguoGatewayClient get _client => ref.read(hongguoGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadHot());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadHot() async {
    try {
      final hot = await _client.hotSearch();
      if (mounted) setState(() => _hot = hot);
    } on Object {
      // Search still works without the hot list.
    }
  }

  Future<void> _search({bool reset = true}) async {
    final query = _query.text.trim();
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _searched = true;
      if (reset) {
        _items = const [];
        _cursor = null;
        _error = null;
      }
    });
    try {
      final page = await _client.search(query, cursor: reset ? null : _cursor);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is HongguoGatewayException ? e.message : '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: i18n('hongguo_search_hint'), border: InputBorder.none),
          onSubmitted: (_) => unawaited(_search()),
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('hongguo_search'),
            onPressed: () => unawaited(_search()),
          ),
        ],
      ),
      body: _searched ? _results() : _hotWords(),
    );
  }

  Widget _hotWords() {
    final hot = _hot;
    if (hot == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (hot.guesses.isNotEmpty) ...[
          Text(i18n('hongguo_hot_guesses'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final guess in hot.guesses)
                ActionChip(
                  label: Text(guess),
                  onPressed: () {
                    _query.text = guess;
                    unawaited(_search());
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        for (final board in hot.boards) ...[
          Text(board.name, style: Theme.of(context).textTheme.titleMedium),
          for (final word in board.items)
            ListTile(
              title: Text(word.word),
              trailing: Text(word.score),
              onTap: () {
                if (word.seriesId.isNotEmpty) {
                  Navigator.of(context)
                      .push<void>(MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: word.seriesId)));
                } else {
                  _query.text = word.word;
                  unawaited(_search());
                }
              },
            ),
        ],
      ],
    );
  }

  Widget _results() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => unawaited(_search()), child: Text(i18n('retry'))),
          ],
        ),
      );
    }
    if (_items.isEmpty) return Center(child: Text(i18n('hongguo_empty')));
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 0.52,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: _items.length,
            itemBuilder: (context, index) => HongguoSeriesCard(
              series: _items[index],
              onTap: () =>
                  Navigator.of(context)
                      .push<void>(MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: _items[index].id))),
            ),
          ),
        ),
        if (_hasMore)
          SliverToBoxAdapter(
            child: TextButton(
              onPressed: _loading ? null : () => unawaited(_search(reset: false)),
              child: Text(i18n('load_more')),
            ),
          ),
      ],
    );
  }
}
