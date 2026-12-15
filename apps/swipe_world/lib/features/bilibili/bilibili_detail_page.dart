import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/bilibili/bilibili_mine_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_up_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/vod_history/vod_history.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// Bilibili video detail and playback (stage 3, Android only): the core
/// resolves each part to a loopback proxy URL (DASH muxed inside the
/// core); the player only ever sees that URL. Parts/season episodes,
/// quality switching, like/coin/favourite/watch-later/triple, comments
/// with replies and danmaku (list and overlay) all go through the
/// gateway.
class BilibiliDetailPage extends ConsumerStatefulWidget {
  /// Creates the page for [bvid], starting at part [cid] when given
  /// and resuming at [resumeMs] inside it (unified history).
  const new({required this.bvid, this.cid = 0, this.resumeMs = 0, super.key});

  /// BV id.
  final String bvid;

  /// Part cid to start from; 0 is the first part.
  final int cid;

  /// Playback position to resume from, in milliseconds (0: start).
  final int resumeMs;

  @override
  ConsumerState<BilibiliDetailPage> createState() => _BilibiliDetailPageState();
}

class _BilibiliDetailPageState extends ConsumerState<BilibiliDetailPage> {
  BiliDetail? _detail;
  BiliRelation _relation = const BiliRelation();
  String? _error;
  bool _loading = true;

  PlaybackSession? _session;
  StreamSubscription<PlaybackState>? _states;
  PlaybackState _playbackState = const PlaybackState();
  BiliPlayResult? _play;
  int _cid = 0;
  bool _opening = false;
  String? _playError;
  double? _seeking;

  List<BiliDanmaku> _danmaku = const [];
  bool _danmakuOn = true;

  List<BiliComment> _comments = const [];
  String _commentOffset = '';
  bool _commentHasMore = false;
  bool _guestLimited = false;
  bool _commentsLoading = false;
  final Map<int, List<BiliComment>> _replies = {};
  final Map<int, int> _replyPages = {};
  final Set<int> _replyHasMore = {};

