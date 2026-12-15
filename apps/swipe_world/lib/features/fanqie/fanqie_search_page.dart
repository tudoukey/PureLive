import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/features/fanqie/fanqie_detail_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// Fanqie keyword search with paging.
class FanqieSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<FanqieSearchPage> createState() => _FanqieSearchPageState();
}

class _FanqieSearchPageState extends ConsumerState<FanqieSearchPage> {
  static const int _pageSize = 20;

  final TextEditingController _query = TextEditingController();
  List<FanqieBook> _items = const [];
  String _keyword = '';
  int _page = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search({bool reset = true}) async {
    final keyword = reset ? _query.text.trim() : _keyword;
    if (keyword.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _keyword = keyword;
        _items = const [];
        _page = 0;
        _searched = true;
      }
    });
    try {
      final books = await ref.read(fanqieClientProvider).search(keyword, page: _page);
      unawaited(persistFanqieDevice(ref));
      if (!mounted) return;
      setState(() {
        _page++;
        _items = reset ? books : [..._items, ...books];
        _hasMore = books.length >= _pageSize;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  void _openBook(FanqieBook book) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FanqieDetailPage(bookId: fanqieText(book.id), initialBook: book),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(i18n('fanqie_search_title'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: i18n('fanqie_search_hint'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(AppIcons.search),
                  tooltip: i18n('film_search'),
                  onPressed: _loading ? null : () => unawaited(_search()),
                ),
              ),
              onSubmitted: (_) => unawaited(_search()),
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error? when _items.isEmpty) {
      return FanqieErrorView(message: error, onRetry: () => unawaited(_search()));
    }
    if (!_searched) return Center(child: Text(i18n('fanqie_search_hint')));
    if (_items.isEmpty) return Center(child: Text(i18n('film_empty')));
    return ListView.builder(
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          return TextButton(
            onPressed: _loading ? null : () => unawaited(_search(reset: false)),
            child: Text(i18n('load_more')),
          );
        }
        final book = _items[index];
        return FanqieBookTile(book: book, onTap: () => _openBook(book));
      },
    );
  }
}
