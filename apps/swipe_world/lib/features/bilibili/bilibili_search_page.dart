import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/features/bilibili/bilibili_detail_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// Bilibili search: hot words first, then keyword results paged.
class BilibiliSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<BilibiliSearchPage> createState() => _BilibiliSearchPageState();
}

class _BilibiliSearchPageState extends ConsumerState<BilibiliSearchPage> {
  final TextEditingController _query = TextEditingController();
  List<BiliHotWord> _hot = const [];
  List<BiliVideo> _items = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  BilibiliGatewayClient get _client => ref.read(bilibiliGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadHot());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadHot() async {
    try {
      final hot = await _client.hot();
      if (mounted) setState(() => _hot = hot);
    } on Object {
      // Search still works without the hot list.
    }
  }

  Future<void> _search({bool reset = true}) async {
    final query = _query.text.trim();
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _searched = true;
      if (reset) {
        _items = const [];
        _page = 1;
        _error = null;
      }
    });
    try {
      final page = await _client.search(query, page: _page);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _hasMore = page.hasMore;
        _page++;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = biliErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: i18n('bilibili_vod_search_hint'), border: InputBorder.none),
          onSubmitted: (_) => unawaited(_search()),
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('bilibili_vod_search'),
            onPressed: () => unawaited(_search()),
          ),
        ],
      ),
      body: _searched ? _results() : _hotWords(),
    );
  }

  Widget _hotWords() {
    if (_hot.isEmpty) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(i18n('bilibili_vod_hot'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final word in _hot)
              ActionChip(
                label: Text(word.showName),
                onPressed: () {
                  _query.text = word.keyword;
                  unawaited(_search());
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _results() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return BilibiliErrorView(message: error, onRetry: () => unawaited(_search()));
    }
    if (_items.isEmpty) return Center(child: Text(i18n('bilibili_vod_empty')));
    return BilibiliVideoGrid(
      videos: _items,
      onTap: (video) => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BilibiliDetailPage(bvid: video.bvid, cid: video.cid),
        ),
      ),
      hasMore: _hasMore,
      onMore: _loading ? null : () => unawaited(_search(reset: false)),
    );
  }
}
