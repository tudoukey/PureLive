import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/features/fanqie/fanqie_cookie_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_reader_settings.dart';
import 'package:swipe_world/features/fanqie/fanqie_shelf_store.dart';
import 'package:swipe_world/features/fanqie/fanqie_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/downloads/offline_downloads.dart';

/// The chapter reader: justified paragraphs on a paper theme, tap to
/// show/hide the chrome, a directory drawer, prev/next chapter, live
/// typography settings, and progress (chapter + scroll offset) saved to
/// the shelf table and restored on reopen.
class FanqieReaderPage extends ConsumerStatefulWidget {
  /// Creates the reader at chapter [startIndex] of [chapters], scrolled
  /// to [startOffset] inside it.
  const new({
    required this.bookId,
    required this.bookTitle,
    required this.payload,
    required this.chapters,
    required this.startIndex,
    this.startOffset = 0,
    super.key,
  });

  /// Book id.
  final String bookId;

  /// Book title for the app bar.
  final String bookTitle;

  /// Shelf payload of the book (display metadata).
  final Map<String, Object?> payload;

  /// The book's directory, in reading order.
  final List<FanqieChapter> chapters;

  /// Chapter to open first.
  final int startIndex;

  /// Scroll offset to restore inside the first chapter.
  final double startOffset;

  @override
  ConsumerState<FanqieReaderPage> createState() => _FanqieReaderPageState();
}

