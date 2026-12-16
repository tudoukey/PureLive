import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/hongguo_gateway.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// The Hongguo account page: official QR sign-in and sign out. The
/// session itself lives in the bridge on this device; this page only
/// shows and drives it. Signing in adds favorites/cloud-history
/// weighting to the clip feed — upstream has no algorithmic feed
/// endpoint even for signed-in accounts.
///
/// Pops with `true` when the sign-in state changed, so the caller can
/// re-rank the clip feed.
class HongguoAccountPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<HongguoAccountPage> createState() => _HongguoAccountPageState();
}

class _HongguoAccountPageState extends ConsumerState<HongguoAccountPage> {
  bool _loading = true;
  bool _loggedIn = false;
  HgAccount _account = const HgAccount();
  String? _error;

  String _attemptId = '';
  String _qrImageBase64 = '';
  String _qrStatus = '';
  Timer? _pollTimer;
  bool _changed = false;

  HongguoGatewayClient get _client => ref.read(hongguoGatewayProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadStatus());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await _client.accountStatus();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loggedIn = status.loggedIn;
        _account = status.account;
        _error = null;
      });
      if (!_loggedIn) unawaited(_startQr());
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is HongguoGatewayException ? e.message : '$e';
      });
    }
  }

  Future<void> _startQr() async {
    _pollTimer?.cancel();
    setState(() {
      _qrImageBase64 = '';
      _qrStatus = '';
      _error = null;
    });
    try {
      final qr = await _client.accountQrStart();
      if (!mounted) return;
      setState(() {
        _attemptId = qr.attemptId;
        _qrImageBase64 = qr.imageBase64;
        _qrStatus = 'waiting';
      });
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_poll()));
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e is HongguoGatewayException ? e.message : '$e');
    }
  }

  Future<void> _poll() async {
    if (_attemptId.isEmpty) return;
    try {
      final result = await _client.accountQrPoll(_attemptId);
      if (!mounted) return;
      switch (result.status) {
        case 'confirmed':
          _pollTimer?.cancel();
          final account = await _client.accountQrComplete(_attemptId);
          if (!mounted) return;
          setState(() {
            _loggedIn = true;
            _account = account;
            _changed = true;
          });
        case 'refreshed':
          setState(() {
            _qrImageBase64 = result.imageBase64;
            _qrStatus = 'waiting';
          });
        case 'expired' || 'cancelled':
          _pollTimer?.cancel();
          setState(() => _qrStatus = result.status);
        default:
          setState(() => _qrStatus = result.status);
      }
    } on Object {
      // Transient poll failures keep polling; expiry surfaces as status.
    }
  }

  Future<void> _logout() async {
    try {
      await _client.accountLogout();
      if (!mounted) return;
      setState(() {
        _loggedIn = false;
        _account = const HgAccount();
        _changed = true;
      });
      unawaited(_startQr());
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e is HongguoGatewayException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(i18n('hongguo_account')),
          leading: IconButton(
            icon: const Icon(AppIcons.back),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loggedIn
            ? _accountView()
            : _loginView(),
      ),
    );
  }

  Widget _loginView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(i18n('hongguo_login'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(i18n('hongguo_login_hint'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (_error != null)
              Text(_error!, textAlign: TextAlign.center)
            else if (_qrImageBase64.isEmpty)
              const CircularProgressIndicator()
            else
              GestureDetector(
                onTap: _qrStatus == 'expired' || _qrStatus == 'cancelled'
                    ? () => unawaited(_startQr())
                    : null,
                child: Image.memory(base64Decode(_qrImageBase64), width: 220, height: 220),
              ),
            const SizedBox(height: 12),
            Text(switch (_qrStatus) {
              'scanned' => i18n('hongguo_login_scanned'),
              'expired' => i18n('hongguo_login_expired'),
              'cancelled' => i18n('hongguo_login_cancelled'),
              _ => i18n('hongguo_login_waiting'),
            }),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => unawaited(_startQr()),
              icon: const Icon(AppIcons.qrCode),
              label: Text(i18n('refresh')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountView() {
    return Column(
      children: [
        ListTile(
          leading: const CircleAvatar(radius: 24, child: Icon(AppIcons.account)),
          title: Text(_account.name.isEmpty ? i18n('hongguo_account') : _account.name),
          subtitle: Text(i18n('hongguo_login_done_hint')),
          trailing: TextButton.icon(
            onPressed: () => unawaited(_logout()),
            icon: const Icon(AppIcons.signOut),
            label: Text(i18n('hongguo_logout')),
          ),
        ),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
      ],
    );
  }
}
