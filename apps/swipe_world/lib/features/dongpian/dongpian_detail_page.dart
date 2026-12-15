import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/features/dongpian/dongpian_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:swipe_world/shared/film_player_page.dart';
import 'package:vod_dongpian/vod_dongpian.dart';

/// Dongpian work detail: synopsis, local follow toggle, season/variant
/// chips and the episode grid, resuming at the last-watched episode.
/// Playback lines resolve through the client's line picker.
class DongpianDetailPage extends ConsumerStatefulWidget {
  /// Creates the page for variant [variantId]; [autoResume] starts
  /// playback at the last-watched episode once loaded (unified
  /// history).
  const new({required this.variantId, this.autoResume = false, super.key});

  /// Variant id (card id).
  final String variantId;

  /// Whether to play the resume episode as soon as the detail loads.
  final bool autoResume;

  @override
  ConsumerState<DongpianDetailPage> createState() => _DongpianDetailPageState();
}

class _DongpianDetailPageState extends ConsumerState<DongpianDetailPage> {
  DongpianWorkDetail? _detail;
  List<DongpianEpisode> _episodes = const [];
  bool _followed = false;
  bool _autoResumed = false;
  int? _progressIndex;
  String? _error;

  DongpianClient get _client => ref.read(dongpianClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final detail = await _client.detail(widget.variantId);
      final episodes = await _client.allEpisodes(widget.variantId);
      final followed = await FilmMarks.isMarked(ref, 'follow', 'dongpian', widget.variantId);
      final progress = await FilmMarks.get(ref, 'progress', 'dongpian', widget.variantId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _episodes = episodes;
        _followed = followed;
        _progressIndex = (progress?['episodeIndex'] as num?)?.toInt();
        _error = null;
      });
      if (widget.autoResume && !_autoResumed && episodes.isNotEmpty) {
        _autoResumed = true;
        _play((_progressIndex ?? 0).clamp(0, episodes.length - 1));
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<FilmStream> _resolveEpisode(int index, {String preferred = ''}) async {
    try {
      await _client.ensureGuestSession();
    } on Object {
      // An imported cookie or a later retry may still resolve.
    }
    final stream = await _client.resolvePlayable(_episodes[index].token, preferredProviderId: preferred);
    return FilmStream(
      url: stream.streamUrl,
      headers: stream.headers,
      options: [
        for (final line in stream.lines)
          FilmStreamOption(
            label: line.label.isEmpty ? line.providerId : line.label,
            selected: line.providerId == stream.providerId && line.label == stream.label,
            resolve: () => _resolveEpisode(index, preferred: line.id.isEmpty ? line.providerId : line.id),
          ),
      ],
    );
  }

  void _play(int index) {
    final detail = _detail;
    if (detail == null || _episodes.isEmpty) return;
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => FilmPlayerPage(
                title: detail.card.title,
                site: 'dongpian',
                episodeCount: _episodes.length,
                startIndex: index,
                episodeLabel: (i) => _episodes[i].title.isEmpty
                    ? i18n('hongguo_episode_n', args: {'episode': '${_episodes[i].number}'})
                    : _episodes[i].title,
                resolve: _resolveEpisode,
                onOpened: (i) => unawaited(
                  FilmMarks.put(ref, 'progress', 'dongpian', widget.variantId, {
                    ...dongpianCardPayload(detail.card),
                    'episodeIndex': i,
                    'episodeNumber': _episodes[i].number,
                  }),
                ),
              ),
            ),
          )
          .then((_) => unawaited(_load())),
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
        title: Text(detail?.card.title ?? i18n('dongpian_title')),
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: switch ((detail, _error)) {
          (null, final String error) => FilmErrorView(message: error, onRetry: () => unawaited(_load())),
          (null, null) => const Center(child: CircularProgressIndicator()),
          (final DongpianWorkDetail detail, _) => _content(detail),
        },
      ),
    );
  }

  Widget _content(DongpianWorkDetail detail) {
    final card = detail.card;
    final resume = _episodes.isEmpty ? 0 : (_progressIndex ?? 0).clamp(0, _episodes.length - 1);
    final description = detail.description.isNotEmpty ? detail.description : card.description;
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
                child: FilmCover(url: card.posterUrl),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(card.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (card.score.isNotEmpty) card.score,
                      if (card.year > 0) '${card.year}',
                      if (card.area.isNotEmpty) card.area,
                      if (detail.episodeProgressText.isNotEmpty) detail.episodeProgressText,
                    ].join(' · '),
                  ),
                  if (card.actors.isNotEmpty) ...[const SizedBox(height: 6), Text(card.actors.join(' / '))],
                  if (card.directors.isNotEmpty) ...[const SizedBox(height: 4), Text(card.directors.join(' / '))],
                  if (card.genres.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, children: [for (final genre in card.genres) Chip(label: Text(genre))]),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(i18n('film_intro'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(description),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _episodes.isEmpty ? null : () => _play(resume),
                icon: const Icon(AppIcons.vodCatalog),
                label: Text(
                  _progressIndex == null || _episodes.isEmpty
                      ? i18n('film_play_first')
                      : i18n('film_resume', args: {'episode': '${_episodes[resume].number}'}),
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () => unawaited(
                FilmMarks.toggle(ref, 'follow', 'dongpian', widget.variantId, dongpianCardPayload(card)).then((
                  followed,
                ) {
                  if (mounted) setState(() => _followed = followed);
                }),
              ),
              icon: Icon(_followed ? AppIcons.homeFavoritesSelected : AppIcons.homeFavorites),
              label: Text(_followed ? i18n('film_followed') : i18n('film_follow')),
            ),
          ],
        ),
        if (detail.variants.length > 1) ...[
          const SizedBox(height: 20),
          Text(i18n('dongpian_variants'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final variant in detail.variants)
                ChoiceChip(
                  label: Text(variant.season.isEmpty ? variant.title : variant.season),
                  selected: variant.id == widget.variantId,
                  onSelected: variant.id == widget.variantId
                      ? null
                      : (_) => Navigator.of(context)
                            .push<void>(MaterialPageRoute(builder: (_) => DongpianDetailPage(variantId: variant.id))),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Text(
          i18n('film_episodes', args: {'count': '${_episodes.length}'}),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        if (_episodes.isEmpty)
          Text(i18n('film_empty'))
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              childAspectRatio: 1.4,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: _episodes.length,
            itemBuilder: (context, index) => OutlinedButton(
              onPressed: () => _play(index),
              style: index == _progressIndex
                  ? OutlinedButton.styleFrom(side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2))
                  : null,
              child: Text('${_episodes[index].number}'),
            ),
          ),
      ],
    );
  }
}
