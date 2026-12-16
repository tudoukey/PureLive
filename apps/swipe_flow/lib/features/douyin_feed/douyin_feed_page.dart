import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/douyin_gateway.dart';
import 'package:swipe_flow/app/services.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:swipe_flow/platform/feed_fullscreen.dart';
import 'package:swipe_flow/platform/feed_seek_bar.dart';
import 'package:swipe_flow/features/account/platform_web_login.dart' show desktopFitScript;
import 'package:swipe_flow/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_flow/shared/in_app_web.dart';
import 'package:swipe_flow/shared/vod_history/vod_history.dart';
import 'package:vod_douyin/vod_douyin.dart';

/// Douyin short-video feed (stage 1): recommend/picks/following/friends
/// vertical swipe playback over the local rust-core gateway, with comments,
/// author pages and on-device collect/watch-later marks. Account lists
/// (liked/collected/history/later) read through the gateway after login;
/// the core has no write APIs, so collect/later marks stay local.
class DouyinFeedPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<DouyinFeedPage> createState() => _DouyinFeedPageState();
}

enum _Tab { feed, picks, following, friends, mine }

class _DouyinFeedPageState extends ConsumerState<DouyinFeedPage> {
  _Tab _tab = _Tab.feed;
  List<DyVideo> _items = const [];
  List<DyTab> _picksTabs = const [];
  int _picksTab = 0;
  int _picksPage = 1;
  String? _cursor;
  bool _loading = false;
  bool _needsLogin = false;
  String? _error;
  DyUser? _self;
  final Set<String> _seen = {};
  final PageController _pages = PageController();
  int _index = 0;
  final FeedFullscreen _fullscreen = FeedFullscreen();

  DouyinGatewayClient get _client => ref.read(douyinGatewayProvider);

  @override
  void initState() {
    super.initState();
    _fullscreen.addListener(_onFullscreen);
    unawaited(_load(reset: true));
    unawaited(_refreshSelf());
  }

