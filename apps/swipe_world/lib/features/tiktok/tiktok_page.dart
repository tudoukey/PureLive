import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/overseas_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/overseas_marks.dart';
import 'package:swipe_world/shared/vod_history/vod_history.dart';

/// TikTok on-demand (stage 4, Android only): visitor recommendation feed
/// with vertical swipe playback, search, author pages and comments.
/// Anonymous by design — the official page runs in an isolated guest
/// profile, so there is no account login; collect/watch-later marks stay
/// on device. Network follows the app's per-site proxy route.
class TikTokPage extends ConsumerStatefulWidget {
  /// Creates the feed page, optionally seeded with [initial] videos
  /// (search/author results) starting at [initialIndex].
  const new({this.initial = const [], this.initialIndex = 0, super.key});

  /// Seed videos; empty loads the recommendation feed.
  final List<TtVideo> initial;

  /// First shown seed index.
  final int initialIndex;

  @override
  ConsumerState<TikTokPage> createState() => _TikTokPageState();
}

class _TikTokPageState extends ConsumerState<TikTokPage> {
  List<TtVideo> _items = const [];
  int? _nextOffset;
  bool _loading = false;
  String? _error;
  final Set<String> _seen = {};
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  TikTokVodClient? get _client => ref.read(tiktokVodProvider);
  bool get _seeded => widget.initial.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_seeded) {
      _items = widget.initial;
      _seen.addAll(_items.map((v) => v.id));
    } else {
      unawaited(_load(reset: true));
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading || _seeded) return;
    final client = _client;
    if (client == null) {
      setState(() => _error = i18n('tiktok_vod_unavailable'));
      return;
    }
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _seen.clear();
        _index = 0;
        _nextOffset = null;
        _error = null;
      }
    });
    try {
      final page = await client.feed(offset: reset ? 0 : (_nextOffset ?? 0));
      if (!mounted) return;
      setState(() {
        _items = [
          ..._items,
          for (final v in page.items)
            if (_seen.add(v.id)) v,
        ];
        _nextOffset = page.nextOffset;
        _loading = false;
        if (_items.isEmpty) _error = i18n('tiktok_vod_empty');
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) _error = overseasErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OnVideoColors.ground,
      body: Stack(
        children: [
          if (_items.isEmpty)
            Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _error ?? i18n('tiktok_vod_empty'),
                            style: const TextStyle(color: OnVideoColors.foreground),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: () => unawaited(_load(reset: true)), child: Text(i18n('retry'))),
                        ],
                      ),
                    ),
            )
          else
            AdaptiveFeedFrame(
              child: PageView.builder(
                controller: _pages,
                scrollDirection: Axis.vertical,
                itemCount: _items.length,
                onPageChanged: (index) {
                  setState(() => _index = index);
                  if (!_seeded && _nextOffset != null && index >= _items.length - 3) unawaited(_load());
                },
                itemBuilder: (context, index) =>
                    _FeedItem(key: ValueKey(_items[index].id), video: _items[index], active: index == _index),
              ),
            ),
          SafeArea(
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(AppIcons.back, color: OnVideoColors.foreground),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: Text(
                    i18n('tiktok_vod_title'),
                    style: const TextStyle(color: OnVideoColors.foreground, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(AppIcons.search, color: OnVideoColors.foreground),
                  tooltip: i18n('tiktok_vod_search'),
                  onPressed: () =>
                      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const TikTokSearchPage())),
                ),
                IconButton(
                  icon: const Icon(AppIcons.account, color: OnVideoColors.foreground),
                  tooltip: i18n('tiktok_vod_guest'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(i18n('tiktok_vod_guest')),
                      content: Text(i18n('tiktok_vod_guest_desc')),
                      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(i18n('confirm')))],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedItem extends ConsumerStatefulWidget {
  const new({required this.video, required this.active, super.key});
  final TtVideo video;
  final bool active;
  @override
  ConsumerState<_FeedItem> createState() => _FeedItemState();
}

class _FeedItemState extends ConsumerState<_FeedItem> {
  PlaybackSession? _session;
  bool _markedCollect = false;
  bool _markedLater = false;
  String? _playError;

  @override
  void initState() {
    super.initState();
    if (widget.active) unawaited(_open());
    unawaited(_loadMarks());
  }

