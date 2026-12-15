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
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/downloads/offline_downloads.dart';
import 'package:swipe_world/shared/overseas_marks.dart';
import 'package:swipe_world/shared/vod_history/vod_history.dart';

/// YouTube on-demand (stage 4, Android only): home feed, search, watch
/// detail with playback/related/comments, and channel pages. Anonymous
/// InnerTube web client — no account login; collect/watch-later marks
/// stay on device. Network follows the app's per-site proxy route.
class YouTubePage extends ConsumerStatefulWidget {
  /// Creates the home page.
  const new({super.key});
  @override
  ConsumerState<YouTubePage> createState() => _YouTubePageState();
}

class _YouTubePageState extends ConsumerState<YouTubePage> {
  List<YtVideo> _items = const [];
  String? _continuation;
  bool _loading = false;
  String? _error;
  YtVideo? _selected;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  void _openVideo(YtVideo video) {
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selected = video);
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => YouTubeDetailPage(video: video)));
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _continuation = null;
        _error = null;
      }
    });
    try {
      final page = await ref.read(youtubeVodProvider).home(continuation: reset ? null : _continuation);
      if (!mounted) return;
      setState(() {
        final seen = _items.map((v) => v.id).toSet();
        _items = [
          ..._items,
          for (final v in page.items)
            if (seen.add(v.id)) v,
        ];
        _continuation = page.continuation;
        _loading = false;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          if (_items.isEmpty) _error = overseasErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = vodGlassTopBarEnabled(ref);
    final selected = _selected;
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        title: Text(i18n('youtube_vod_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('youtube_vod_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const YouTubeSearchPage())),
          ),
          IconButton(
            icon: const Icon(AppIcons.account),
            tooltip: i18n('youtube_vod_guest'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                title: Text(i18n('youtube_vod_guest')),
                content: Text(i18n('youtube_vod_guest_desc')),
                actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(i18n('confirm')))],
              ),
            ),
          ),
        ],
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: AdaptiveListDetail(
          list: _loading && _items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _items.isEmpty
              ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_load(reset: true)))
              : RefreshIndicator(
                  onRefresh: () => _load(reset: true),
                  child: _YtVideoList(
                    items: _items,
                    hasMore: _continuation != null,
                    loading: _loading,
                    onMore: () => unawaited(_load()),
                    onTap: _openVideo,
                  ),
                ),
          detail: selected == null ? null : YouTubeDetailPage(key: ValueKey(selected.id), video: selected),
          onCloseDetail: () => setState(() => _selected = null),
        ),
      ),
    );
  }
}

class _YtVideoList extends StatelessWidget {
  const new({required this.items, required this.hasMore, required this.loading, required this.onMore, this.onTap});
  final List<YtVideo> items;
  final bool hasMore;
  final bool loading;
  final VoidCallback onMore;
  final ValueChanged<YtVideo>? onTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(i18n('youtube_vod_empty')));
    return ListView.builder(
      itemCount: items.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return TextButton(onPressed: loading ? null : onMore, child: Text(i18n('load_more')));
        }
        return _YtVideoTile(video: items[index], onTap: onTap);
      },
    );
  }
}

class _YtVideoTile extends StatelessWidget {
  const new({required this.video, this.onTap});
  final YtVideo video;
  final ValueChanged<YtVideo>? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: SizedBox(
      width: 112,
      height: 63,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (video.cover.isEmpty)
            const ColoredBox(color: OnVideoColors.scrim)
          else
            Image.network(video.cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
          if (video.duration > Duration.zero)
            Positioned(
              right: 2,
              bottom: 2,
              child: ColoredBox(
                color: OnVideoColors.scrim,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(_durationText(video.duration), style: const TextStyle(color: OnVideoColors.foreground)),
                ),
              ),
            ),
        ],
      ),
    ),
    title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      [
        if (video.author.isNotEmpty) video.author,
        if (video.viewText.isNotEmpty) video.viewText,
        if (video.publishedText.isNotEmpty) video.publishedText,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: () => onTap != null
        ? onTap!(video)
        : Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => YouTubeDetailPage(video: video))),
  );
}

String _durationText(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds' : '$minutes:$seconds';
}

