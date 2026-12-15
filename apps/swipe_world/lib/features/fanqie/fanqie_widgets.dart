import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/film_marks.dart';

/// A display string for a contract field, whatever its exact type.
String fanqieText(Object? value) => value == null ? '' : '$value'.trim();

/// Word count as shown on cards: raw under a万， one decimal above.
String fanqieWordCount(int count) {
  if (count <= 0) return '';
  if (count < 10000) return i18n('fanqie_words', args: {'count': '$count'});
  final wan = count / 10000;
  final text = wan >= 100 ? wan.toStringAsFixed(0) : wan.toStringAsFixed(1);
  return i18n('fanqie_words_wan', args: {'count': text});
}

/// Shelf payload of a book (display metadata only).
Map<String, Object?> fanqieBookPayload(FanqieBook book) => {
  'id': fanqieText(book.id),
  'title': fanqieText(book.title),
  'author': fanqieText(book.author),
  'coverUrl': fanqieText(book.coverUrl),
  'category': fanqieText(book.category),
  'status': fanqieText(book.status),
  'chapterCount': book.chapterCount,
};

/// The meta line under a book title: author, category, status, score.
String fanqieBookMeta(FanqieBook book) => [
  fanqieText(book.author),
  fanqieText(book.category),
  fanqieText(book.status),
  if (book.score > 0) book.score.toStringAsFixed(1),
].where((part) => part.isNotEmpty).join(' · ');

/// A book cover with the shared placeholder.
class FanqieCover extends StatelessWidget {
  /// Creates a cover for [url].
  const new({required this.url, super.key});

  /// Cover URL, empty for the placeholder.
  final String url;

  @override
  Widget build(BuildContext context) => FilmCover(url: url);
}

/// One book poster card in a grid: cover, title, meta line.
class FanqieBookCard extends StatelessWidget {
  /// Creates a card.
  const new({required this.book, required this.onTap, super.key});

  /// The book.
  final FanqieBook book;

  /// Opens the book.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilmCard(
    title: fanqieText(book.title),
    subtitle: fanqieBookMeta(book),
    coverUrl: fanqieText(book.coverUrl),
    onTap: onTap,
  );
}

/// One book row (ranking, search, category lists): rank number when
/// given, cover, title, meta and a two-line intro.
class FanqieBookTile extends StatelessWidget {
  /// Creates a tile; [rank] shows a leading number when positive.
  const new({required this.book, required this.onTap, this.rank = 0, super.key});

  /// The book.
  final FanqieBook book;

  /// Opens the book.
  final VoidCallback onTap;

  /// 1-based rank, or 0 for none.
  final int rank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final intro = fanqieText(book.intro);
    return ListTile(
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rank > 0)
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: rank <= 3 ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          SizedBox(
            width: 44,
            height: 60,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: FanqieCover(url: fanqieText(book.coverUrl)),
            ),
          ),
        ],
      ),
      title: Text(fanqieText(book.title), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fanqieBookMeta(book), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (intro.isNotEmpty) Text(intro, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
      isThreeLine: intro.isNotEmpty,
      onTap: onTap,
    );
  }
}

/// Empty/error body with retry, matching the film pages.
class FanqieErrorView extends StatelessWidget {
  /// Creates the view.
  const new({required this.message, required this.onRetry, super.key});

  /// Message shown.
  final String message;

  /// Retry action.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FilmErrorView(message: message, onRetry: onRetry);
}
