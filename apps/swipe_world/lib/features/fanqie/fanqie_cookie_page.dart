import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// Cookie import: paste an account Cookie header; it is sealed in the
/// secret store and applied to the client. Without one the client reads
/// as a guest. The current account (when the cookie works) is shown.
class FanqieCookiePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<FanqieCookiePage> createState() => _FanqieCookiePageState();
}

class _FanqieCookiePageState extends ConsumerState<FanqieCookiePage> {
  final TextEditingController _cookie = TextEditingController();
  FanqieUser? _user;
  bool _checked = false;
  bool _busy = false;
  String? _message;

  FanqieClient get _client => ref.read(fanqieClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_refreshUser());
  }

  @override
  void dispose() {
    _cookie.dispose();
    super.dispose();
  }

  Future<void> _refreshUser() async {
    if (!_client.hasSession) {
      if (mounted) {
        setState(() {
          _user = null;
          _checked = true;
        });
      }
      return;
    }
    try {
      final user = await _client.currentUser();
      if (mounted) {
        setState(() {
          _user = user;
          _checked = true;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _user = null;
          _checked = true;
        });
      }
    }
  }

  Future<void> _import() async {
    final raw = _cookie.text.trim();
    if (raw.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _client.importCookie(raw);
      // Persist what the client kept (it may normalize the header).
      await ref.read(storeProvider).secrets.write(FanqieSecrets.cookie, _client.cookie.isEmpty ? raw : _client.cookie);
      _cookie.clear();
      await _refreshUser();
      if (mounted) setState(() => _message = i18n('fanqie_cookie_saved'));
    } on FormatException {
      if (mounted) setState(() => _message = i18n('fanqie_cookie_invalid'));
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    _client.clearSession();
    await ref.read(storeProvider).secrets.write(FanqieSecrets.cookie, null);
    if (!mounted) return;
    setState(() {
      _user = null;
      _checked = true;
      _message = i18n('fanqie_cookie_cleared');
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final nickname = user == null ? '' : user.nickname.trim();
    return Scaffold(
      appBar: AppBar(title: Text(i18n('fanqie_cookie'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(AppIcons.account),
            title: Text(
              !_checked
                  ? i18n('fanqie_guest')
                  : user != null
                  ? i18n('film_logged_in_as', args: {'name': nickname.isEmpty ? user.id : nickname})
                  : _client.hasSession
                  ? i18n('fanqie_cookie_unverified')
                  : i18n('fanqie_guest'),
            ),
            subtitle: Text(i18n('fanqie_cookie_desc')),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cookie,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(hintText: i18n('fanqie_cookie_hint'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : () => unawaited(_import()), child: Text(i18n('fanqie_cookie'))),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _busy ? null : () => unawaited(_clear()), child: Text(i18n('fanqie_clear_cookie'))),
          if (_message case final message?) ...[const SizedBox(height: 16), Text(message, textAlign: TextAlign.center)],
        ],
      ),
    );
  }
}
