import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/features/renren/renren_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:swipe_world/shared/film_player_page.dart';
import 'package:vod_renren/vod_renren.dart';

/// Renren drama detail: synopsis, local follow toggle, seasons, episode
/// grid (resuming at the last-watched episode), trailers, comments and
/// recommendations.
class RenrenDetailPage extends ConsumerStatefulWidget {
  /// Creates the page for [dramaId]; [autoResume] starts playback at
  /// the last-watched episode once loaded (unified history).
  const new({required this.dramaId, this.autoResume = false, super.key});

  /// Drama id.
  final String dramaId;

  /// Whether to play the resume episode as soon as the detail loads.
  final bool autoResume;

  @override
  ConsumerState<RenrenDetailPage> createState() => _RenrenDetailPageState();
}

class _RenrenDetailPageState extends ConsumerState<RenrenDetailPage> {
  RenrenDramaDetail? _detail;
  String _intro = '';
  List<RenrenDrama> _recommends = const [];
  bool _followed = false;
  bool _autoResumed = false;
  int? _progressIndex;
  String? _error;

  RenrenClient get _client => ref.read(renrenClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final detail = await _client.dramaPage(widget.dramaId);
      final followed = await FilmMarks.isMarked(ref, 'follow', 'renren', widget.dramaId);
      final progress = await FilmMarks.get(ref, 'progress', 'renren', widget.dramaId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _followed = followed;
        _progressIndex = (progress?['episodeIndex'] as num?)?.toInt();
        _error = null;
      });
      unawaited(_loadSecondary(detail));
      if (widget.autoResume && !_autoResumed && detail.episodes.isNotEmpty) {
        _autoResumed = true;
        _play((_progressIndex ?? 0).clamp(0, detail.episodes.length - 1));
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadSecondary(RenrenDramaDetail detail) async {
    try {
      final intro = detail.intro.isNotEmpty ? detail.intro : await _client.dramaIntro(widget.dramaId);
      if (mounted && intro.isNotEmpty) setState(() => _intro = intro);
    } on Object {
      // The brief on the drama itself still shows.
    }
    try {
      final recommends = await _client.dramaRecommend(widget.dramaId);
      if (mounted) setState(() => _recommends = recommends);
    } on Object {
      // Recommendations are optional.
    }
  }

  Future<FilmStream> _resolveEpisode(RenrenDramaDetail detail, int index, {String quality = ''}) async {
    final episode = detail.episodes[index];
    final playback = await _client.resolvePlay(detail.drama.id, episode.sid, quality: quality);
    return FilmStream(
      url: playback.url,
      headers: playback.headers,
      options: [
        for (final option in playback.qualities)
          if (option.canPlay)
            FilmStreamOption(
              label: option.label.isEmpty ? option.code : option.label,
              selected: option.code == playback.quality,
              resolve: () => _resolveEpisode(detail, index, quality: option.code),
            ),
      ],
    );
  }

  void _play(int index) {
    final detail = _detail;
    if (detail == null || detail.episodes.isEmpty) return;
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => FilmPlayerPage(
                title: detail.drama.title,
                site: 'renren',
                episodeCount: detail.episodes.length,
                startIndex: index,
                episodeLabel: (i) => i18n('hongguo_episode_n', args: {'episode': '${detail.episodes[i].episodeNo}'}),
                resolve: (i) => _resolveEpisode(detail, i),
                onOpened: (i) => unawaited(
                  FilmMarks.put(ref, 'progress', 'renren', detail.drama.id, {
                    ...renrenDramaPayload(detail.drama),
                    'episodeIndex': i,
                    'episodeNo': detail.episodes[i].episodeNo,
                  }),
                ),
              ),
            ),
          )
          .then((_) => unawaited(_load())),
    );
  }

  void _playTrailer(RenrenTrailer trailer) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FilmPlayerPage(
          title: trailer.title.isEmpty ? _detail?.drama.title ?? '' : trailer.title,
          site: 'renren',
          episodeCount: 1,
          startIndex: 0,
          episodeLabel: (_) => i18n('renren_trailers'),
          resolve: (_) async => FilmStream(url: trailer.url, headers: _client.mediaHeaders),
        ),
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
        title: Text(detail?.drama.title ?? i18n('renren_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.comment),
            tooltip: i18n('renren_comments'),
            onPressed: detail == null
                ? null
                : () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => _CommentsSheet(dramaId: widget.dramaId),
                  ),
          ),
        ],
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: switch ((detail, _error)) {
          (null, final String error) => FilmErrorView(message: error, onRetry: () => unawaited(_load())),
          (null, null) => const Center(child: CircularProgressIndicator()),
          (final RenrenDramaDetail detail, _) => _content(detail),
        },
      ),
    );
  }

  Widget _content(RenrenDramaDetail detail) {
    final drama = detail.drama;
    final resume = (_progressIndex ?? 0).clamp(0, detail.episodes.isEmpty ? 0 : detail.episodes.length - 1);
    final intro = _intro.isNotEmpty ? _intro : drama.brief;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              height: 150,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: FilmCover(url: drama.coverUrl, headers: _client.mediaHeaders),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(drama.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (drama.score.isNotEmpty) drama.score,
                      if (drama.year.isNotEmpty) drama.year,
                      if (drama.area.isNotEmpty) drama.area,
                      if (drama.statusText.isNotEmpty) drama.statusText,
                    ].join(' · '),
                  ),
                  if (drama.actors.isNotEmpty) ...[const SizedBox(height: 6), Text(drama.actors)],
                  if (drama.director.isNotEmpty) ...[const SizedBox(height: 4), Text(drama.director)],
                  if (drama.tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, children: [for (final tag in drama.tags) Chip(label: Text(tag))]),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (intro.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(i18n('film_intro'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(intro),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: detail.episodes.isEmpty ? null : () => _play(resume),
                icon: const Icon(AppIcons.vodCatalog),
                label: Text(
                  _progressIndex == null
                      ? i18n('film_play_first')
                      : i18n('film_resume', args: {'episode': '${detail.episodes[resume].episodeNo}'}),
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () => unawaited(
                FilmMarks.toggle(ref, 'follow', 'renren', drama.id, renrenDramaPayload(drama)).then((followed) {
                  if (mounted) setState(() => _followed = followed);
                }),
              ),
              icon: Icon(_followed ? AppIcons.homeFavoritesSelected : AppIcons.homeFavorites),
              label: Text(_followed ? i18n('film_followed') : i18n('film_follow')),
            ),
          ],
        ),
        if (detail.seasons.length > 1) ...[
          const SizedBox(height: 20),
          Text(i18n('renren_seasons'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final season in detail.seasons)
                ChoiceChip(
                  label: Text(season.label.isEmpty ? season.title : season.label),
                  selected: season.dramaId == drama.id,
                  onSelected: season.dramaId == drama.id
                      ? null
                      : (_) => Navigator.of(context)
                            .push<void>(MaterialPageRoute(builder: (_) => RenrenDetailPage(dramaId: season.dramaId))),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Text(
          i18n('film_episodes', args: {'count': '${detail.episodes.length}'}),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            childAspectRatio: 1.4,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: detail.episodes.length,
          itemBuilder: (context, index) {
            final episode = detail.episodes[index];
            return OutlinedButton(
              onPressed: () => _play(index),
              style: index == _progressIndex
                  ? OutlinedButton.styleFrom(side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2))
                  : null,
              child: Text(episode.text.isEmpty ? '${episode.episodeNo}' : episode.text),
            );
          },
        ),
        if (detail.trailers.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(i18n('renren_trailers'), style: Theme.of(context).textTheme.titleMedium),
          for (final trailer in detail.trailers)
            ListTile(
              leading: const Icon(AppIcons.vodCatalog),
              title: Text(trailer.title.isEmpty ? i18n('renren_trailers') : trailer.title),
              onTap: trailer.url.isEmpty ? null : () => _playTrailer(trailer),
            ),
        ],
        if (_recommends.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(i18n('film_recommends'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          SizedBox(
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _recommends.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) => SizedBox(
                width: 110,
                child: RenrenDramaCard(
                  drama: _recommends[index],
                  onTap: () => Navigator.of(context)
                      .push<void>(MaterialPageRoute(builder: (_) => RenrenDetailPage(dramaId: _recommends[index].id))),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Drama comments, paged.
class _CommentsSheet extends ConsumerStatefulWidget {
  const new({required this.dramaId});

  final String dramaId;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  List<RenrenComment> _comments = const [];
  int _page = 0;
  bool _hasMore = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final page = await ref.read(renrenClientProvider).comments(widget.dramaId, page: _page + 1);
      if (!mounted) return;
      setState(() {
        _page = page.page;
        _comments = [..._comments, ...page.items];
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.65,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(i18n('renren_comments'), style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(
            child: _loading && _comments.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _comments.isEmpty
                ? FilmErrorView(message: _error!, onRetry: () => unawaited(_load()))
                : _comments.isEmpty
                ? Center(child: Text(i18n('film_empty')))
                : ListView.builder(
                    itemCount: _comments.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _comments.length) {
                        return TextButton(
                          onPressed: _loading ? null : () => unawaited(_load()),
                          child: Text(i18n('load_more')),
                        );
                      }
                      final comment = _comments[index];
                      return ListTile(title: Text(comment.author), subtitle: Text(comment.content));
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
