import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:vod_dongpian/vod_dongpian.dart';

/// Local-mark payload of a card (display data only).
Map<String, Object?> dongpianCardPayload(DongpianCard card) => {
  'id': card.id,
  'title': card.title,
  'posterUrl': card.posterUrl,
  'score': card.score,
  'remarks': card.remarks,
  'year': card.year,
};

/// A card rebuilt from a local-mark payload.
DongpianCard dongpianCardFromPayload(Map<String, Object?> json) => DongpianCard(
  id: '${json['id'] ?? ''}',
  title: '${json['title'] ?? ''}',
  posterUrl: '${json['posterUrl'] ?? ''}',
  score: '${json['score'] ?? ''}',
  remarks: '${json['remarks'] ?? ''}',
  year: (json['year'] as num?)?.toInt() ?? 0,
);

/// One card poster.
class DongpianCardWidget extends StatelessWidget {
  /// Creates a card.
  const new({required this.card, required this.onTap, super.key});

  /// The card.
  final DongpianCard card;

  /// Opens the work.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilmCard(
      title: card.title,
      subtitle: [
        if (card.score.isNotEmpty) card.score,
        if (card.remarks.isNotEmpty) card.remarks,
        if (card.year > 0) '${card.year}',
      ].join(' · '),
      coverUrl: card.posterUrl,
      onTap: onTap,
    );
  }
}
