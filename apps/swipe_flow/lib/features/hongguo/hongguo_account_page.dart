import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/app/hongguo_gateway.dart';
import 'package:swipe_flow/features/hongguo/hongguo_cover.dart';
import 'package:swipe_flow/features/hongguo/hongguo_series_page.dart';
import 'package:swipe_flow/i18n/i18n.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// The Hongguo account page: official QR sign-in and sign out, plus
/// the signed-in account's synced favorites, cloud watch history and
/// reservations （追剧） as tappable lists. The session itself lives in
/// the bridge on this device; this page only shows and drives it.
/// Signing in also adds favorites/history/reservation weighting to
/// the clip feed — upstream has no algorithmic feed endpoint even for
/// signed-in accounts.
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

  bool _syncing = false;
  List<HgSeries> _favorites = const [];
  List<HgSeries> _history = const [];
  List<HgSeries> _reservations = const [];
  String? _favoritesError;
  String? _historyError;
  String? _reservationsError;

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
      if (_loggedIn) {
        unawaited(_loadSignals());
      } else {
        unawaited(_startQr());
      }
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
          unawaited(_loadSignals());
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
        _favorites = const [];
        _history = const [];
        _reservations = const [];
        _favoritesError = null;
        _historyError = null;
        _reservationsError = null;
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

  /// Pulls favorites/history/reservations from the account. A failed
  /// section shows its Chinese reason with a retry, never a silent
  /// empty list.
  Future<void> _loadSignals() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final signals = await _client.accountSignals();
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _favorites = signals.favorites;
        _history = signals.history;
        _reservations = signals.reservations;
        _favoritesError = signals.favoritesError;
        _historyError = signals.historyError;
        _reservationsError = signals.reservationsError;
      });
    } on Object catch (e) {
      if (!mounted) return;
      final message = e is HongguoGatewayException ? e.message : '$e';
      setState(() {
        _syncing = false;
        _favoritesError = message;
        _historyError = message;
        _reservationsError = message;
      });
    }
  }

  Widget _accountView() {
    return RefreshIndicator(
      onRefresh: _loadSignals,
      child: ListView(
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
          if (_syncing)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Text(i18n('hongguo_account_syncing')),
                ],
              ),
            ),
          _section(
            title: i18n('hongguo_account_favorites'),
            items: _favorites,
            error: _favoritesError,
            emptyText: i18n('hongguo_account_favorites_empty'),
          ),
          _section(
            title: i18n('hongguo_account_history'),
            items: _history,
            error: _historyError,
            emptyText: i18n('hongguo_account_history_empty'),
          ),
          _section(
            title: i18n('hongguo_account_reservations'),
            items: _reservations,
            error: _reservationsError,
            emptyText: i18n('hongguo_account_reservations_empty'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required List<HgSeries> items,
    required String? error,
    required String emptyText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            items.isEmpty ? title : '$title（${items.length}）',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: Text(i18n('hongguo_account_sync_failed', args: {'error': error}))),
                TextButton.icon(
                  onPressed: () => unawaited(_loadSignals()),
                  icon: const Icon(AppIcons.refresh),
                  label: Text(i18n('refresh')),
                ),
              ],
            ),
          )
        else if (items.isEmpty && !_syncing)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(emptyText))
        else
          for (final series in items) _seriesTile(series),
      ],
    );
  }

  Widget _seriesTile(HgSeries series) {
    // Upcoming reservations without a series id carry a
    // "reservation:<id>" placeholder and cannot open a series page.
    final playable = RegExp(r'^[0-9]+$').hasMatch(series.id);
    final subtitle = [
      if (series.displayStatus.isNotEmpty) series.displayStatus,
      if (series.category.isNotEmpty) series.category,
      if (series.score.isNotEmpty) series.score,
    ].join(' · ');
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(width: 42, height: 56, child: HongguoCover(url: series.coverUrl)),
      ),
      title: Text(series.title.isEmpty ? series.id : series.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: playable ? const Icon(AppIcons.openDetails) : null,
      onTap: playable
          ? () => unawaited(
              Navigator.of(
                context,
              ).push<void>(MaterialPageRoute(builder: (_) => HongguoSeriesPage(seriesId: series.id))),
            )
          : null,
    );
  }
}