  BilibiliGatewayClient get _client => ref.read(bilibiliGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    // Keep the last position so the unified history can resume here.
    if (_cid > 0 && _playbackState.position > Duration.zero) {
      _recordHistory(_cid, _playbackState.position.inMilliseconds, _playbackState.duration.inMilliseconds);
    }
    unawaited(_states?.cancel());
    final play = _play;
    if (play != null) {
      unawaited(_client.releaseStream(play.routeId).catchError((Object _) {}));
    }
    unawaited(_session?.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _client.detail(widget.bvid);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _relation = detail.relation;
        _loading = false;
      });
      final cid = widget.cid > 0 ? widget.cid : detail.parts.firstOrNull?.cid ?? detail.video.cid;
      if (cid > 0) {
        unawaited(_openPart(cid, resumeAt: widget.resumeMs > 0 ? Duration(milliseconds: widget.resumeMs) : null));
      }
      unawaited(_loadComments(reset: true));
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = biliErrorText(e);
      });
    }
  }

  Future<void> _openPart(int cid, {int qn = 0, Duration? resumeAt}) async {
    if (_opening) return;
    _opening = true;
    try {
      final previous = _play;
      final play = await _client.play(widget.bvid, cid, qn: qn);
      if (!mounted) {
        unawaited(_client.releaseStream(play.routeId).catchError((Object _) {}));
        return;
      }
      final session = _session ??= ref.read(playbackSessionFactoryProvider)();
      _states ??= session.states.listen((state) {
        if (mounted) setState(() => _playbackState = state);
      });
      await session.open(
        PlaybackRequest(
          site: 'bilibili',
          plan: PlaybackPlan.of(LivePlayUrlResolution.lines([LivePlayLine(play.proxyUrl)]), onDemand: true),
        ),
      );
      if (resumeAt != null && resumeAt > Duration.zero) await session.seek(resumeAt);
      if (previous != null && previous.routeId != play.routeId) {
        unawaited(_client.releaseStream(previous.routeId).catchError((Object _) {}));
      }
      if (!mounted) return;
      setState(() {
        _play = play;
        _cid = cid;
        _playError = null;
      });
      unawaited(_loadDanmaku(cid, play.durationMs));
      _recordHistory(cid, resumeAt?.inMilliseconds ?? 0, play.durationMs);
    } on Object catch (e) {
      if (mounted) setState(() => _playError = biliErrorText(e));
    } finally {
      _opening = false;
    }
  }

  /// Unified history: the gateway account lists have no history, so
  /// the on-device record is written here (display data + resume
  /// point only, never stream URLs).
  void _recordHistory(int cid, int positionMs, int durationMs) {
    final detail = _detail;
    if (detail == null) return;
    final part = detail.parts.where((each) => each.cid == cid).firstOrNull;
    try {
      unawaited(
        VodHistoryStore.recordBilibili(ref.read(storeProvider).database, widget.bvid, {
          'title': detail.video.title,
          'cover': detail.video.cover,
          'author': detail.video.author,
          'cid': cid,
          'partIndex': part?.index,
          'partTitle': part?.part ?? '',
          'positionMs': positionMs,
          'durationMs': durationMs > 0 ? durationMs : (part?.durationMs ?? detail.video.durationMs),
        }).catchError((Object _) {}),
      );
    } on Object {
      // The store is already gone; nothing to record into.
    }
  }

  Future<void> _loadDanmaku(int cid, int durationMs) async {
    try {
      final danmaku = await _client.danmaku(cid, durationMs: durationMs);
      if (mounted && cid == _cid) setState(() => _danmaku = danmaku);
    } on Object {
      // The danmaku tab stays empty; playback is unaffected.
    }
  }

  Future<void> _loadComments({bool reset = false}) async {
    final aid = _detail?.video.aid ?? 0;
    if (aid <= 0 || _commentsLoading) return;
    setState(() => _commentsLoading = true);
    try {
      final page = await _client.comments(aid, offset: reset ? '' : _commentOffset);
      if (!mounted) return;
      setState(() {
        _comments = reset ? page.items : [..._comments, ...page.items];
        _commentOffset = page.nextOffset;
        _commentHasMore = page.hasMore;
        _guestLimited = page.guestLimited;
        _commentsLoading = false;
      });
    } on Object {
      if (mounted) setState(() => _commentsLoading = false);
    }
  }

  Future<void> _toggleReplies(BiliComment comment) async {
    if (_replies.containsKey(comment.rpid)) {
      setState(() => _replies.remove(comment.rpid));
      return;
    }
    await _loadReplies(comment, page: 1);
  }

  Future<void> _loadReplies(BiliComment comment, {required int page}) async {
    final aid = _detail?.video.aid ?? 0;
    if (aid <= 0) return;
    try {
      final result = await _client.replies(aid, comment.rpid, page: page);
      if (!mounted) return;
      setState(() {
        _replies[comment.rpid] = page == 1 ? result.items : [...?_replies[comment.rpid], ...result.items];
        _replyPages[comment.rpid] = page;
        if (result.hasMore) {
          _replyHasMore.add(comment.rpid);
        } else {
          _replyHasMore.remove(comment.rpid);
        }
      });
    } on Object catch (e) {
      _toast(biliErrorText(e));
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _interact(BiliInteractAction action, {bool on = true}) async {
    final detail = _detail;
    if (detail == null) return;
    if (_relation.watchLater == null) {
      _toast(i18n('bilibili_vod_login_needed'));
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const BilibiliMinePage()));
      if (mounted) {
        try {
          final refreshed = await _client.detail(widget.bvid);
          if (mounted) setState(() => _relation = refreshed.relation);
        } on Object {
          // Keep the signed-out relation; the next tap retries.
        }
      }
      return;
    }
    try {
      final relation = await _client.interact(action, widget.bvid, aid: detail.video.aid, on: on);
      if (mounted) setState(() => _relation = relation);
    } on Object catch (e) {
      _toast(biliErrorText(e));
    }
  }

  void _openVideo(String bvid, {int cid = 0}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BilibiliDetailPage(bvid: bvid, cid: cid),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final glass = vodGlassTopBarEnabled(ref);
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        leading: adaptiveDetailLeading(context),
        title: Text(detail?.video.title ?? i18n('bilibili_vod_title')),
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? BilibiliErrorView(message: _error!, onRetry: () => unawaited(_load()))
            : detail == null
            ? Center(child: Text(i18n('bilibili_vod_empty')))
            : Column(
                children: [
                  _player(detail),
                  _interactRow(detail),
                  Expanded(
                    child: DefaultTabController(
                      length: 3,
                      child: Column(
                        children: [
                          TabBar(
                            tabs: [
                              Tab(text: i18n('bilibili_vod_intro')),
                              Tab(text: i18n('bilibili_vod_comments')),
                              Tab(text: i18n('bilibili_vod_danmaku')),
                            ],
                          ),
                          Expanded(child: TabBarView(children: [_introTab(detail), _commentsTab(), _danmakuTab()])),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _player(BiliDetail detail) {
    final state = _playbackState;
    final duration = state.duration > Duration.zero
        ? state.duration
        : Duration(milliseconds: _play?.durationMs ?? detail.video.durationMs);
    final position = _seeking != null
        ? Duration(milliseconds: (_seeking! * duration.inMilliseconds).round())
        : state.position;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: OnVideoColors.ground,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_session case final session?)
              GestureDetector(
                onTap: () => unawaited(state.status == PlaybackStatus.paused ? session.resume() : session.pause()),
                child: LiveVideoView(session: session),
              )
            else
              const Center(child: CircularProgressIndicator()),
            if (_danmakuOn && _danmaku.isNotEmpty)
              IgnorePointer(
                child: _DanmakuOverlay(danmaku: _danmaku, position: state.position),
              ),
            if (state.status == PlaybackStatus.paused)
              const Center(child: Icon(AppIcons.play, color: OnVideoColors.foreground, size: 48)),
            if (_playError case final error?)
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
                    FilledButton(
                      onPressed: () => unawaited(_openPart(_cid > 0 ? _cid : detail.video.cid)),
                      child: Text(i18n('retry')),
                    ),
                  ],
                ),
              ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 0,
              child: Row(
                children: [
                  Text(
                    '${biliDuration(position.inMilliseconds)} / ${biliDuration(duration.inMilliseconds)}',
                    style: const TextStyle(color: OnVideoColors.foreground),
                  ),
                  Expanded(
                    child: Slider(
                      value: duration.inMilliseconds == 0
                          ? 0
                          : (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1),
                      onChanged: (value) => setState(() => _seeking = value),
                      onChangeEnd: (value) {
                        setState(() => _seeking = null);
                        unawaited(_session?.seek(Duration(milliseconds: (value * duration.inMilliseconds).round())));
                      },
                    ),
                  ),
                  if (_play case final play? when play.acceptQualities.length > 1)
                    PopupMenuButton<int>(
                      initialValue: play.quality,
                      onSelected: (qn) => unawaited(_openPart(_cid, qn: qn, resumeAt: _playbackState.position)),
                      itemBuilder: (_) => [
                        for (final quality in play.acceptQualities)
                          PopupMenuItem(value: quality.qn, child: Text(quality.label)),
                      ],
                      child: Chip(
                        label: Text(play.qualityLabel.isEmpty ? i18n('bilibili_vod_quality') : play.qualityLabel),
                      ),
                    ),
                  const SizedBox(width: 4),
                  ActionChip(
                    label: Text(i18n(_danmakuOn ? 'bilibili_vod_danmaku_on' : 'bilibili_vod_danmaku_off')),
                    onPressed: () => setState(() => _danmakuOn = !_danmakuOn),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _interactRow(BiliDetail detail) {
    final video = detail.video;
    final primary = Theme.of(context).colorScheme.primary;
    Widget button(IconData icon, String label, bool active, VoidCallback onTap) => Expanded(
      child: TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, color: active ? primary : null),
        label: Text(label, style: active ? TextStyle(color: primary) : null),
      ),
    );
    return Row(
      children: [
        button(
          AppIcons.biliLike,
          '${i18n('bilibili_vod_like')} ${biliCount(video.like)}',
          _relation.liked,
          () => unawaited(_interact(BiliInteractAction.like, on: !_relation.liked)),
        ),
        button(
          AppIcons.biliCoin,
          '${i18n('bilibili_vod_coin')} ${biliCount(video.coin)}',
          _relation.coins > 0,
          () => unawaited(_interact(BiliInteractAction.coin)),
        ),
        button(
          AppIcons.biliFavorite,
          '${i18n('bilibili_vod_favorite')} ${biliCount(video.favorite)}',
          _relation.favorited,
          () => unawaited(_interact(BiliInteractAction.favorite, on: !_relation.favorited)),
        ),
        button(
          AppIcons.biliWatchLater,
          i18n('bilibili_vod_watch_later'),
          _relation.watchLater ?? false,
          () => unawaited(_interact(BiliInteractAction.watchLater, on: !(_relation.watchLater ?? false))),
        ),
        button(
          AppIcons.biliTriple,
          i18n('bilibili_vod_triple'),
          _relation.liked && _relation.coins > 0 && _relation.favorited,
          () => unawaited(_interact(BiliInteractAction.triple)),
        ),
      ],
    );
  }

  Widget _introTab(BiliDetail detail) {
    final video = detail.video;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(video.title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          [
            if (video.view > 0) biliCount(video.view),
            if (video.danmaku > 0) '${i18n('bilibili_vod_danmaku')} ${biliCount(video.danmaku)}',
            if (video.tname.isNotEmpty) video.tname,
            if (video.pubText.isNotEmpty) video.pubText,
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (video.authorMid > 0)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              child: ClipOval(child: BilibiliImage(url: video.avatar)),
            ),
            title: Text(video.author),
            trailing: const Icon(AppIcons.back),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => BilibiliUpPage(mid: video.authorMid, name: video.author, avatar: video.avatar),
              ),
            ),
          ),
        if (video.desc.isNotEmpty) ...[const SizedBox(height: 8), SelectableText(video.desc)],
        if (detail.parts.length > 1) ...[
          const SizedBox(height: 16),
          Text(i18n('bilibili_vod_parts'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final part in detail.parts)
                ChoiceChip(
                  label: Text(
                    part.part.isEmpty ? i18n('bilibili_vod_part_n', args: {'index': '${part.index}'}) : part.part,
                  ),
                  selected: part.cid == _cid,
                  onSelected: (_) => unawaited(_openPart(part.cid)),
                ),
            ],
          ),
        ],
        if (detail.season case final season?) ...[
          const SizedBox(height: 16),
          Text('${i18n('bilibili_vod_season')} · ${season.title}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (index, episode) in season.episodes.indexed)
                ChoiceChip(
                  label: Text(episode.title.isEmpty ? '${index + 1}' : episode.title),
                  selected: episode.bvid == widget.bvid,
                  onSelected: (_) {
                    if (episode.bvid != widget.bvid) {
                      _openVideo(episode.bvid, cid: episode.cid);
                    } else if (episode.cid > 0 && episode.cid != _cid) {
                      unawaited(_openPart(episode.cid));
                    }
                  },
                ),
            ],
          ),
        ],
        if (detail.related.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(i18n('bilibili_vod_related'), style: Theme.of(context).textTheme.titleMedium),
          for (final related in detail.related)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(width: 96, height: 60, child: BilibiliImage(url: related.cover)),
              title: Text(related.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [related.author, if (related.view > 0) biliCount(related.view)].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _openVideo(related.bvid),
            ),
        ],
      ],
    );
  }

  Widget _commentsTab() {
    if (_commentsLoading && _comments.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_comments.isEmpty) return Center(child: Text(i18n('bilibili_vod_empty')));
    return ListView.builder(
      itemCount: _comments.length + 1,
      itemBuilder: (context, index) {
        if (index == _comments.length) {
          if (_commentHasMore) {
            return TextButton(
              onPressed: _commentsLoading ? null : () => unawaited(_loadComments()),
              child: Text(i18n('load_more')),
            );
          }
          return _guestLimited
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(i18n('bilibili_vod_guest_limited'), textAlign: TextAlign.center),
                )
              : const SizedBox.shrink();
        }
        final comment = _comments[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _commentTile(comment),
            if (_replies[comment.rpid] case final replies?) ...[
              for (final reply in replies)
                Padding(padding: const EdgeInsets.only(left: 48), child: _commentTile(reply)),
              if (_replyHasMore.contains(comment.rpid))
                Padding(
                  padding: const EdgeInsets.only(left: 48),
                  child: TextButton(
                    onPressed: () => unawaited(_loadReplies(comment, page: (_replyPages[comment.rpid] ?? 1) + 1)),
                    child: Text(i18n('load_more')),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _commentTile(BiliComment comment) {
    final date = comment.createdAt > 0
        ? DateTime.fromMillisecondsSinceEpoch(comment.createdAt).toIso8601String().substring(0, 10)
        : '';
    return ListTile(
      leading: CircleAvatar(
        child: ClipOval(child: BilibiliImage(url: comment.avatar)),
      ),
      title: Text(
        [
          comment.author,
          if (comment.level > 0) i18n('bilibili_vod_level', args: {'level': '${comment.level}'}),
          if (comment.place.isNotEmpty) comment.place,
          if (date.isNotEmpty) date,
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(comment.text),
          Row(
            children: [
              Icon(AppIcons.biliLike, size: 16, color: comment.liked ? Theme.of(context).colorScheme.primary : null),
              const SizedBox(width: 4),
              Text(biliCount(comment.likes)),
              if (comment.replies > 0)
                TextButton(
                  onPressed: () => unawaited(_toggleReplies(comment)),
                  child: Text(i18n('bilibili_vod_replies_count', args: {'count': '${comment.replies}'})),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _danmakuTab() {
    if (_danmaku.isEmpty) return Center(child: Text(i18n('bilibili_vod_empty')));
    return ListView.builder(
      itemCount: _danmaku.length,
      itemBuilder: (context, index) {
        final line = _danmaku[index];
        return ListTile(
          dense: true,
          leading: Text(biliDuration(line.atMs)),
          title: Text(line.text),
          onTap: () => unawaited(_session?.seek(Duration(milliseconds: line.atMs))),
        );
      },
    );
  }
}

/// Danmaku over the video: scrolling lines cross in six seconds, top and
/// bottom lines hold for four. Lanes are hashed from the line id so a
/// line keeps its lane while it crosses.
class _DanmakuOverlay extends StatelessWidget {
  const new({required this.danmaku, required this.position});

  final List<BiliDanmaku> danmaku;
  final Duration position;

  @override
  Widget build(BuildContext context) {
    final nowMs = position.inMilliseconds;
    final active = [
      for (final line in danmaku)
        if (line.atMs <= nowMs && nowMs < line.atMs + (line.mode == 1 ? 6000 : 4000)) line,
    ].take(48).toList();
    if (active.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(children: [for (final line in active) _line(line, nowMs, constraints)]);
      },
    );
  }

  Widget _line(BiliDanmaku line, int nowMs, BoxConstraints constraints) {
    final style = TextStyle(
      color: Color.fromARGB(255, (line.color >> 16) & 0xFF, (line.color >> 8) & 0xFF, line.color & 0xFF),
      shadows: const [Shadow(blurRadius: 2)],
    );
    final lane = (line.id.hashCode.abs() % 6) * 22.0 + 4;
    switch (line.mode) {
      case 5:
        return Positioned(
          top: lane,
          left: 0,
          right: 0,
          child: Text(line.text, textAlign: TextAlign.center, style: style),
        );
      case 4:
        return Positioned(
          bottom: lane + 40,
          left: 0,
          right: 0,
          child: Text(line.text, textAlign: TextAlign.center, style: style),
        );
      default:
        final progress = (nowMs - line.atMs) / 6000;
        return Positioned(
          top: lane,
          left: constraints.maxWidth * (1 - progress * 1.3),
          child: Text(line.text, style: style, softWrap: false),
        );
    }
  }
}