  @override
  void didUpdateWidget(_FeedItem old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      unawaited(_open());
    } else if (!widget.active && old.active) {
      unawaited(_session?.pause());
    }
  }

  Future<void> _open() async {
    final client = ref.read(tiktokVodProvider);
    if (client == null) return;
    try {
      final parts = await client.playParts(widget.video);
      final quality = parts.firstOrNull?.qualities.firstOrNull;
      if (!mounted || quality == null) return;
      final session = _session ??= ref.read(playbackSessionFactoryProvider)();
      await session.open(
        PlaybackRequest(
          site: 'tiktok',
          plan: PlaybackPlan.of(
            LivePlayUrlResolution.lines([LivePlayLine(quality.url, headers: quality.headers)]),
            onDemand: true,
          ),
        ),
      );
      if (mounted) setState(() => _playError = null);
      // Unified history: anonymous client, so the record stays local.
      unawaited(
        VodHistoryStore.recordOverseas(
          ref.read(storeProvider).database,
          'tiktok',
          widget.video.id,
          widget.video.toJson(),
        ).catchError((Object _) {}),
      );
    } on Object catch (e) {
      if (mounted) setState(() => _playError = overseasErrorText(e));
    }
  }

  Future<void> _loadMarks() async {
    try {
      final collect = await OverseasMarks.isMarked(ref, 'collect', 'tiktok', widget.video.id);
      final later = await OverseasMarks.isMarked(ref, 'later', 'tiktok', widget.video.id);
      if (mounted) {
        setState(() {
          _markedCollect = collect;
          _markedLater = later;
        });
      }
    } on Object {
      // Marks are optional decoration on the feed.
    }
  }

  Future<void> _toggleMark(String kind) async {
    final marked = await OverseasMarks.toggle(ref, kind, 'tiktok', widget.video.id, widget.video.toJson());
    if (!mounted) return;
    setState(() {
      if (kind == 'collect') _markedCollect = marked;
      if (kind == 'later') _markedLater = marked;
    });
  }

  @override
  void dispose() {
    unawaited(_session?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_session case final session?)
          LiveVideoView(session: session)
        else if (video.cover.isNotEmpty)
          Image.network(video.cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        if (_playError case final error?)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error,
                    style: const TextStyle(color: OnVideoColors.foreground),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => unawaited(_open()), child: Text(i18n('retry'))),
                ],
              ),
            ),
          ),
        Positioned(
          left: 12,
          right: 76,
          bottom: 24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () =>
                    Navigator.of(context)
                        .push<void>(MaterialPageRoute(builder: (_) => TikTokAuthorPage(username: video.username))),
                child: Text(
                  '@${video.username}',
                  style: const TextStyle(color: OnVideoColors.foreground, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                video.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: OnVideoColors.foreground),
              ),
            ],
          ),
        ),
        Positioned(
          right: 8,
          bottom: 24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Action(icon: AppIcons.followHeart, label: overseasCount(video.likes), onTap: () {}),
              _Action(
                icon: AppIcons.comment,
                label: overseasCount(video.comments),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => _CommentsSheet(video: video),
                ),
              ),
              _Action(
                icon: _markedCollect ? AppIcons.homeFavoritesSelected : AppIcons.homeFavorites,
                label: i18n('tiktok_vod_collect'),
                onTap: () => unawaited(_toggleMark('collect')),
              ),
              _Action(
                icon: AppIcons.watchHistory,
                label: i18n('tiktok_vod_later'),
                active: _markedLater,
                onTap: () => unawaited(_toggleMark('later')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const new({required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        IconButton(
          icon: Icon(icon, color: active ? OnVideoColors.foreground : OnVideoColors.secondary),
          onPressed: onTap,
        ),
        Text(label, style: const TextStyle(color: OnVideoColors.foreground)),
      ],
    ),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  const new({required this.video});
  final TtVideo video;
  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  List<TtComment> _items = const [];
  int? _nextOffset;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    final client = ref.read(tiktokVodProvider);
    if (client == null) return;
    setState(() => _loading = true);
    try {
      final page = await client.comments(widget.video, offset: reset ? 0 : (_nextOffset ?? 0));
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _nextOffset = page.nextOffset;
        _loading = false;
        _error = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = overseasErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.65,
    child: Column(
      children: [
        ListTile(title: Text(i18n('tiktok_vod_comments'))),
        Expanded(
          child: _loading && _items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _items.isEmpty
              ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_load(reset: true)))
              : _items.isEmpty
              ? Center(child: Text(i18n('tiktok_vod_no_comments')))
              : ListView.builder(
                  itemCount: _items.length + (_nextOffset != null ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _items.length) {
                      return TextButton(
                        onPressed: _loading ? null : () => unawaited(_load()),
                        child: Text(i18n('load_more')),
                      );
                    }
                    final comment = _items[index];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundImage: comment.avatar.isEmpty ? null : NetworkImage(comment.avatar),
                      ),
                      title: Text(comment.author.isEmpty ? '@${comment.username}' : comment.author),
                      subtitle: Text(comment.text),
                      trailing: Text(overseasCount(comment.likes)),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}

/// TikTok keyword search; tapping a result opens the swipe feed there.
class TikTokSearchPage extends ConsumerStatefulWidget {
  /// Creates the search page.
  const new({super.key});
  @override
  ConsumerState<TikTokSearchPage> createState() => _TikTokSearchPageState();
}

class _TikTokSearchPageState extends ConsumerState<TikTokSearchPage> {
  final _controller = TextEditingController();
  List<TtVideo> _items = const [];
  int? _nextOffset;
  bool _loading = false;
  String? _error;
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search({bool reset = false}) async {
    final client = ref.read(tiktokVodProvider);
    final query = reset ? _controller.text.trim() : _query;
    if (client == null || query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _query = query;
      if (reset) {
        _items = const [];
        _nextOffset = null;
        _error = null;
      }
    });
    try {
      final page = await client.search(query, offset: reset ? 0 : (_nextOffset ?? 0));
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _nextOffset = page.nextOffset;
        _loading = false;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = overseasErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: i18n('tiktok_vod_search_hint'), border: InputBorder.none),
        onSubmitted: (_) => unawaited(_search(reset: true)),
      ),
      actions: [IconButton(icon: const Icon(AppIcons.search), onPressed: () => unawaited(_search(reset: true)))],
    ),
    body: _loading && _items.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : _error != null && _items.isEmpty
        ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_search(reset: true)))
        : _items.isEmpty
        ? Center(child: Text(i18n('tiktok_vod_empty')))
        : ListView.builder(
            itemCount: _items.length + (_nextOffset != null ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == _items.length) {
                return TextButton(
                  onPressed: _loading ? null : () => unawaited(_search()),
                  child: Text(i18n('load_more')),
                );
              }
              final video = _items[index];
              return ListTile(
                leading: SizedBox(
                  width: 56,
                  height: 72,
                  child: video.cover.isEmpty
                      ? const ColoredBox(color: OnVideoColors.scrim)
                      : Image.network(video.cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
                ),
                title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('@${video.username} · ♥ ${overseasCount(video.likes)}'),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => TikTokPage(initial: _items, initialIndex: index),
                  ),
                ),
              );
            },
          ),
  );
}