class _FanqieReaderPageState extends ConsumerState<FanqieReaderPage> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey<ScaffoldState>();
  late FanqieReaderSettings _settings;
  late int _index;
  FanqieChapterContent? _content;
  bool _loading = true;
  bool _chrome = false;
  String? _error;
  Timer? _saveTimer;
  double _pendingOffset = 0;
  bool _restorePending = false;

  FanqieChapter get _chapter => widget.chapters[_index];

  @override
  void initState() {
    super.initState();
    _settings = loadFanqieReaderSettings(ref);
    _index = widget.startIndex.clamp(0, widget.chapters.length - 1);
    _pendingOffset = widget.startOffset;
    _restorePending = widget.startOffset > 0;
    _scroll.addListener(_onScroll);
    unawaited(_load(_index, offset: widget.startOffset));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    unawaited(_saveProgress(_scroll.hasClients ? _scroll.offset : _pendingOffset));
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _pendingOffset = _scroll.offset;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), () => unawaited(_saveProgress(_pendingOffset)));
  }

  Future<void> _saveProgress(double offset) {
    if (_content == null) return Future.value();
    return FanqieShelf.saveProgress(
      ref,
      bookId: widget.bookId,
      payload: widget.payload,
      chapterId: fanqieText(_chapter.id),
      chapterIndex: _index,
      chapterTitle: fanqieText(_chapter.title),
      scrollOffset: offset < 0 ? 0 : offset,
    );
  }

  Future<void> _load(int index, {double offset = 0}) async {
    setState(() {
      _index = index;
      _loading = true;
      _error = null;
      _content = null;
      _pendingOffset = offset;
      _restorePending = offset > 0;
    });
    try {
      final content = await ref
          .read(fanqieClientProvider)
          .chapterContent(widget.bookId, fanqieText(widget.chapters[index].id));
      unawaited(persistFanqieDevice(ref));
      if (!mounted || _index != index) return;
      setState(() {
        _content = content;
        _loading = false;
      });
      unawaited(_saveProgress(offset));
      if (_restorePending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          final max = _scroll.position.maxScrollExtent;
          _scroll.jumpTo(offset.clamp(0, max));
          _restorePending = false;
        });
      }
    } on Object catch (e) {
      if (!mounted || _index != index) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  void _goTo(int index) {
    if (index < 0 || index >= widget.chapters.length || _loading) return;
    unawaited(_saveProgress(_pendingOffset));
    unawaited(_load(index));
  }

  /// Prev/next by directory order; the content's own neighbour ids win
  /// when the directory index disagrees with them.
  int? get _prevIndex {
    final prevId = fanqieText(_content?.previousChapterId);
    if (prevId.isNotEmpty) {
      final found = widget.chapters.indexWhere((chapter) => fanqieText(chapter.id) == prevId);
      if (found >= 0) return found;
    }
    return _index > 0 ? _index - 1 : null;
  }

  int? get _nextIndex {
    final nextId = fanqieText(_content?.nextChapterId);
    if (nextId.isNotEmpty) {
      final found = widget.chapters.indexWhere((chapter) => fanqieText(chapter.id) == nextId);
      if (found >= 0) return found;
    }
    return _index < widget.chapters.length - 1 ? _index + 1 : null;
  }

  void _applySettings(FanqieReaderSettings settings) {
    setState(() => _settings = settings);
    unawaited(saveFanqieReaderSettings(ref, settings));
  }

  Future<void> _showSettings() async {
    var current = _settings;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(FanqieReaderSettings next) {
            current = next;
            setSheetState(() {});
            _applySettings(next);
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(i18n('fanqie_font_size')),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(AppIcons.decrease),
                        tooltip: i18n('fanqie_font_smaller'),
                        onPressed: current.fontSize <= FanqieReaderSettings.minFontSize
                            ? null
                            : () => update(current.copyWith(fontSize: current.fontSize - 1)),
                      ),
                      Text('${current.fontSize.round()}'),
                      IconButton(
                        icon: const Icon(AppIcons.increase),
                        tooltip: i18n('fanqie_font_larger'),
                        onPressed: current.fontSize >= FanqieReaderSettings.maxFontSize
                            ? null
                            : () => update(current.copyWith(fontSize: current.fontSize + 1)),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Text(i18n('fanqie_line_height')),
                      Expanded(
                        child: Slider(
                          value: current.lineHeight,
                          min: FanqieReaderSettings.minLineHeight,
                          max: FanqieReaderSettings.maxLineHeight,
                          divisions: 9,
                          label: current.lineHeight.toStringAsFixed(1),
                          onChanged: (value) => update(current.copyWith(lineHeight: value)),
                        ),
                      ),
                      Text(current.lineHeight.toStringAsFixed(1)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(i18n('fanqie_paper')),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final paper in FanqiePaper.values)
                        ChoiceChip(
                          label: Text(
                            i18n(paper == FanqiePaper.eyeCare ? 'fanqie_paper_eye_care' : 'fanqie_paper_${paper.name}'),
                          ),
                          selected: current.paper == paper,
                          onSelected: (_) => update(current.copyWith(paper: paper)),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(i18n('fanqie_indent')),
                    value: current.indent,
                    onChanged: (value) => update(current.copyWith(indent: value)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paper = _settings.paper;
    final background = paper.background(context);
    final foreground = paper.foreground(context);
    return Scaffold(
      key: _scaffold,
      backgroundColor: background,
      appBar: _chrome
          ? AppBar(
              backgroundColor: background,
              foregroundColor: foreground,
              elevation: 0,
              title: Text(widget.bookTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (offlineDownloadsSupported)
                  IconButton(
                    icon: const Icon(AppIcons.download),
                    tooltip: i18n('downloads_download_chapter'),
                    onPressed: _content == null
                        ? null
                        : () => unawaited(
                            enqueueOfflineText(
                              ref,
                              source: 'fanqie',
                              itemKey: '${widget.bookId}|${fanqieText(_chapter.id)}',
                              title: '${widget.bookTitle} · ${fanqieText(_chapter.title)}',
                              text: [fanqieText(_chapter.title), '', ..._content!.paragraphs].join('\n\n'),
                            ),
                          ),
                  ),
                IconButton(
                  icon: const Icon(AppIcons.playlist),
                  tooltip: i18n('fanqie_directory_title'),
                  onPressed: () => _scaffold.currentState?.openEndDrawer(),
                ),
                IconButton(
                  icon: const Icon(AppIcons.textSize),
                  tooltip: i18n('fanqie_reader_settings'),
                  onPressed: () => unawaited(_showSettings()),
                ),
              ],
            )
          : null,
      endDrawer: _directoryDrawer(background, foreground),
      bottomNavigationBar: _chrome ? _bottomBar(background, foreground) : null,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _chrome = !_chrome),
          child: _body(foreground),
        ),
      ),
    );
  }

  Widget _bottomBar(Color background, Color foreground) {
    final prev = _prevIndex;
    final next = _nextIndex;
    return Material(
      color: background,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextButton.icon(
                icon: const Icon(AppIcons.previousPage),
                label: Text(i18n('fanqie_prev_chapter')),
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: prev == null ? null : () => _goTo(prev),
              ),
            ),
            Text(
              i18n('fanqie_chapter_position', args: {'index': '${_index + 1}', 'count': '${widget.chapters.length}'}),
              style: TextStyle(color: foreground.withValues(alpha: 0.7)),
            ),
            Expanded(
              child: TextButton.icon(
                icon: const Icon(AppIcons.nextPage),
                label: Text(i18n('fanqie_next_chapter')),
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: next == null ? null : () => _goTo(next),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _directoryDrawer(Color background, Color foreground) {
    return Drawer(
      backgroundColor: background,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                i18n('fanqie_directory', args: {'count': '${widget.chapters.length}'}),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: widget.chapters.length,
                itemBuilder: (context, index) {
                  final chapter = widget.chapters[index];
                  final volume = fanqieText(chapter.volumeTitle);
                  final showVolume =
                      volume.isNotEmpty && (index == 0 || volume != fanqieText(widget.chapters[index - 1].volumeTitle));
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showVolume)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Text(
                            volume,
                            style: TextStyle(color: foreground.withValues(alpha: 0.65), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ListTile(
                        dense: true,
                        selected: index == _index,
                        title: Text(
                          fanqieText(chapter.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: index == _index ? Theme.of(context).colorScheme.primary : foreground,
                            fontWeight: index == _index ? FontWeight.w600 : FontWeight.normal,
                          ),
                        ),
                        trailing: chapter.isVip
                            ? Chip(
                                label: Text(i18n('film_vip')),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              )
                            : null,
                        onTap: () {
                          Navigator.of(context).pop();
                          _goTo(index);
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(Color foreground) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(color: foreground),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => unawaited(_load(_index)), child: Text(i18n('retry'))),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push<void>(MaterialPageRoute(builder: (_) => const FanqieCookiePage()))
                        .then((_) => unawaited(_load(_index))),
                child: Text(i18n('fanqie_cookie')),
              ),
            ],
          ),
        ),
      );
    }
    final content = _content;
    if (content == null) return const SizedBox.shrink();
    final settings = _settings;
    final title = fanqieText(content.title).isEmpty ? fanqieText(_chapter.title) : fanqieText(content.title);
    final bodyStyle = TextStyle(
      color: foreground,
      fontSize: settings.fontSize,
      height: settings.lineHeight,
      letterSpacing: 0.2,
    );
    final prev = _prevIndex;
    final next = _nextIndex;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 40),
      children: [
        Text(
          title,
          style: TextStyle(
            color: foreground,
            fontSize: settings.fontSize + 5,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: settings.fontSize * 1.1),
        for (final paragraph in content.paragraphs)
          if (paragraph.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: settings.fontSize * 0.62),
              child: Text(
                settings.indent ? '　　${paragraph.trim()}' : paragraph.trim(),
                textAlign: TextAlign.justify,
                style: bodyStyle,
              ),
            ),
        SizedBox(height: settings.fontSize * 1.2),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: prev == null ? null : () => _goTo(prev),
                child: Text(i18n('fanqie_prev_chapter')),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: next == null ? null : () => _goTo(next),
                child: Text(i18n(next == null ? 'fanqie_last_chapter' : 'fanqie_next_chapter')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
