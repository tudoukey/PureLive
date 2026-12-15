import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/features/bilibili/bilibili_detail_page.dart';
import 'package:swipe_world/features/bilibili/bilibili_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// The Bilibili account page: QR sign-in, account info, the default
/// favourites folder and watch later, sign out. The session itself lives
/// in the core; this page only shows and drives it.
class BilibiliMinePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<BilibiliMinePage> createState() => _BilibiliMinePageState();
}

enum _Tab { favorites, watchLater }

class _BilibiliMinePageState extends ConsumerState<BilibiliMinePage> {
  BiliAuthStatus? _auth;
  bool _loading = true;
  String? _error;

  BiliQrCode? _qr;
  String _qrStatus = '';
  Timer? _pollTimer;

  _Tab _tab = _Tab.favorites;
  List<BiliVideo> _items = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _listLoading = false;
  String? _listError;

  BilibiliGatewayClient get _client => ref.read(bilibiliGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadAuth());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAuth() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = await _client.authStatus();
      if (!mounted) return;
      setState(() {
        _auth = auth;
        _loading = false;
      });
      if (auth.loggedIn) {
        unawaited(_loadList(reset: true));
      } else {
        unawaited(_startQr());
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = biliErrorText(e);
      });
    }
  }

  Future<void> _startQr() async {
    _pollTimer?.cancel();
    try {
      final qr = await _client.qrGenerate();
      if (!mounted) return;
      setState(() {
        _qr = qr;
        _qrStatus = 'waiting';
      });
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_pollQr()));
    } on Object catch (e) {
      if (mounted) setState(() => _error = biliErrorText(e));
    }
  }

  Future<void> _pollQr() async {
    final qr = _qr;
    if (qr == null) return;
    try {
      final poll = await _client.qrPoll(qr.key);
      if (!mounted) return;
      setState(() => _qrStatus = poll.status);
      if (poll.status == 'success') {
        _pollTimer?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(i18n('bilibili_vod_login_success'))));
        unawaited(_loadAuth());
      } else if (poll.status == 'expired') {
        _pollTimer?.cancel();
      }
    } on Object {
      // Keep polling; a transient gateway error is not an expiry.
    }
  }

  Future<void> _logout() async {
    try {
      await _client.logout();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(biliErrorText(e))));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _items = const [];
      _qr = null;
    });
    unawaited(_loadAuth());
  }

  Future<void> _loadList({bool reset = false}) async {
    if (_listLoading) return;
    setState(() {
      _listLoading = true;
      if (reset) {
        _items = const [];
        _page = 1;
        _listError = null;
      }
    });
    try {
      final (items, hasMore) = switch (_tab) {
        _Tab.favorites => await _client.favorites(page: _page).then((p) => (p.items, p.hasMore)),
        _Tab.watchLater => (await _client.watchLater(), false),
      };
      if (!mounted) return;
      setState(() {
        _items = reset ? items : [..._items, ...items];
        _hasMore = hasMore;
        _page++;
        _listLoading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _listLoading = false;
        _listError = biliErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    return Scaffold(
      appBar: AppBar(title: Text(i18n('bilibili_vod_mine'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? BilibiliErrorView(message: _error!, onRetry: () => unawaited(_loadAuth()))
          : auth == null || !auth.loggedIn
          ? _loginView()
          : _accountView(auth.account),
    );
  }

  Widget _loginView() {
    final qr = _qr;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(i18n('bilibili_vod_login'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(i18n('bilibili_vod_login_hint')),
          const SizedBox(height: 16),
          if (qr == null)
            const CircularProgressIndicator()
          else
            GestureDetector(
              onTap: _qrStatus == 'expired' ? () => unawaited(_startQr()) : null,
              child: Image.memory(base64Decode(qr.qrPngBase64), width: 220, height: 220),
            ),
          const SizedBox(height: 12),
          Text(switch (_qrStatus) {
            'scanned' => i18n('bilibili_vod_login_scanned'),
            'expired' => i18n('bilibili_vod_login_expired'),
            _ => i18n('bilibili_vod_login_waiting'),
          }),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => unawaited(_startQr()),
            icon: const Icon(AppIcons.qrCode),
            label: Text(i18n('refresh')),
          ),
        ],
      ),
    );
  }

  Widget _accountView(BiliAccount account) {
    return Column(
      children: [
        ListTile(
          leading: CircleAvatar(
            radius: 24,
            child: ClipOval(child: BilibiliImage(url: account.avatar)),
          ),
          title: Text(account.name),
          subtitle: Text(
            [
              if (account.level > 0) i18n('bilibili_vod_level', args: {'level': '${account.level}'}),
              if (account.vipLabel.isNotEmpty) account.vipLabel,
              i18n('bilibili_vod_coins_balance', args: {'count': account.coins.toStringAsFixed(1)}),
            ].join(' · '),
          ),
          trailing: TextButton.icon(
            onPressed: () => unawaited(_logout()),
            icon: const Icon(AppIcons.signOut),
            label: Text(i18n('logout')),
          ),
        ),
        SegmentedButton<_Tab>(
          segments: [
            ButtonSegment(value: _Tab.favorites, label: Text(i18n('bilibili_vod_favorites'))),
            ButtonSegment(value: _Tab.watchLater, label: Text(i18n('bilibili_vod_watch_later'))),
          ],
          selected: {_tab},
          onSelectionChanged: (selection) {
            setState(() => _tab = selection.single);
            unawaited(_loadList(reset: true));
          },
        ),
        Expanded(child: _listBody()),
      ],
    );
  }

  Widget _listBody() {
    if (_listLoading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_listError case final error?) {
      return BilibiliErrorView(message: error, onRetry: () => unawaited(_loadList(reset: true)));
    }
    if (_items.isEmpty) {
      return Center(
        child: Text(i18n(_tab == _Tab.favorites ? 'bilibili_vod_favorites_empty' : 'bilibili_vod_watch_later_empty')),
      );
    }
    return BilibiliVideoGrid(
      videos: _items,
      onTap: (video) => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BilibiliDetailPage(bvid: video.bvid, cid: video.cid),
        ),
      ),
      hasMore: _hasMore,
      onMore: _listLoading ? null : () => unawaited(_loadList()),
    );
  }
}
