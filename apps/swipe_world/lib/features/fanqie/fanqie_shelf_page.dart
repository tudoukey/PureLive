import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/features/fanqie/fanqie_detail_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_shelf_store.dart';
import 'package:swipe_world/features/fanqie/fanqie_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// The on-device bookshelf: shelved books with their reading progress,
/// most recently read first. Removing a book keeps its progress.
class FanqieShelfPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<FanqieShelfPage> createState() => _FanqieShelfPageState();
}

class _FanqieShelfPageState extends ConsumerState<FanqieShelfPage> {
  List<FanqieShelfEntry>? _entries;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final entries = await FanqieShelf.list(ref);
    if (mounted) setState(() => _entries = entries);
  }

  void _open(FanqieShelfEntry entry) {
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => FanqieDetailPage(bookId: entry.bookId)))
          .then((_) => unawaited(_load())),
    );
  }

  Future<void> _remove(FanqieShelfEntry entry) async {
    await FanqieShelf.remove(ref, entry.bookId);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      appBar: AppBar(title: Text(i18n('fanqie_shelf'))),
      body: switch (entries) {
        null => const Center(child: CircularProgressIndicator()),
        [] => Center(child: Text(i18n('fanqie_shelf_empty'))),
        final List<FanqieShelfEntry> entries => ListView.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            final meta = [
              entry.author,
              if (entry.hasProgress)
                i18n('fanqie_shelf_progress', args: {'chapter': entry.chapterTitle})
              else
                i18n('fanqie_not_started'),
            ].where((part) => part.isNotEmpty).join(' · ');
            return ListTile(
              leading: SizedBox(
                width: 44,
                height: 60,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: FanqieCover(url: entry.coverUrl),
                ),
              ),
              title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(AppIcons.delete),
                tooltip: i18n('fanqie_remove_shelf'),
                onPressed: () => unawaited(_remove(entry)),
              ),
              onTap: () => _open(entry),
            );
          },
        ),
      },
    );
  }
}
