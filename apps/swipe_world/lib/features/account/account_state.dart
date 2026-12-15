import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/features/account/account_platforms.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// How a status reads: its colour and icon.
enum AccountTone {
  /// Nothing stored.
  idle,

  /// Signed in, or stored and usable.
  ok,

  /// A check is running.
  busy,

  /// Stored, but something is missing or could not be checked.
  warning,

  /// Stored, but it signs in nobody.
  error,
}

/// What the page says about one platform's login.
@immutable
final class AccountStatus {
  /// Creates the status.
  const new(this.text, {this.tone = AccountTone.idle, this.signedIn = false, this.hintWhenEmpty = true});

  /// The sentence shown.
  final String text;

  /// How it reads.
  final AccountTone tone;

  /// Whether the login counts as signed in (the sign-out button shows).
  final bool signedIn;

  /// Whether the platform's own page may replace this with its "not set,
  /// paste a cookie" hint when nothing is stored.
  final bool hintWhenEmpty;

  @override
  bool operator ==(Object other) =>
      other is AccountStatus &&
      other.text == text &&
      other.tone == tone &&
      other.signedIn == signedIn &&
      other.hintWhenEmpty == hintWhenEmpty;

  @override
  int get hashCode => Object.hash(text, tone, signedIn, hintWhenEmpty);

  @override
  String toString() => 'AccountStatus($text, $tone, signedIn: $signedIn)';
}

/// The result of asking a platform who a cookie signs in as.
sealed class AccountCheck {
  const new();
}

/// The question is out.
final class AccountChecking extends AccountCheck {
  /// Creates the state.
  const new();
}

/// The cookie signs in [name] ([uid] on Bilibili).
final class AccountVerified extends AccountCheck {
  /// Creates the result.
  const new(this.name, {this.uid});

  /// The account's name.
  final String name;

  /// The account id, when the platform gives one.
  final int? uid;
}

/// The platform said the cookie signs in nobody (`NeedsLogin`).
final class AccountRejected extends AccountCheck {
  /// Creates the result.
  const new();
}

/// The question failed (network, a changed answer); the cookie stays.
final class AccountCheckFailed extends AccountCheck {
  /// Creates the result.
  const new();
}

/// What a check that ended with [error] means.
AccountCheck accountCheckFailure(Object error) =>
    error is NeedsLogin ? const AccountRejected() : const AccountCheckFailed();

/// The stored values one platform's status depends on.
@immutable
final class AccountSnapshot {
  /// Creates the snapshot.
  const new({this.cookie = '', this.unreadable = false});

  /// The stored cookie ('' when none).
  final String cookie;

  /// The stored cookie could not be opened on this device.
  final bool unreadable;
}

/// The status of [platform] from what is stored and, for the platforms
/// checked online, the last [check] (3.x showed "logged in" for any
/// stored cookie).
AccountStatus accountStatus(
  AccountPlatform platform,
  AccountSnapshot stored, {
  required DateTime now,
  AccountCheck? check,
}) {
  final cookie = stored.cookie;
  if (cookie.isEmpty) {
    if (stored.unreadable) return AccountStatus(i18n('account_status_unreadable'), tone: AccountTone.error);
    // 3.x: "设置cookie", and "未登录" for Bilibili (docs/A-界面设计/A12-账号和数据界面/A12.1-账号总览 c5).
    return AccountStatus(i18n('account_status_none'));
  }
  switch (platform.check) {
    case AccountCheckKind.online:
      return switch (check) {
        null || AccountChecking() => AccountStatus(i18n('account_verifying'), tone: AccountTone.busy, signedIn: true),
        AccountVerified(:final name) => AccountStatus(
          i18n('account_status_signed_in', args: {'name': name}),
          tone: AccountTone.ok,
          signedIn: true,
        ),
        AccountRejected() => AccountStatus(i18n('account_status_rejected'), tone: AccountTone.error, signedIn: true),
        AccountCheckFailed() => AccountStatus(
          i18n('account_status_check_failed'),
          tone: AccountTone.warning,
          signedIn: true,
        ),
      };
    case AccountCheckKind.twitch:
      final chat = TwitchApi.chatLogin(cookie);
      return chat == null
          ? AccountStatus(i18n('account_status_twitch_no_chat'), tone: AccountTone.warning, signedIn: true)
          : AccountStatus(
              i18n('account_status_twitch_chat', args: {'login': chat.login}),
              tone: AccountTone.ok,
              signedIn: true,
            );
    case AccountCheckKind.none:
      return AccountStatus(i18n('account_status_saved'), tone: AccountTone.ok, signedIn: true);
  }
}

/// The status card of a platform's own page: the list's [status], but an
/// empty one says what to do ("未设置：粘贴登录后的 Cookie",
/// docs/A-界面设计/A12-账号和数据界面/A12.2-登录和Cookie).
AccountStatus accountPageStatus(AccountStatus status, AccountSnapshot stored) =>
    stored.cookie.isEmpty && !stored.unreadable && status.tone == AccountTone.idle && status.hintWhenEmpty
    ? AccountStatus(i18n('account_status_none_hint'))
    : status;

/// Whether anything of the login is stored on this device (the list shows
/// the sign-out button; an unreadable cookie can be removed too).
bool accountStored(AccountSnapshot stored) => stored.cookie.isNotEmpty || stored.unreadable;

/// [time] in local time as `yyyy-MM-dd HH:mm`.
String accountTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

final RegExp _cookieHeaderPrefix = RegExp(r'^\s*cookie\s*:\s*', caseSensitive: false);
final RegExp _cookiePair = RegExp(r'(?:^|;)\s*[^\s=;]+\s*=');

/// A pasted cookie as stored: control characters, outer blanks and a
/// copied `Cookie:` header name removed.
String cleanPastedCookie(String text) => normalizeCookie(normalizeCookie(text).replaceFirst(_cookieHeaderPrefix, ''));

/// Whether [cookie] has at least one `name=value` field.
bool looksLikeCookie(String cookie) => _cookiePair.hasMatch(cookie);

/// Field [name] of a pasted cookie, or null.
String? pastedCookieField(String text, String name) {
  for (final pair in cleanPastedCookie(text).split(';')) {
    final eq = pair.indexOf('=');
    if (eq > 0 && pair.substring(0, eq).trim() == name) return pair.substring(eq + 1).trim();
  }
  return null;
}