/// YouTube keyword search.
class YouTubeSearchPage extends ConsumerStatefulWidget {
  /// Creates the search page.
  const new({super.key});
  @override
  ConsumerState<YouTubeSearchPage> createState() => _YouTubeSearchPageState();
}

class _YouTubeSearchPageState extends ConsumerState<YouTubeSearchPage> {
  final _controller = TextEditingController();
  List<YtVideo> _items = const [];
  String? _continuation;
  bool _loading = false;
  String? _error;
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search({bool reset = false}) async {
    final query = reset ? _controller.text.trim() : _query;
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _query = query;
      if (reset) {
        _items = const [];
        _continuation = null;
        _error = null;
      }
    });
    try {
      final page = await ref.read(youtubeVodProvider).search(query, continuation: reset ? null : _continuation);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _continuation = page.continuation;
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
        decoration: InputDecoration(hintText: i18n('youtube_vod_search_hint'), border: InputBorder.none),
        onSubmitted: (_) => unawaited(_search(reset: true)),
      ),
      actions: [IconButton(icon: const Icon(AppIcons.search), onPressed: () => unawaited(_search(reset: true)))],
    ),
    body: _loading && _items.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : _error != null && _items.isEmpty
        ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_search(reset: true)))
        : _YtVideoList(
            items: _items,
            hasMore: _continuation != null,
            loading: _loading,
            onMore: () => unawaited(_search()),
          ),
  );
}

/// YouTube watch page: player (quality switch), info, channel entry,
/// related videos and comments.
class YouTubeDetailPage extends ConsumerStatefulWidget {
  /// Creates the watch page for [video], resuming at [resumeMs] when
  /// the unified history recorded a position.
  const new({required this.video, this.resumeMs = 0, super.key});

  /// The selected video.
  final YtVideo video;

  /// Playback position to resume from, in milliseconds (0: start).
  final int resumeMs;
  @override
  ConsumerState<YouTubeDetailPage> createState() => _YouTubeDetailPageState();
}

class _YouTubeDetailPageState extends ConsumerState<YouTubeDetailPage> {
  YtDetail? _detail;
  String? _error;
  PlaybackSession? _session;
  List<PublicVideoQuality> _qualities = const [];
  String? _qualityId;
  String? _playError;
  bool _markedCollect = false;
  bool _markedLater = false;
  StreamSubscription<PlaybackState>? _states;
  PlaybackState _playbackState = const PlaybackState();
  bool _recorded = false;
  List<YtComment> _comments = const [];
  String? _commentsContinuation;
  bool _commentsLoading = false;
  String? _commentsError;

