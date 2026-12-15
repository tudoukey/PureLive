import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/hongguo_gateway.dart';
import 'package:swipe_world/features/hongguo/hongguo_cover.dart';
import 'package:swipe_world/features/hongguo/hongguo_marks.dart';
import 'package:swipe_world/features/hongguo/hongguo_page.dart';
import 'package:swipe_world/features/hongguo/hongguo_player_page.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// Series detail: synopsis, follow toggle, episode grid (resuming at the
/// last-watched episode) and recommendations.
class HongguoSeriesPage extends ConsumerStatefulWidget {
  /// Creates the page for [seriesId]; [autoResume] starts playback at
  /// the last-watched episode once loaded (unified history).
  const new({required this.seriesId, this.autoResume = false, super.key});

  /// Series id.
  final String seriesId;

  /// Whether to play the resume episode as soon as the detail loads.
  final bool autoResume;

  @override
  ConsumerState<HongguoSeriesPage> createState() => _HongguoSeriesPageState();
}

class _HongguoSeriesPageState extends ConsumerState<HongguoSeriesPage> {
  HgSeriesDetail? _detail;
  bool _followed = false;
  bool _autoResumed = false;
  int? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final detail = await ref.read(hongguoGatewayProvider).series(widget.seriesId);
      final followed = await HongguoMarks.isFollowed(ref, widget.seriesId);
      final progress = await HongguoMarks.progress(ref, widget.seriesId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _followed = followed;
        _progress = progress;
        _error = null;
      });
      if (widget.autoResume && !_autoResumed && detail.episodes.isNotEmpty) {
        _autoResumed = true;
        final resume = progress == null
            ? 0
            : detail.episodes.indexWhere((ep) => ep.index == progress).clamp(0, detail.episodes.length - 1);
        _play(resume);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e is HongguoGatewayException ? e.message : '$e');
    }
  }

  void _play(int episodePosition) {
    final detail = _detail;
    if (detail == null || detail.episodes.isEmpty) return;
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => HongguoPlayerPage(detail: detail, startPosition: episodePosition),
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
        title: Text(detail?.series.title ?? i18n('hongguo_title')),
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: switch ((detail, _error)) {
          (null, final String error) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => unawaited(_load()), child: Text(i18n('retry'))),
              ],
            ),
          ),
          (null, null) => const Center(child: CircularProgressIndicator()),
          (final HgSeriesDetail detail, _) => _content(detail),
        },
      ),
    );
  }

  Widget _content(HgSeriesDetail detail) {
    final series = detail.series;
    final resume = _progress == null
        ? 0
        : detail.episodes.indexWhere((ep) => ep.index == _progress).clamp(0, detail.episodes.length - 1);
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
                child: HongguoCover(url: series.coverUrl),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(series.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (series.score.isNotEmpty) series.score,
                      if (series.category.isNotEmpty) series.category,
                      if (series.displayStatus.isNotEmpty) series.displayStatus,
                    ].join(' · '),
                  ),
                  if (series.actors.isNotEmpty) ...[const SizedBox(height: 6), Text(series.actors.join(' / '))],
                  if (series.tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, children: [for (final tag in series.tags) Chip(label: Text(tag))]),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (series.abstract.isNotEmpty) ...[const SizedBox(height: 16), Text(series.abstract)],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: detail.episodes.isEmpty ? null : () => _play(resume),
                icon: const Icon(AppIcons.vodCatalog),
                label: Text(
                  _progress == null
                      ? i18n('hongguo_play_first')
                      : i18n('hongguo_resume', args: {'episode': '$_progress'}),
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () => unawaited(
                HongguoMarks.toggleFollow(ref, series).then((followed) {
                  if (mounted) setState(() => _followed = followed);
                }),
              ),
              icon: Icon(_followed ? AppIcons.homeFavoritesSelected : AppIcons.homeFavorites),
              label: Text(_followed ? i18n('hongguo_followed') : i18n('hongguo_follow')),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          i18n('hongguo_episodes', args: {'count': '${detail.episodes.length}'}),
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
              style: episode.index == _progress
                  ? OutlinedButton.styleFrom(side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2))
                  : null,
              child: Text('${episode.index}'),
            );
          },
        ),
        if (detail.recommends.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(i18n('hongguo_recommends'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: detail.recommends.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) => SizedBox(
                width: 110,
                child: HongguoSeriesCard(
                  series: detail.recommends[index],
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: detail.recommends[index].id)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
