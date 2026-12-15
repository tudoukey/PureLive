import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/features/bilibili/bilibili_detail_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// One UP's uploads, newest first, paged.
class BilibiliUpPage extends ConsumerStatefulWidget {
  /// Creates the page for UP [mid].
  const new({required this.mid, this.name = '', this.avatar = '', super.key});

  /// UP mid.
  final int mid;

  /// UP name, when the caller knows it.
  final String name;

  /// UP avatar URL, when the caller knows it.
  final String avatar;

  @override
  ConsumerState<BilibiliUpPage> createState() => _BilibiliUpPageState();
}

class _BilibiliUpPageState extends ConsumerState<BilibiliUpPage> {
  List<BiliVideo> _items = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  BilibiliGatewayClient get _client => ref.read(bilibiliGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items = const [];
        _page = 1;
        _error = null;
      }
    });
    try {
      final page = await _client.upVideos(widget.mid, page: _page);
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
    final name = widget.name.isNotEmpty ? widget.name : _items.firstOrNull?.author ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(name.isEmpty ? i18n('bilibili_vod_up_videos') : name)),
      body: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              radius: 24,
              child: ClipOval(child: BilibiliImage(url: widget.avatar)),
            ),
            title: Text(name),
            subtitle: Text(i18n('bilibili_vod_up_videos')),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return BilibiliErrorView(message: error, onRetry: () => unawaited(_load(reset: true)));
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
      onMore: _loading ? null : () => unawaited(_load()),
    );
  }
}
