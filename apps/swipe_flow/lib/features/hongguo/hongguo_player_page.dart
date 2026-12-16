import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/hongguo_gateway.dart';
import 'package:swipe_flow/app/services.dart';
import 'package:swipe_flow/features/hongguo/hongguo_marks.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:swipe_flow/platform/feed_fullscreen.dart';
import 'package:swipe_flow/platform/feed_seek_bar.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// Vertical short-drama playback. The bridge resolves each episode to a
/// loopback proxy URL (CENC decrypted, DASH muxed inside the bridge); the
/// player only ever sees that URL. Swipe or use the buttons to change
/// episode; progress is kept on device.
class HongguoPlayerPage extends ConsumerStatefulWidget {
  /// Creates the player for [detail] starting at [startPosition] in its
  /// episode list.
  const new({required this.detail, required this.startPosition, this.onBrowse, this.onEpisodes, super.key});

  /// Series and episodes.
  final HgSeriesDetail detail;

  /// Index into `detail.episodes` to start from.
  final int startPosition;

  /// Embedded feed mode (Hongguo opens straight into playback): back
  /// returns to the browse grid instead of popping a route. Unmounting
  /// stops playback at once, like returning to the episode list.
  final VoidCallback? onBrowse;

  /// Opens the episode list (series page) from the overlay.
  final VoidCallback? onEpisodes;

  @override
  ConsumerState<HongguoPlayerPage> createState() => _HongguoPlayerPageState();
}

/// Where a vertical swipe ending on fractional [page] at [velocity]
/// (upwards negative) lands among [count] episodes: a fling or passing
/// halfway moves one episode, otherwise it settles back.
int hongguoSwipeTarget({required double page, required double velocity, required int count}) {
  if (count <= 0) return 0;
  final base = page.round();
  final target = velocity <= -400
      ? base + (page > base - 0.5 ? 1 : 0)
      : velocity >= 400
      ? base - (page < base + 0.5 ? 1 : 0)
      : base;
  return target.clamp(0, count - 1);
}

class _HongguoPlayerPageState extends ConsumerState<HongguoPlayerPage> {
  late final PageController _pages = PageController(initialPage: widget.startPosition);
  late int _position = widget.startPosition;
  bool _landscape = false;
  final FeedFullscreen _fullscreen = FeedFullscreen();

  @override
  void initState() {
    super.initState();
    _fullscreen.addListener(_onFullscreen);
  }

  void _onFullscreen() {
    if (mounted) setState(() {});
  }

