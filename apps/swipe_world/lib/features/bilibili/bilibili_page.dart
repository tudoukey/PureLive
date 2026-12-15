import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/features/bilibili/bilibili_detail_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_mine_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_search_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// Bilibili on-demand home (stage 3, Android only): recommended feed,
/// popular, home partitions and ranking boards, with search and the
/// account page in the app bar. All through the local rust-core gateway.
class BilibiliPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<BilibiliPage> createState() => _BilibiliPageState();
}

enum _Tab { recommend, popular, partitions, ranking }

class _BilibiliPageState extends ConsumerState<BilibiliPage> {
  _Tab _tab = _Tab.recommend;
  List<BiliVideo> _items = const [];
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  int _recommendIdx = 0;
  int _page = 1;
  List<BiliPartition> _homePartitions = const [];
  List<BiliPartition> _rankCategories = const [];
  int _tid = 0;
  int _rid = 0;
  BiliAuthStatus? _auth;
  BiliVideo? _selected;

  BilibiliGatewayClient get _client => ref.read(bilibiliGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
    unawaited(_loadPartitions());
    unawaited(_loadAuth());
  }

  Future<void> _loadPartitions() async {
    try {
      final partitions = await _client.partitions();
      if (!mounted) return;
      setState(() {
        _homePartitions = [
          for (final p in partitions.home)
            if (p.id != 0) p,
        ];
        _rankCategories = partitions.rank;
        if (_tid == 0 && _homePartitions.isNotEmpty) _tid = _homePartitions.first.id;
      });
    } on Object {
      // The partition/ranking tabs stay empty until a retry loads them.
    }
  }

  Future<void> _loadAuth() async {
    try {
      final auth = await _client.authStatus();
      if (mounted) setState(() => _auth = auth);
    } on Object {
      // The account button keeps its signed-out look.
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _page = 1;
        _error = null;
      }
    });
    try {
      final (items, hasMore) = switch (_tab) {
        _Tab.recommend => (await _client.recommend(idx: ++_recommendIdx), true),
        _Tab.popular => await _paged(_client.popular(page: _page)),
        _Tab.partitions => await _paged(_client.region(_tid, page: _page)),
        _Tab.ranking => (await _client.ranking(rid: _rid), false),
      };
      if (!mounted) return;
      setState(() {
        _items = reset ? items : [..._items, ...items];
        _hasMore = hasMore && items.isNotEmpty;
        if (!reset || _tab == _Tab.popular || _tab == _Tab.partitions) _page++;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = biliErrorText(e);
      });
    }
  }

  Future<(List<BiliVideo>, bool)> _paged(Future<BiliPageResult<BiliVideo>> future) async {
    final page = await future;
    return (page.items, page.hasMore);
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    if ((tab == _Tab.partitions && _homePartitions.isEmpty) || (tab == _Tab.ranking && _rankCategories.isEmpty)) {
      unawaited(_loadPartitions().then((_) => _load(reset: true)));
    } else {
      unawaited(_load(reset: true));
    }
  }

  void _openVideo(BiliVideo video) {
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selected = video);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BilibiliDetailPage(bvid: video.bvid, cid: video.cid),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    final glass = vodGlassTopBarEnabled(ref);
    final selected = _selected;
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        title: Text(i18n('bilibili_vod_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('bilibili_vod_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const BilibiliSearchPage())),
          ),
          IconButton(
            icon: auth != null && auth.loggedIn
                ? CircleAvatar(
                    radius: 14,
                    child: ClipOval(child: BilibiliImage(url: auth.account.avatar)),
                  )
                : const Icon(AppIcons.account),
            tooltip: i18n('bilibili_vod_mine'),
            onPressed: () =>
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => const BilibiliMinePage()))
                    .then((_) => _loadAuth()),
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
                  ButtonSegment(value: _Tab.recommend, label: Text(i18n('bilibili_vod_tab_recommend'))),
                  ButtonSegment(value: _Tab.popular, label: Text(i18n('bilibili_vod_tab_popular'))),
                  ButtonSegment(value: _Tab.partitions, label: Text(i18n('bilibili_vod_tab_partitions'))),
                  ButtonSegment(value: _Tab.ranking, label: Text(i18n('bilibili_vod_tab_ranking'))),
                ],
                selected: {_tab},
                onSelectionChanged: (selection) => _selectTab(selection.single),
              ),
              if (_tab == _Tab.partitions && _homePartitions.isNotEmpty)
                _chips(_homePartitions, _tid, (id) {
                  setState(() => _tid = id);
                  unawaited(_load(reset: true));
                }),
              if (_tab == _Tab.ranking && _rankCategories.isNotEmpty)
                _chips(_rankCategories, _rid, (id) {
                  setState(() => _rid = id);
                  unawaited(_load(reset: true));
                }),
              Expanded(child: _body()),
            ],
          ),
          detail: selected == null
              ? null
              : BilibiliDetailPage(key: ValueKey(selected.bvid), bvid: selected.bvid, cid: selected.cid),
          onCloseDetail: () => setState(() => _selected = null),
        ),
      ),
    );
  }

  Widget _chips(List<BiliPartition> partitions, int selected, void Function(int id) onSelect) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          for (final partition in partitions)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(partition.name),
                selected: partition.id == selected,
                onSelected: (_) => onSelect(partition.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return BilibiliErrorView(message: error, onRetry: () => unawaited(_load(reset: true)));
    }
    if (_items.isEmpty) return Center(child: Text(i18n('bilibili_vod_empty')));
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: BilibiliVideoGrid(
        videos: _items,
        onTap: _openVideo,
        hasMore: _hasMore,
        onMore: _loading ? null : () => unawaited(_load()),
      ),
    );
  }
}