/// TikTok author page: profile header and posts grid.
class TikTokAuthorPage extends ConsumerStatefulWidget {
  /// Creates the author page for [username].
  const new({required this.username, super.key});

  /// `@username` without the `@`.
  final String username;
  @override
  ConsumerState<TikTokAuthorPage> createState() => _TikTokAuthorPageState();
}

class _TikTokAuthorPageState extends ConsumerState<TikTokAuthorPage> {
  TtAuthor? _author;
  List<TtVideo> _items = const [];
  int? _nextOffset;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    final client = ref.read(tiktokVodProvider);
    if (client == null) return;
    setState(() => _loading = true);
    try {
      final result = await client.author(widget.username, offset: reset ? 0 : (_nextOffset ?? 0));
      if (!mounted) return;
      setState(() {
        _author = result.author;
        _items = reset ? result.page.items : [..._items, ...result.page.items];
        _nextOffset = result.page.nextOffset;
        _loading = false;
        _error = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = overseasErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final author = _author;
    return Scaffold(
      appBar: AppBar(title: Text(author?.name ?? '@${widget.username}')),
      body: Column(
        children: [
          if (author != null)
            ListTile(
              leading: CircleAvatar(backgroundImage: author.avatar.isEmpty ? null : NetworkImage(author.avatar)),
              title: Text('${author.name} @${author.username}${author.verified ? ' ✓' : ''}'),
              subtitle: Text(
                '${i18n('tiktok_vod_followers')} ${overseasCount(author.followers)} · '
                '${i18n('tiktok_vod_likes')} ${overseasCount(author.likes)}'
                '${author.signature.isEmpty ? '' : '\n${author.signature}'}',
              ),
            ),
          Expanded(
            child: _loading && _items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _items.isEmpty
                ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_load(reset: true)))
                : _items.isEmpty
                ? Center(child: Text(i18n('tiktok_vod_empty')))
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      childAspectRatio: 0.75,
                    ),
                    itemCount: _items.length + (_nextOffset != null ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _items.length) {
                        return TextButton(
                          onPressed: _loading ? null : () => unawaited(_load()),
                          child: Text(i18n('load_more')),
                        );
                      }
                      final video = _items[index];
                      return GestureDetector(
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => TikTokPage(initial: _items, initialIndex: index),
                          ),
                        ),
                        child: video.cover.isEmpty
                            ? const ColoredBox(color: OnVideoColors.scrim)
                            : Image.network(
                                video.cover,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const ColoredBox(color: OnVideoColors.scrim),
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
