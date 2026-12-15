import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:vod_renren/vod_renren.dart';

/// Local-mark payload of a drama (display data only).
Map<String, Object?> renrenDramaPayload(RenrenDrama drama) => {
  'id': drama.id,
  'title': drama.title,
  'coverUrl': drama.coverUrl,
  'score': drama.score,
  'statusText': drama.statusText,
  'year': drama.year,
};

/// A drama rebuilt from a local-mark payload.
RenrenDrama renrenDramaFromPayload(Map<String, Object?> json) => RenrenDrama(
  id: '${json['id'] ?? ''}',
  title: '${json['title'] ?? ''}',
  coverUrl: '${json['coverUrl'] ?? ''}',
  score: '${json['score'] ?? ''}',
  statusText: '${json['statusText'] ?? ''}',
  year: '${json['year'] ?? ''}',
);

/// One drama poster card (covers want the media referer).
class RenrenDramaCard extends ConsumerWidget {
  /// Creates a card.
  const new({required this.drama, required this.onTap, super.key});

  /// The drama.
  final RenrenDrama drama;

  /// Opens the drama.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilmCard(
      title: drama.title,
      subtitle: [
        if (drama.score.isNotEmpty) drama.score,
        if (drama.statusText.isNotEmpty) drama.statusText,
        if (drama.year.isNotEmpty) drama.year,
      ].join(' · '),
      coverUrl: drama.coverUrl,
      coverHeaders: ref.read(renrenClientProvider).mediaHeaders,
      onTap: onTap,
    );
  }
}