  void _onFullscreen() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _fullscreen.removeListener(_onFullscreen);
    _fullscreen.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _refreshSelf() async {
    try {
      final self = await _client.self();
      if (mounted) setState(() => _self = self);
    } on Object {
      // Signed-out is the normal first-run state.
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _seen.clear();
        _index = 0;
        _cursor = null;
        _picksPage = 1;
        _needsLogin = false;
        _error = null;
      }
    });
    try {
      final fresh = switch (_tab) {
        _Tab.feed => await _client.feed(),
        _Tab.picks => await _loadPicks(reset: reset),
        _Tab.following => await _loadSocial('following'),
        _Tab.friends => await _loadSocial('friends'),
        _Tab.mine => await _loadMine(),
      };
      if (!mounted) return;
      setState(() {
        _items = [
          ..._items,
          for (final v in fresh)
            if (_seen.add(v.id)) v,
        ];
        _loading = false;
      });
    } on DouyinGatewayException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _needsLogin = e.needsLogin;
        _error = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<List<DyVideo>> _loadPicks({required bool reset}) async {
    final picks = await _client.picks(tab: _picksTab, page: reset ? null : _picksPage + 1, reset: reset);
    if (mounted && picks.tabs.isNotEmpty) setState(() => _picksTabs = picks.tabs);
    if (!reset) _picksPage += 1;
    return picks.items;
  }

  Future<List<DyVideo>> _loadSocial(String section) async {
    final page = await _client.social(section: section, cursor: _cursor ?? '0');
    _cursor = page.cursor;
    return page.items;
  }

  Future<List<DyVideo>> _loadMine() async {
    final self = _self ?? await _client.self();
    if (self == null) throw const DouyinGatewayException(401, 'login required');
    _self = self;
    final liked = await _client.userPosts(self.id, own: true, section: 'liked');
    return liked.items;
  }

  Future<void> _login() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _DouyinLoginPage()));
    if (saved == true && mounted) {
      await _refreshSelf();
      await _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullscreen = _fullscreen.active;
    final locked = _fullscreen.locked;
    return PopScope(
      canPop: !fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          // Leaving the feed stops playback at once.
          _fullscreen.stopAll();
        } else if (fullscreen) {
          unawaited(_fullscreen.exit());
        }
      },
      child: Scaffold(
      backgroundColor: OnVideoColors.ground,
      body: Stack(
        children: [
          if (_items.isEmpty)
            Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _needsLogin ? i18n('douyin_feed_login_needed') : (_error ?? i18n('douyin_feed_empty')),
                          style: const TextStyle(color: OnVideoColors.foreground),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        if (_needsLogin)
                          FilledButton(onPressed: _login, child: Text(i18n('douyin_feed_login')))
                        else
                          FilledButton(onPressed: () => unawaited(_load(reset: true)), child: Text(i18n('retry'))),
                      ],
                    ),
            )
          else
            AdaptiveFeedFrame(
              child: PageView.builder(
                controller: _pages,
                physics: locked ? const NeverScrollableScrollPhysics() : null,
                scrollDirection: Axis.vertical,
                itemCount: _items.length,
                onPageChanged: (index) {
                  setState(() => _index = index);
                  if (index >= _items.length - 3) unawaited(_load());
                },
                itemBuilder: (context, index) =>
                    _FeedItem(key: ValueKey(_items[index].id), video: _items[index], active: index == _index, fullscreen: _fullscreen),
              ),
            ),
          if (!fullscreen && !locked)
          SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(AppIcons.back, color: OnVideoColors.foreground),
                      onPressed: () {
                        _fullscreen.stopAll();
                        Navigator.of(context).maybePop();
                      },
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final tab in _Tab.values)
                              TextButton(
                                onPressed: () {
                                  setState(() => _tab = tab);
                                  unawaited(_load(reset: true));
                                },
                                child: Text(
                                  i18n(switch (tab) {
                                    _Tab.feed => 'douyin_feed_tab_feed',
                                    _Tab.picks => 'douyin_feed_tab_picks',
                                    _Tab.following => 'douyin_feed_tab_following',
                                    _Tab.friends => 'douyin_feed_tab_friends',
                                    _Tab.mine => 'douyin_feed_tab_mine',
                                  }),
                                  style: TextStyle(
                                    color: tab == _tab ? OnVideoColors.foreground : OnVideoColors.secondary,
                                    fontWeight: tab == _tab ? FontWeight.w600 : FontWeight.normal,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _self == null ? AppIcons.account : AppIcons.followedHeart,
                        color: OnVideoColors.foreground,
                      ),
                      tooltip: _self?.name ?? i18n('douyin_feed_login'),
                      onPressed: _login,
                    ),
                  ],
                ),
                if (_tab == _Tab.picks && _picksTabs.isNotEmpty)
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final tab in _picksTabs)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ChoiceChip(
                              label: Text(tab.name),
                              selected: tab.id == _picksTab,
                              onSelected: (_) {
                                setState(() => _picksTab = tab.id);
                                unawaited(_load(reset: true));
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (locked) ...[
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, onVerticalDragStart: (_) {}),
            ),
            Positioned(
              left: 8,
              top: MediaQuery.sizeOf(context).height * 0.45,
              child: IconButton(
                icon: const Icon(AppIcons.locked, color: OnVideoColors.foreground),
                tooltip: i18n('live_play_unlock'),
                style: IconButton.styleFrom(backgroundColor: OnVideoColors.lockBacking, shape: const CircleBorder()),
                onPressed: _fullscreen.unlock,
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// One Douyin video by id, for resuming from the unified history: the
/// gateway refetches fresh play URLs, then the feed item plays it.
class DouyinVideoPage extends ConsumerStatefulWidget {
  /// Creates the page for video [videoId].
  const new({required this.videoId, super.key});

  /// Aweme id.
  final String videoId;

  @override
  ConsumerState<DouyinVideoPage> createState() => _DouyinVideoPageState();
}

class _DouyinVideoPageState extends ConsumerState<DouyinVideoPage> {
  DyVideo? _video;
  String? _error;
  final FeedFullscreen _fullscreen = FeedFullscreen();

  @override
  void initState() {
    super.initState();
    _fullscreen.addListener(_onFullscreen);
    unawaited(_load());
  }

  void _onFullscreen() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _fullscreen.removeListener(_onFullscreen);
    _fullscreen.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final video = await ref.read(douyinGatewayProvider).video(widget.videoId);
      if (mounted) setState(() => _video = video);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e is DouyinGatewayException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final fullscreen = _fullscreen.active;
    final locked = _fullscreen.locked;
    return PopScope(
      canPop: !fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          // Leaving the feed stops playback at once.
          _fullscreen.stopAll();
        } else if (fullscreen) {
          unawaited(_fullscreen.exit());
        }
      },
      child: Scaffold(
      backgroundColor: OnVideoColors.ground,
      body: Stack(
        children: [
          if (video != null)
            AdaptiveFeedFrame(
              child: _FeedItem(key: ValueKey(video.id), video: video, active: true, fullscreen: _fullscreen),
            )
          else
            Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          style: const TextStyle(color: OnVideoColors.foreground),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => unawaited(_load()), child: Text(i18n('retry'))),
                      ],
                    ),
            ),
          if (!fullscreen && !locked)
          SafeArea(
            child: IconButton(
              icon: const Icon(AppIcons.back, color: OnVideoColors.foreground),
              onPressed: () {
                _fullscreen.stopAll();
                Navigator.of(context).maybePop();
              },
            ),
          ),
          if (locked) ...[
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, onVerticalDragStart: (_) {}),
            ),
            Positioned(
              left: 8,
              top: MediaQuery.sizeOf(context).height * 0.45,
              child: IconButton(
                icon: const Icon(AppIcons.locked, color: OnVideoColors.foreground),
                tooltip: i18n('live_play_unlock'),
                style: IconButton.styleFrom(backgroundColor: OnVideoColors.lockBacking, shape: const CircleBorder()),
                onPressed: _fullscreen.unlock,
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

class _FeedItem extends ConsumerStatefulWidget {
  const new({required this.video, required this.active, required this.fullscreen, super.key});

  final DyVideo video;
  final bool active;
  final FeedFullscreen fullscreen;

  @override
  ConsumerState<_FeedItem> createState() => _FeedItemState();
}

class _FeedItemState extends ConsumerState<_FeedItem> {
  PlaybackSession? _session;
  StreamSubscription<PlaybackState>? _states;
  bool _paused = false;
  bool _liked = false;
  bool _landscape = false;
  bool _stopped = false;
  bool _markedCollect = false;
  bool _markedLater = false;

  @override
  void initState() {
    super.initState();
    widget.fullscreen.addListener(_onFullscreenSignal);
    if (widget.active) unawaited(_open());
    unawaited(_loadMarks());
  }

  void _onFullscreenSignal() {
    if (widget.fullscreen.stopRequested) _stopNow();
  }

  /// Stops and releases the player immediately: leaving the feed must
  /// never leave audio or video playing behind the previous page.
  void _stopNow() {
    if (_stopped) return;
    _stopped = true;
    final session = _session;
    _session = null;
    if (session != null) {
      unawaited(session.pause());
      unawaited(session.stop());
      unawaited(session.dispose());
    }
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
    if (_stopped) return;
    try {
      final session = _session ??= ref.read(playbackSessionFactoryProvider)();
      _states ??= session.states.listen((state) {
        if (!mounted) return;
        final paused = state.status == PlaybackStatus.paused;
        final landscape = (state.aspectRatio ?? 0) > 1;
        if (paused != _paused || landscape != _landscape) {
          setState(() {
            _paused = paused;
            _landscape = landscape;
          });
          if (widget.active) unawaited(widget.fullscreen.retarget(landscape: landscape));
        }
      });
      final proxy = await ref.read(douyinGatewayProvider).playProxyUrl(widget.video.playUrl);
      if (!mounted || _stopped) return;
      await session.open(
        PlaybackRequest(
          site: 'douyin',
          plan: PlaybackPlan.of(LivePlayUrlResolution.lines([LivePlayLine(proxy)]), onDemand: true),
        ),
      );
      // Unified history: the account history list is gateway-side, so
      // the on-device record is written here (display data only).
      unawaited(
        VodHistoryStore.recordDouyin(ref.read(storeProvider).database, widget.video.id, {
          'desc': widget.video.desc,
          'author': widget.video.author,
          'authorId': widget.video.authorId,
          'cover': widget.video.cover,
          'durationMs': widget.video.durationMs,
        }).catchError((Object _) {}),
      );
    } on Object {
      // The cover stays up; swiping on retries with the next item.
    }
  }

  Future<void> _loadMarks() async {
    final StoreDatabase db;
    try {
      db = ref.read(storeProvider).database;
    } on Object {
      return;
    }
    final rows = await db.rows('SELECT kind FROM douyin_local_marks WHERE video_id = ?', [widget.video.id]);
    if (!mounted) return;
    setState(() {
      _markedCollect = rows.any((r) => r.read<String>('kind') == 'collect');
      _markedLater = rows.any((r) => r.read<String>('kind') == 'later');
    });
  }

  Future<void> _toggleMark(String kind) async {
    final db = ref.read(storeProvider).database;
    final marked = kind == 'collect' ? _markedCollect : _markedLater;
    await db.write({StoreTables.douyinLocalMarks}, () async {
      if (marked) {
        await db.run('DELETE FROM douyin_local_marks WHERE kind = ? AND video_id = ?', [kind, widget.video.id]);
      } else {
        await db.run('INSERT OR REPLACE INTO douyin_local_marks (kind, video_id, payload, at) VALUES (?, ?, ?, ?)', [
          kind,
          widget.video.id,
          jsonEncode({'desc': widget.video.desc, 'author': widget.video.author, 'cover': widget.video.cover}),
          DateTime.now().millisecondsSinceEpoch,
        ]);
      }
    });
    if (!mounted) return;
    setState(() {
      if (kind == 'collect') _markedCollect = !marked;
      if (kind == 'later') _markedLater = !marked;
    });
  }

  @override
  void dispose() {
    widget.fullscreen.removeListener(_onFullscreenSignal);
    _stopNow();
    unawaited(_states?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_session case final session?)
          LiveVideoView(session: session, fit: BoxFit.contain)
        else if (video.cover.isNotEmpty)
          Image.network(video.cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              if (widget.fullscreen.locked) return;
              // Fullscreen: tap shows/hides the control layer (pause is
              // in it). Otherwise tap pauses/plays directly.
              if (widget.fullscreen.active) {
                widget.fullscreen.toggleControls();
              } else {
                unawaited(_session?.togglePlayPause() ?? Future<void>.value());
              }
            },
            onDoubleTap: () {
              if (!widget.fullscreen.locked) setState(() => _liked = !_liked);
            },
          ),
        ),
        if (_paused && !widget.fullscreen.controlsVisible && !widget.fullscreen.locked)
          const Center(
            child: Icon(Icons.play_arrow_rounded, size: 72, color: OnVideoColors.foreground),
          ),
        if (!widget.fullscreen.active && !widget.fullscreen.locked)
        Positioned(
          left: 12,
          right: 76,
          bottom: 42,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _AuthorPage(secUid: video.authorId, name: video.author),
                  ),
                ),
                child: Text(
                  '@${video.author}',
                  style: const TextStyle(color: OnVideoColors.foreground, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                video.desc,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: OnVideoColors.foreground),
              ),
            ],
          ),
        ),
        if (!widget.fullscreen.active && !widget.fullscreen.locked)
        Positioned(
          right: 8,
          bottom: 42,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Action(icon: _liked ? AppIcons.followedHeart : AppIcons.followHeart, label: '${video.likes}', active: _liked, onTap: () => setState(() => _liked = !_liked)),
              _Action(
                icon: AppIcons.comment,
                label: '${video.comments}',
                onTap: () => unawaited(_showComments(context)),
              ),
              _Action(
                icon: _markedCollect ? AppIcons.feedCollectSelected : AppIcons.feedCollect,
                label: '${video.collects}',
                onTap: () => unawaited(_toggleMark('collect')),
              ),
              _Action(
                icon: AppIcons.fullscreen,
                label: i18n('fullscreen'),
                onTap: () => unawaited(widget.fullscreen.enter(landscape: _landscape)),
              ),
              _Action(
                icon: AppIcons.unlocked,
                label: i18n('live_play_lock'),
                onTap: widget.fullscreen.lock,
              ),
              _Action(
                icon: AppIcons.watchHistory,
                label: i18n('douyin_feed_later'),
                active: _markedLater,
                onTap: () => unawaited(_toggleMark('later')),
              ),
            ],
          ),
        ),
        if (widget.active && !widget.fullscreen.locked && _session != null &&
            (!widget.fullscreen.active || widget.fullscreen.controlsVisible))
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FeedSeekBar(
              session: _session!,
              fallbackDuration: Duration(milliseconds: video.durationMs),
              showTimes: widget.fullscreen.active,
              onInteract: widget.fullscreen.pokeControls,
            ),
          ),
        if (widget.fullscreen.controlsVisible && widget.active) ...[
          Center(
            child: IconButton(
              iconSize: 72,
              icon: Icon(_paused ? AppIcons.play : AppIcons.pause, color: OnVideoColors.foreground),
              tooltip: i18n('pause'),
              onPressed: () {
                widget.fullscreen.pokeControls();
                unawaited(_session?.togglePlayPause() ?? Future<void>.value());
              },
            ),
          ),
          Positioned(
            right: 8,
            bottom: 42,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Action(
                  icon: AppIcons.exitFullscreen,
                  label: i18n('fullscreen'),
                  active: true,
                  onTap: () => unawaited(widget.fullscreen.exit()),
                ),
                _Action(icon: AppIcons.unlocked, label: i18n('live_play_lock'), onTap: widget.fullscreen.lock),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showComments(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => _CommentsSheet(videoId: widget.video.id),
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
          icon: Icon(icon, color: active ? OnVideoColors.foreground : OnVideoColors.foreground),
          onPressed: onTap,
        ),
        Text(label, style: const TextStyle(color: OnVideoColors.foreground)),
      ],
    ),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  const new({required this.videoId});

  final String videoId;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  List<DyComment> _items = const [];
  bool _loading = true;
  bool _guestLimited = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    setState(() => _loading = true);
    try {
      final page = await ref.read(douyinGatewayProvider).comments(widget.videoId, reset: reset);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _guestLimited = page.guestLimited;
        _loading = false;
      });
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.65,
    child: Column(
      children: [
        ListTile(title: Text(i18n('douyin_feed_comments'))),
        if (_guestLimited) ListTile(title: Text(i18n('douyin_feed_login_needed'))),
        Expanded(
          child: _loading && _items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  itemCount: _items.length + 1,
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
                      title: Text(comment.author),
                      subtitle: Text(comment.text),
                      trailing: Text('${comment.likes}'),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}

class _AuthorPage extends ConsumerStatefulWidget {
  const new({required this.secUid, required this.name});

  final String secUid;
  final String name;

  @override
  ConsumerState<_AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends ConsumerState<_AuthorPage> {
  DyUser? _user;
  List<DyVideo> _items = const [];
  String? _cursor;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final client = ref.read(douyinGatewayProvider);
    try {
      final user = await client.user(widget.secUid);
      final posts = await client.userPosts(widget.secUid, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _user = user;
        _items = [..._items, ...posts.items];
        _cursor = posts.cursor;
      });
    } on Object {
      // The header name still shows; retry by reopening.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_user?.name ?? widget.name)),
    body: Column(
      children: [
        if (_user case final user?)
          ListTile(
            leading: CircleAvatar(backgroundImage: user.avatar.isEmpty ? null : NetworkImage(user.avatar)),
            title: Text(user.name),
            subtitle: Text(user.signature),
            trailing: Text('${user.followers}'),
          ),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: 0.75),
            itemCount: _items.length,
            itemBuilder: (context, index) => Image.network(
              _items[index].cover,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(color: OnVideoColors.scrim),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Official Douyin login page in a WebView; on `sessionid` the cookies go
/// straight into the core and are never stored by Dart.
class _DouyinLoginPage extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_DouyinLoginPage> createState() => _DouyinLoginPageState();
}

class _DouyinLoginPageState extends ConsumerState<_DouyinLoginPage> {
  Timer? _poll;
  bool _saving = false;
  InAppWebViewController? _web;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_check()));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_saving) return;
    final byName = <String, String>{};
    for (final domain in ['https://live.douyin.com', 'https://www.douyin.com']) {
      for (final cookie in await CookieManager.instance().getCookies(url: WebUri(domain))) {
        final value = '${cookie.value}';
        if (value.isNotEmpty) byName.putIfAbsent(cookie.name, () => value);
      }
    }
    if (!(byName['sessionid']?.isNotEmpty ?? false) && !(byName['sessionid_ss']?.isNotEmpty ?? false)) return;
    _saving = true;
    final header = byName.entries.map((e) => '${e.key}=${e.value}').join('; ');
    try {
      final user = await ref.read(douyinGatewayProvider).saveCookies(header);
      if (mounted) Navigator.of(context).pop(user != null);
    } on Object {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(i18n('douyin_feed_login'))),
    // Desktop site with a desktop UA (like the account web login): the
    // mobile page only pushes the Douyin app download. Non-http(s)
    // navigations (app schemes) are cancelled inside InAppWebPage, so
    // sign-in stays in the page; tap 登录 at the top right.
    body: InAppWebPage(
      initial: Uri.https('live.douyin.com', '/'),
      desktopSite: true,
      onCreated: (controller) => _web = controller,
      onPage: (_) => unawaited(_web?.evaluateJavascript(source: desktopFitScript) ?? Future<void>.value()),
    ),
  );
}