  YtVideo get _video => _detail?.video ?? widget.video;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_open());
    unawaited(_loadMarks());
  }

  @override
  void dispose() {
    // Unified history: keep the last position for resume. The database
    // handle is read before teardown; a failed write loses only this.
    if (_recorded) {
      final video = _video;
      try {
        unawaited(
          VodHistoryStore.recordOverseas(ref.read(storeProvider).database, 'youtube', video.id, {
            'id': video.id,
            'title': video.title,
            'author': video.author,
            'authorId': video.authorId,
            'cover': video.cover,
            'durationMs': _playbackState.duration.inMilliseconds > 0
                ? _playbackState.duration.inMilliseconds
                : video.duration.inMilliseconds,
            'positionMs': _playbackState.position.inMilliseconds,
          }).catchError((Object _) {}),
        );
      } on Object {
        // The store is already gone; nothing to record into.
      }
    }
    unawaited(_states?.cancel());
    unawaited(_session?.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final detail = await ref.read(youtubeVodProvider).detail(widget.video);
      if (!mounted) return;
      setState(() => _detail = detail);
      if (detail.commentsContinuation != null) unawaited(_loadComments(reset: true));
    } on Object catch (e) {
      if (mounted) setState(() => _error = overseasErrorText(e));
    }
  }

  Future<void> _open({PublicVideoQuality? quality}) async {
    try {
      var selected = quality;
      if (selected == null) {
        final parts = await ref.read(youtubeVodProvider).playParts(widget.video);
        _qualities = parts.firstOrNull?.qualities ?? const [];
        selected = _qualities.firstOrNull;
      }
      if (!mounted || selected == null) return;
      final session = _session ??= ref.read(playbackSessionFactoryProvider)();
      // Position only, for the history record; the page does not
      // rebuild on playback ticks.
      _states ??= session.states.listen((state) => _playbackState = state);
      await session.open(
        PlaybackRequest(
          site: 'youtube',
          plan: PlaybackPlan.of(
            LivePlayUrlResolution.lines([LivePlayLine(selected.url, headers: selected.headers)]),
            onDemand: true,
          ),
        ),
      );
      if (quality == null) {
        if (widget.resumeMs > 0) await session.seek(Duration(milliseconds: widget.resumeMs));
        _recorded = true;
        final video = _video;
        unawaited(
          VodHistoryStore.recordOverseas(ref.read(storeProvider).database, 'youtube', video.id, {
            'id': video.id,
            'title': video.title,
            'author': video.author,
            'authorId': video.authorId,
            'cover': video.cover,
            'durationMs': video.duration.inMilliseconds,
            'positionMs': widget.resumeMs,
          }).catchError((Object _) {}),
        );
      }
      if (mounted) {
        setState(() {
          _qualityId = selected!.id;
          _playError = null;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _playError = overseasErrorText(e));
    }
  }

  Future<void> _loadMarks() async {
    try {
      final collect = await OverseasMarks.isMarked(ref, 'collect', 'youtube', widget.video.id);
      final later = await OverseasMarks.isMarked(ref, 'later', 'youtube', widget.video.id);
      if (mounted) {
        setState(() {
          _markedCollect = collect;
          _markedLater = later;
        });
      }
    } on Object {
      // Marks are optional decoration.
    }
  }

  Future<void> _toggleMark(String kind) async {
    final video = _video;
    final marked = await OverseasMarks.toggle(ref, kind, 'youtube', video.id, {
      'id': video.id,
      'title': video.title,
      'author': video.author,
      'authorId': video.authorId,
      'cover': video.cover,
    });
    if (!mounted) return;
    setState(() {
      if (kind == 'collect') _markedCollect = marked;
      if (kind == 'later') _markedLater = marked;
    });
  }

  Future<void> _loadComments({bool reset = false}) async {
    final token = reset ? _detail?.commentsContinuation : _commentsContinuation;
    if (token == null || _commentsLoading) return;
    setState(() => _commentsLoading = true);
    try {
      final page = await ref.read(youtubeVodProvider).comments(token);
      if (!mounted) return;
      setState(() {
        _comments = reset ? page.items : [..._comments, ...page.items];
        _commentsContinuation = page.continuation;
        _commentsLoading = false;
        _commentsError = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _commentsLoading = false;
          _commentsError = overseasErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final detail = _detail;
    final glass = vodGlassTopBarEnabled(ref);
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        leading: adaptiveDetailLeading(context),
        title: Text(video.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: ListView(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(
                color: OnVideoColors.ground,
                child: _playError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _playError!,
                                style: const TextStyle(color: OnVideoColors.foreground),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              FilledButton(onPressed: () => unawaited(_open()), child: Text(i18n('retry'))),
                            ],
                          ),
                        ),
                      )
                    : _session != null
                    ? LiveVideoView(session: _session!)
                    : const Center(child: CircularProgressIndicator()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(video.title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (video.viewText.isNotEmpty) video.viewText,
                      if (video.publishedText.isNotEmpty) video.publishedText,
                      if (detail != null && detail.likeText.isNotEmpty) '♥ ${detail.likeText}',
                    ].join(' · '),
                  ),
                  if (_qualities.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final quality in _qualities)
                            ChoiceChip(
                              label: Text(quality.label),
                              selected: quality.id == _qualityId,
                              onSelected: (_) => unawaited(_open(quality: quality)),
                            ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(child: Icon(AppIcons.account)),
                          title: Text(video.author),
                          onTap: video.authorId.isEmpty
                              ? null
                              : () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) => YouTubeChannelPage(channelId: video.authorId, name: video.author),
                                  ),
                                ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(_markedCollect ? AppIcons.homeFavoritesSelected : AppIcons.homeFavorites),
                        tooltip: i18n('youtube_vod_collect'),
                        onPressed: () => unawaited(_toggleMark('collect')),
                      ),
                      if (offlineDownloadsSupported)
                        IconButton(
                          icon: const Icon(AppIcons.download),
                          tooltip: i18n('downloads_download_episode'),
                          onPressed: _qualities.isEmpty
                              ? null
                              : () {
                                  final quality = _qualities.firstWhere(
                                    (q) => q.id == _qualityId,
                                    orElse: () => _qualities.first,
                                  );
                                  unawaited(
                                    enqueueOfflineStream(
                                      ref,
                                      source: 'youtube',
                                      itemKey: video.id,
                                      title: video.title,
                                      url: quality.url,
                                      headers: quality.headers,
                                    ),
                                  );
                                },
                        ),
                      IconButton(
                        icon: const Icon(AppIcons.watchHistory),
                        tooltip: i18n('youtube_vod_later'),
                        isSelected: _markedLater,
                        onPressed: () => unawaited(_toggleMark('later')),
                      ),
                    ],
                  ),
                  if (detail != null && detail.description.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(i18n('youtube_vod_description')),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(detail.description)),
                        ),
                      ],
                    ),
                  if (_error != null) Text(_error!),
                ],
              ),
            ),
            const Divider(),
            ListTile(title: Text(i18n('youtube_vod_comments'))),
            if (detail != null && detail.commentsContinuation == null)
              ListTile(title: Text(i18n('youtube_vod_no_comments')))
            else if (_commentsError != null && _comments.isEmpty)
              ListTile(
                title: Text(_commentsError!),
                trailing: TextButton(
                  onPressed: () => unawaited(_loadComments(reset: true)),
                  child: Text(i18n('retry')),
                ),
              )
            else ...[
              for (final comment in _comments)
                ListTile(
                  leading: CircleAvatar(backgroundImage: comment.avatar.isEmpty ? null : NetworkImage(comment.avatar)),
                  title: Text('${comment.author} · ${comment.publishedText}'),
                  subtitle: Text(comment.text),
                  trailing: Text(comment.likeText),
                ),
              if (_commentsLoading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_commentsContinuation != null)
                TextButton(onPressed: () => unawaited(_loadComments()), child: Text(i18n('load_more'))),
            ],
            const Divider(),
            ListTile(title: Text(i18n('youtube_vod_related'))),
            if (detail == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              for (final related in detail.related) _YtVideoTile(video: related),
          ],
        ),
      ),
    );
  }
}

