import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/features/fanqie/fanqie_reader_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_shelf_store.dart';
import 'package:swipe_world/features/fanqie/fanqie_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';

/// Book detail: cover and meta, intro, shelf toggle, start/resume
/// reading, and the full chapter directory (volume headers, VIP marks,
/// the chapter last read highlighted).
class FanqieDetailPage extends ConsumerStatefulWidget {
  /// Creates the page for [bookId]; [initialBook] renders at once while
  /// the full detail loads. [autoResume] opens the reader at the last
  /// chapter once the directory loads (unified history).
  const new({required this.bookId, this.initialBook, this.autoResume = false, super.key});

  /// Book id.
  final String bookId;

  /// Whether to open the reader at the resume chapter once loaded.
  final bool autoResume;

  /// The book as listed where the reader tapped, when known.
  final FanqieBook? initialBook;

  @override
  ConsumerState<FanqieDetailPage> createState() => _FanqieDetailPageState();
}

class _FanqieDetailPageState extends ConsumerState<FanqieDetailPage> {
  FanqieBook? _book;
  List<FanqieChapter> _chapters = const [];
  FanqieShelfEntry? _entry;
  bool _directoryLoading = true;
  bool _autoResumed = false;
  String? _error;
  String? _directoryError;

  FanqieClient get _client => ref.read(fanqieClientProvider);

  @override
  void initState() {
    super.initState();
    _book = widget.initialBook;
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _directoryError = null;
      _directoryLoading = true;
    });
    try {
      final detail = await _client.bookDetail(widget.bookId);
      if (mounted) setState(() => _book = detail);
    } on Object catch (e) {
      // A listed book still opens; only a bare id needs the detail.
      if (_book == null && mounted) setState(() => _error = '$e');
    }
    try {
      final chapters = await _client.directory(widget.bookId);
      unawaited(persistFanqieDevice(ref));
      final entry = await FanqieShelf.get(ref, widget.bookId);
      if (!mounted) return;
      setState(() {
        _chapters = chapters;
        _entry = entry;
        _directoryLoading = false;
      });
      if (widget.autoResume && !_autoResumed && (entry?.hasProgress ?? false)) {
        _autoResumed = true;
        _read(entry!.chapterIndex, offset: entry.scrollOffset);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _directoryLoading = false;
        _directoryError = '$e';
      });
    }
  }

  Future<void> _toggleShelf() async {
    final book = _book;
    if (book == null) return;
    if (_entry?.onShelf ?? false) {
      await FanqieShelf.remove(ref, widget.bookId);
    } else {
      await FanqieShelf.add(ref, widget.bookId, fanqieBookPayload(book));
    }
    final entry = await FanqieShelf.get(ref, widget.bookId);
    if (mounted) setState(() => _entry = entry);
  }

  void _read(int index, {double offset = 0}) {
    final book = _book;
    if (book == null || _chapters.isEmpty) return;
    final start = index.clamp(0, _chapters.length - 1);
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => FanqieReaderPage(
                bookId: widget.bookId,
                bookTitle: fanqieText(book.title),
                payload: fanqieBookPayload(book),
                chapters: _chapters,
                startIndex: start,
                startOffset: offset,
              ),
            ),
          )
          .then((_) => unawaited(_refreshEntry())),
    );
  }

  Future<void> _refreshEntry() async {
    final entry = await FanqieShelf.get(ref, widget.bookId);
    if (mounted) setState(() => _entry = entry);
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final glass = vodGlassTopBarEnabled(ref);
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        leading: adaptiveDetailLeading(context),
        title: Text(book == null ? i18n('fanqie_title') : fanqieText(book.title)),
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: switch ((book, _error)) {
          (null, final String error) => FanqieErrorView(message: error, onRetry: () => unawaited(_load())),
          (null, null) => const Center(child: CircularProgressIndicator()),
          (final FanqieBook book, _) => _content(book),
        },
      ),
    );
  }

  Widget _content(FanqieBook book) {
    final theme = Theme.of(context);
    final entry = _entry;
    final resume = (entry?.hasProgress ?? false) && _chapters.isNotEmpty;
    final intro = fanqieText(book.intro);
    final updated = fanqieText(book.updatedAt);
    final meta = [
      fanqieText(book.category),
      fanqieText(book.status),
      fanqieWordCount(book.wordCount),
      if (book.chapterCount > 0) i18n('fanqie_chapter_count', args: {'count': '${book.chapterCount}'}),
      if (book.score > 0) i18n('fanqie_score', args: {'score': book.score.toStringAsFixed(1)}),
      if (updated.isNotEmpty) i18n('fanqie_updated', args: {'time': updated}),
    ].where((part) => part.isNotEmpty).join(' · ');
    // Slivers so a thousand-chapter directory builds lazily.
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 104,
                      height: 140,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: FanqieCover(url: fanqieText(book.coverUrl)),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fanqieText(book.title), style: theme.textTheme.titleLarge),
                          const SizedBox(height: 6),
                          Text(fanqieText(book.author), style: theme.textTheme.bodyMedium),
                          const SizedBox(height: 6),
                          Text(meta, style: theme.textTheme.bodySmall),
                          if (book.tags.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final tag in book.tags)
                                  Chip(
                                    label: Text(fanqieText(tag)),
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(AppIcons.play),
                        label: Text(
                          resume
                              ? i18n('fanqie_resume', args: {'chapter': entry!.chapterTitle})
                              : i18n('fanqie_start_reading'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: _chapters.isEmpty
                            ? null
                            : () => _read(resume ? entry!.chapterIndex : 0, offset: resume ? entry!.scrollOffset : 0),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon((entry?.onShelf ?? false) ? AppIcons.followed : AppIcons.follow),
                        label: Text(i18n((entry?.onShelf ?? false) ? 'fanqie_on_shelf' : 'fanqie_add_shelf')),
                        onPressed: () => unawaited(_toggleShelf()),
                      ),
                    ),
                  ],
                ),
                if (intro.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(i18n('film_intro'), style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(intro, style: theme.textTheme.bodyMedium?.copyWith(height: 1.6)),
                ],
                const SizedBox(height: 20),
                Text(
                  i18n('fanqie_directory', args: {'count': '${_chapters.length}'}),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_directoryLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_directoryError case final error?)
                  FanqieErrorView(message: error, onRetry: () => unawaited(_load()))
                else if (_chapters.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text(i18n('film_empty'))),
                  ),
              ],
            ),
          ),
        ),
        if (!_directoryLoading && _directoryError == null && _chapters.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            sliver: SliverList.builder(
              itemCount: _chapters.length,
              itemBuilder: (context, i) {
                final chapter = _chapters[i];
                final volume = fanqieText(chapter.volumeTitle);
                final showVolume = volume.isNotEmpty && (i == 0 || volume != fanqieText(_chapters[i - 1].volumeTitle));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showVolume)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                        child: Text(volume, style: theme.textTheme.titleSmall),
                      ),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        fanqieText(chapter.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (entry?.hasProgress ?? false) && entry!.chapterIndex == i
                            ? TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)
                            : null,
                      ),
                      trailing: chapter.isVip
                          ? Chip(
                              label: Text(i18n('film_vip')),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            )
                          : null,
                      onTap: () => _read(i),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}