  void _go(int target) {
    final count = widget.detail.episodes.length;
    if (count == 0) return;
    _pages.animateToPage(
      target.clamp(0, count - 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _fullscreen.removeListener(_onFullscreen);
    _fullscreen.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.detail.episodes;
    final fullscreen = _fullscreen.active;
    final locked = _fullscreen.locked;
    return PopScope(
      canPop: !fullscreen && widget.onBrowse == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          // Returning to the episode list stops playback at once.
          _fullscreen.stopAll();
        } else if (fullscreen) {
          unawaited(_fullscreen.exit());
        } else if (widget.onBrowse case final onBrowse?) {
          _fullscreen.stopAll();
          onBrowse();
        }
      },
      child: Scaffold(
      backgroundColor: OnVideoColors.ground,
      body: Stack(
        children: [
          // Native vertical paging, exactly like the Douyin feed: one
          // full-screen episode per page, finger-follow drag and snap
          // settling from PageScrollPhysics. The old custom drag layer
          // over a NeverScrollable page never felt like a feed swipe.
          PageView.builder(
            controller: _pages,
            physics: locked ? const NeverScrollableScrollPhysics() : null,
            scrollDirection: Axis.vertical,
            pageSnapping: true,
            allowImplicitScrolling: true,
            itemCount: episodes.length,
            onPageChanged: (index) => setState(() => _position = index),
            itemBuilder: (context, index) => _EpisodeView(
              key: ValueKey(episodes[index].id),
              detail: widget.detail,
              position: index,
              active: index == _position,
              fullscreen: _fullscreen,
              onAspect: (landscape) {
                if (index == _position && landscape != _landscape && mounted) {
                  setState(() => _landscape = landscape);
                  unawaited(_fullscreen.retarget(landscape: landscape));
                }
              },
            ),
          ),
          if (!fullscreen && !locked)
          Positioned(
            right: 8,
            top: MediaQuery.sizeOf(context).height * 0.38,
            child: Column(
              children: [
                IconButton(
                  icon: const Icon(AppIcons.foldUp, color: OnVideoColors.foreground),
                  tooltip: i18n('hongguo_prev_episode'),
                  onPressed: _position > 0 ? () => _go(_position - 1) : null,
                ),
                IconButton(
                  icon: const Icon(AppIcons.dropDown, color: OnVideoColors.foreground),
                  tooltip: i18n('hongguo_next_episode'),
                  onPressed: _position < episodes.length - 1 ? () => _go(_position + 1) : null,
                ),
                IconButton(
                  icon: const Icon(AppIcons.fullscreen, color: OnVideoColors.foreground),
                  tooltip: i18n('fullscreen'),
                  onPressed: () => unawaited(_fullscreen.enter(landscape: _landscape)),
                ),
                IconButton(
                  icon: const Icon(AppIcons.unlocked, color: OnVideoColors.foreground),
                  tooltip: i18n('live_play_lock'),
                  onPressed: _fullscreen.lock,
                ),
                if (widget.onEpisodes != null)
                  IconButton(
                    icon: const Icon(AppIcons.localPhrases, color: OnVideoColors.foreground),
                    tooltip: i18n('hongguo_episode_list'),
                    onPressed: () {
                      _fullscreen.stopAll();
                      widget.onEpisodes!();
                    },
                  ),
                if (widget.onBrowse != null)
                  IconButton(
                    icon: const Icon(AppIcons.multiview, color: OnVideoColors.foreground),
                    tooltip: i18n('hongguo_browse'),
                    onPressed: () {
                      _fullscreen.stopAll();
                      widget.onBrowse!();
                    },
                  ),
              ],
            ),
          ),
          if (!fullscreen && !locked)
          SafeArea(
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(AppIcons.back, color: OnVideoColors.foreground),
                  onPressed: () {
                    _fullscreen.stopAll();
                    if (widget.onBrowse case final onBrowse?) {
                      onBrowse();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                ),
                Expanded(
                  child: Text(
                    '${widget.detail.series.title} · ${episodes[_position].index}',
                    style: const TextStyle(color: OnVideoColors.foreground),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(AppIcons.comment, color: OnVideoColors.foreground),
                  tooltip: i18n('hongguo_comments'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) =>
                        _CommentsSheet(seriesId: widget.detail.series.id, episodeId: episodes[_position].id),
                  ),
                ),
              ],
            ),
          ),
          if (_fullscreen.controlsVisible)
            Positioned(
              right: 8,
              top: MediaQuery.sizeOf(context).height * 0.38,
              child: Column(
                children: [
                  IconButton(
                    icon: const Icon(AppIcons.foldUp, color: OnVideoColors.foreground),
                    tooltip: i18n('hongguo_prev_episode'),
                    onPressed: _position > 0
                        ? () {
                            _fullscreen.pokeControls();
                            _go(_position - 1);
                          }
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.dropDown, color: OnVideoColors.foreground),
                    tooltip: i18n('hongguo_next_episode'),
                    onPressed: _position < episodes.length - 1
                        ? () {
                            _fullscreen.pokeControls();
                            _go(_position + 1);
                          }
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.exitFullscreen, color: OnVideoColors.foreground),
                    tooltip: i18n('fullscreen'),
                    onPressed: () => unawaited(_fullscreen.exit()),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.unlocked, color: OnVideoColors.foreground),
                    tooltip: i18n('live_play_lock'),
                    onPressed: _fullscreen.lock,
                  ),
                ],
              ),
            ),
          if (locked) ...[
            // Swallow every tap and swipe; only the unlock button works.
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

class _EpisodeView extends ConsumerStatefulWidget {
  const new({required this.detail, required this.position, required this.active, required this.fullscreen, this.onAspect, super.key});

  final HgSeriesDetail detail;
  final int position;
  final bool active;
  final FeedFullscreen fullscreen;
  final void Function(bool landscape)? onAspect;

  @override
  ConsumerState<_EpisodeView> createState() => _EpisodeViewState();
}

class _EpisodeViewState extends ConsumerState<_EpisodeView> {
  PlaybackSession? _session;
  StreamSubscription<PlaybackState>? _states;
  bool _paused = false;
  bool _stopped = false;
  HgPlayback? _playback;
  String _quality = '';
  String? _error;
  bool _opening = false;

  HgEpisode get _episode => widget.detail.episodes[widget.position];

  @override
  void initState() {
    super.initState();
    widget.fullscreen.addListener(_onFullscreenSignal);
    if (widget.active) unawaited(_open());
  }

  void _onFullscreenSignal() {
    if (widget.fullscreen.stopRequested) _stopNow();
  }

  /// Stops and releases the player immediately: returning to the episode
  /// list must never leave audio or video playing behind it.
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
    final playback = _playback;
    _playback = null;
    if (playback != null) {
      unawaited(ref.read(hongguoGatewayProvider).releaseStream(playback.routeId).catchError((Object _) {}));
    }
  }

  @override
  void didUpdateWidget(_EpisodeView old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      unawaited(_open());
    } else if (!widget.active && old.active) {
      unawaited(_session?.pause());
    }
  }

  Future<void> _open({String quality = ''}) async {
    if (_opening || _stopped) return;
    _opening = true;
    try {
      final client = ref.read(hongguoGatewayProvider);
      final previous = _playback;
      final playback = await client.play(_episode.id, quality: quality);
      if (!mounted || _stopped) {
        unawaited(client.releaseStream(playback.routeId).catchError((Object _) {}));
        return;
      }
      final session = _session ??= ref.read(playbackSessionFactoryProvider)();
      _states ??= session.states.listen((state) {
        widget.onAspect?.call((state.aspectRatio ?? 0) > 1);
        final paused = state.status == PlaybackStatus.paused;
        if (mounted && paused != _paused) setState(() => _paused = paused);
      });
      await session.open(
        PlaybackRequest(
          site: 'hongguo',
          plan: PlaybackPlan.of(LivePlayUrlResolution.lines([LivePlayLine(playback.proxyUrl)]), onDemand: true),
        ),
      );
      if (previous != null && previous.routeId != playback.routeId) {
        unawaited(client.releaseStream(previous.routeId).catchError((Object _) {}));
      }
      if (!mounted) return;
      setState(() {
        _playback = playback;
        _quality = playback.quality;
        _error = null;
      });
      unawaited(HongguoMarks.saveProgress(ref, widget.detail.series, _episode.index));
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = e is HongguoGatewayException ? e.message : '$e');
      }
    } finally {
      _opening = false;
    }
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
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_session case final session?)
          LiveVideoView(session: session, fit: BoxFit.contain)
        else
          const Center(child: CircularProgressIndicator()),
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
          ),
        ),
        if (widget.fullscreen.controlsVisible && widget.active)
          Center(
            child: IconButton(
              iconSize: 72,
              icon: Icon(
                _paused ? AppIcons.play : AppIcons.pause,
                color: OnVideoColors.foreground,
              ),
              tooltip: i18n('pause'),
              onPressed: () {
                widget.fullscreen.pokeControls();
                unawaited(_session?.togglePlayPause() ?? Future<void>.value());
              },
            ),
          ),
        if (_paused && !widget.fullscreen.controlsVisible && !widget.fullscreen.locked)
          const Center(
            child: Icon(Icons.play_arrow_rounded, size: 72, color: OnVideoColors.foreground),
          ),
        if (_error case final error?)
          Center(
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
        if (!widget.fullscreen.active && !widget.fullscreen.locked)
        Positioned(
          left: 12,
          right: 76,
          bottom: 42,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.detail.series.title,
                style: const TextStyle(color: OnVideoColors.foreground, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                _episode.title.isEmpty
                    ? i18n('hongguo_episode_n', args: {'episode': '${_episode.index}'})
                    : _episode.title,
                style: const TextStyle(color: OnVideoColors.foreground),
              ),
            ],
          ),
        ),
        if (_playback case final playback? when playback.qualities.length > 1 && !widget.fullscreen.active && !widget.fullscreen.locked)
          Positioned(
            right: 8,
            bottom: 42,
            child: PopupMenuButton<String>(
              initialValue: _quality,
              onSelected: (quality) => unawaited(_open(quality: quality)),
              itemBuilder: (_) => [
                for (final quality in playback.qualities) PopupMenuItem(value: quality, child: Text(quality)),
              ],
              child: Chip(label: Text(_quality.isEmpty ? i18n('hongguo_quality') : _quality)),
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
              fallbackDuration: Duration(milliseconds: _episode.durationMs),
              showTimes: widget.fullscreen.active,
              onInteract: widget.fullscreen.pokeControls,
            ),
          ),
      ],
    );
  }
}

