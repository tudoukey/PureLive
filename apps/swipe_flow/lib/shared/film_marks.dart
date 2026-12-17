import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/services.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:swipe_flow/shared/images.dart';

/// On-device TVBox marks (follow / collect / progress and
/// the TVBox subscription source). They live in `film_local_marks`
/// (schema 8), keyed by platform + item id; payloads carry display data
/// only, never media URLs or credentials.
abstract final class FilmMarks {
  /// Whether [itemId] of [platform] carries mark [kind].
  static Future<bool> isMarked(WidgetRef ref, String kind, String platform, String itemId) async {
    final rows = await _db(ref).rows(
      'SELECT item_id FROM film_local_marks WHERE kind = ? AND platform = ? AND item_id = ?',
      [kind, platform, itemId],
    );
    return rows.isNotEmpty;
  }

  /// Toggles mark [kind] on [itemId], storing [payload]; returns the new
  /// state.
  static Future<bool> toggle(
    WidgetRef ref,
    String kind,
    String platform,
    String itemId,
    Map<String, Object?> payload,
  ) async {
    if (await isMarked(ref, kind, platform, itemId)) {
      await remove(ref, kind, platform, itemId);
      return false;
    }
    await put(ref, kind, platform, itemId, payload);
    return true;
  }

  /// Payloads of mark [kind] on [platform], newest first.
  static Future<List<Map<String, Object?>>> list(WidgetRef ref, String kind, String platform) async {
    final rows = await _db(
      ref,
    ).rows('SELECT payload FROM film_local_marks WHERE kind = ? AND platform = ? ORDER BY at DESC', [kind, platform]);
    return [
      for (final row in rows)
        if (jsonDecode(row.read<String>('payload')) case final Map<String, Object?> json) json,
    ];
  }

  /// The payload of one mark, or null.
  static Future<Map<String, Object?>?> get(WidgetRef ref, String kind, String platform, String itemId) async {
    final rows = await _db(ref).rows(
      'SELECT payload FROM film_local_marks WHERE kind = ? AND platform = ? AND item_id = ?',
      [kind, platform, itemId],
    );
    if (rows.isEmpty) return null;
    final json = jsonDecode(rows.single.read<String>('payload'));
    return json is Map<String, Object?> ? json : null;
  }

  /// Stores (or replaces) one mark.
  static Future<void> put(
    WidgetRef ref,
    String kind,
    String platform,
    String itemId,
    Map<String, Object?> payload,
  ) async {
    final db = _db(ref);
    await db.write({StoreTables.filmLocalMarks}, () async {
      await db.run(
        'INSERT OR REPLACE INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)',
        [kind, platform, itemId, jsonEncode(payload), DateTime.now().millisecondsSinceEpoch],
      );
    });
  }

  /// Removes one mark.
  static Future<void> remove(WidgetRef ref, String kind, String platform, String itemId) async {
    final db = _db(ref);
    await db.write({StoreTables.filmLocalMarks}, () async {
      await db.run('DELETE FROM film_local_marks WHERE kind = ? AND platform = ? AND item_id = ?', [
        kind,
        platform,
        itemId,
      ]);
    });
  }

  static StoreDatabase _db(WidgetRef ref) => ref.read(storeProvider).database;
}

/// A film cover; [headers] for CDNs that want a referer.
class FilmCover extends StatefulWidget {
  /// Creates a cover for [url].
  const new({required this.url, this.headers = const {}, super.key});

  /// Cover URL, empty for the placeholder.
  final String url;

  /// Headers the image CDN requires.
  final Map<String, String> headers;

  @override
  State<FilmCover> createState() => _FilmCoverState();
}

class _FilmCoverState extends State<FilmCover> {
  bool _httpsRetry = false;

  Widget _placeholder(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(
      child: Icon(Icons.movie_outlined, color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  @override
  Widget build(BuildContext context) {
    var url = widget.url.trim();
    if (url.startsWith('//')) url = 'https:$url';
    if (_httpsRetry && url.startsWith('http://')) url = 'https://${url.substring(7)}';
    if (url.isEmpty) return _placeholder(context);
    final headers = <String, String>{...?networkImageHeaders(url), ...widget.headers};
    if (!headers.keys.any((k) => k.toLowerCase() == 'referer')) {
      final uri = Uri.tryParse(url);
      if (uri != null && uri.host.isNotEmpty) {
        // Douban's image CDN 403s unless the referer is Douban itself;
        // spider home lists commonly carry doubanio posters.
        headers['Referer'] = uri.host.contains('doubanio.com')
            ? 'https://movie.douban.com/'
            : '${uri.scheme}://${uri.host}/';
      }
    }
    return Image.network(
      url,
      headers: headers,
      fit: BoxFit.cover,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
          frame == null && !wasSynchronouslyLoaded ? _placeholder(context) : child,
      errorBuilder: (context, error, stack) {
        if (!_httpsRetry && url.startsWith('http://')) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _httpsRetry = true);
          });
        }
        return _placeholder(context);
      },
    );
  }
}

/// One poster card in a film grid: cover, title, meta line.
class FilmCard extends StatelessWidget {
  /// Creates a card.
  const new({
    required this.title,
    required this.coverUrl,
    required this.onTap,
    this.subtitle = '',
    this.coverHeaders = const {},
    super.key,
  });

  /// Title.
  final String title;

  /// Meta line under the title (score, status, year).
  final String subtitle;

  /// Cover URL.
  final String coverUrl;

  /// Headers the cover CDN requires.
  final Map<String, String> coverHeaders;

  /// Opens the item.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: FilmCover(url: coverUrl, headers: coverHeaders),
            ),
          ),
          const SizedBox(height: 6),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (subtitle.isNotEmpty)
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Poster grid with an optional load-more footer, shared by the film
/// pages.
class FilmGrid extends StatelessWidget {
  /// Creates the grid.
  const new({required this.cards, this.hasMore = false, this.onMore, super.key});

  /// The cards.
  final List<Widget> cards;

  /// Whether another page exists.
  final bool hasMore;

  /// Loads the next page; null disables the footer button.
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              childAspectRatio: 0.56,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: cards.length,
            itemBuilder: (context, index) => cards[index],
          ),
        ),
        if (hasMore)
          SliverToBoxAdapter(
            child: TextButton(onPressed: onMore, child: Text(i18n('load_more'))),
          ),
      ],
    );
  }
}

/// Empty/error body with retry, shared by the film pages.
class FilmErrorView extends StatelessWidget {
  /// Creates the view.
  const new({required this.message, required this.onRetry, super.key});

  /// Message shown.
  final String message;

  /// Retry action.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: Text(i18n('retry'))),
        ],
      ),
    ),
  );
}

/// A horizontal chip row (channels, categories, filters).
class FilmChipRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.labels, required this.selected, required this.onSelected, super.key});

  /// Chip labels in order.
  final List<String> labels;

  /// Index of the selected chip.
  final int selected;

  /// Picks a chip by index.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(label: Text(labels[i]), selected: i == selected, onSelected: (_) => onSelected(i)),
            ),
        ],
      ),
    );
  }
}