/// YouTube channel page: header and videos tab.
class YouTubeChannelPage extends ConsumerStatefulWidget {
  /// Creates the channel page.
  const new({required this.channelId, this.name = '', super.key});

  /// Channel id (`UC…`).
  final String channelId;

  /// Known channel name for the app bar before loading.
  final String name;
  @override
  ConsumerState<YouTubeChannelPage> createState() => _YouTubeChannelPageState();
}

class _YouTubeChannelPageState extends ConsumerState<YouTubeChannelPage> {
  YtChannel? _channel;
  List<YtVideo> _items = const [];
  String? _continuation;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    setState(() => _loading = true);
    try {
      final result = await ref
          .read(youtubeVodProvider)
          .channel(widget.channelId, continuation: reset ? null : _continuation);
      if (!mounted) return;
      setState(() {
        if (result.channel.name.isNotEmpty) _channel = result.channel;
        _items = reset ? result.page.items : [..._items, ...result.page.items];
        _continuation = result.page.continuation;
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
    final channel = _channel;
    return Scaffold(
      appBar: AppBar(title: Text(channel?.name ?? widget.name)),
      body: Column(
        children: [
          if (channel != null)
            ListTile(
              leading: CircleAvatar(backgroundImage: channel.avatar.isEmpty ? null : NetworkImage(channel.avatar)),
              title: Text(channel.name),
              subtitle: Text(
                [
                  if (channel.handle.isNotEmpty) channel.handle,
                  if (channel.subscriberText.isNotEmpty) channel.subscriberText,
                ].join(' · '),
              ),
            ),
          Expanded(
            child: _loading && _items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _items.isEmpty
                ? OverseasErrorView(message: _error!, onRetry: () => unawaited(_load(reset: true)))
                : _YtVideoList(
                    items: _items,
                    hasMore: _continuation != null,
                    loading: _loading,
                    onMore: () => unawaited(_load()),
                  ),
          ),
        ],
      ),
    );
  }
}