/// Comments and danmaku for the current episode, in two tabs.
class _CommentsSheet extends ConsumerStatefulWidget {
  const new({required this.seriesId, required this.episodeId});

  final String seriesId;
  final String episodeId;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  List<HgComment> _comments = const [];
  List<HgDanmaku> _danmaku = const [];
  String? _commentCursor;
  bool _commentHasMore = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool moreComments = false}) async {
    setState(() => _loading = true);
    final client = ref.read(hongguoGatewayProvider);
    try {
      final comments = await client.comments(
        widget.seriesId,
        episodeId: widget.episodeId,
        cursor: moreComments ? _commentCursor : null,
      );
      final danmaku = moreComments ? null : await client.danmaku(widget.seriesId, widget.episodeId);
      if (!mounted) return;
      setState(() {
        _comments = moreComments ? [..._comments, ...comments.page.items] : comments.page.items;
        _commentCursor = comments.page.cursor;
        _commentHasMore = comments.page.hasMore;
        if (danmaku != null) _danmaku = danmaku.page.items;
        _loading = false;
      });
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Column(
          children: [
            TabBar(
              tabs: [
                Tab(text: i18n('hongguo_comments')),
                Tab(text: i18n('hongguo_danmaku')),
              ],
            ),
            Expanded(
              child: _loading && _comments.isEmpty && _danmaku.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        ListView.builder(
                          itemCount: _comments.length + (_commentHasMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _comments.length) {
                              return TextButton(
                                onPressed: _loading ? null : () => unawaited(_load(moreComments: true)),
                                child: Text(i18n('load_more')),
                              );
                            }
                            final comment = _comments[index];
                            return ListTile(
                              title: Text(comment.author),
                              subtitle: Text(comment.text),
                              trailing: Text('${comment.likes}'),
                            );
                          },
                        ),
                        ListView.builder(
                          itemCount: _danmaku.length,
                          itemBuilder: (context, index) {
                            final line = _danmaku[index];
                            final seconds = line.atMs ~/ 1000;
                            return ListTile(
                              leading: Text('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'),
                              title: Text(line.text),
                            );
                          },
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
