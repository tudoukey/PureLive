import 'dart:convert';

import 'package:vod_dongpian/src/crypto.dart';

/// Default API base.
const dongpianDefaultBaseUrl = 'https://www.dongpian.ai';

/// Session cookie name.
const dongpianSessionCookieName = 'ai_movie_session';

/// Browser user agent the web client sends.
const dongpianUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Bundled HMAC secret; rotated secrets extracted from the web bundle
/// replace it at runtime (see the client's self-healing refresh).
const dongpianDefaultHmacSecret = '8b9a908a05eac640e1ee06f52acaa741bfe4ba9e004eeffdbeb635e532e06666';

/// Site host header value.
const dongpianSiteHost = 'www.dongpian.ai';

/// Client name header value.
const dongpianClientName = 'movie-search-frontend';

/// Client version header value.
const dongpianClientVersion = '1.0.0';

/// Protocol version header value.
const dongpianProtocolVersion = '2026-07-05.library-v2.playback-v1';

/// Computes the `x-ai-movie-signature` header: HMAC-SHA256 hex over
/// `METHOD\n<path?query>\n<timestamp>\n<nonce>` keyed by [secret].
/// [pathAndQuery] must be the exact path+query sent in the URL.
String signDongpianRequest({
  required String secret,
  required String method,
  required String pathAndQuery,
  required String timestamp,
  required String nonce,
}) {
  final canonical = '${method.toUpperCase()}\n$pathAndQuery\n$timestamp\n$nonce';
  return HmacSha256.mac(
    utf8.encode(secret),
    utf8.encode(canonical),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Extracts a rotated HMAC secret from a web bundle: the 64-68 hex
/// string nearest the signature header name, else the first such
/// string that is not a repeated-digit placeholder.
String extractDongpianSecret(String bundleJs) {
  final index = bundleJs.indexOf('x-ai-movie-signature');
  if (index >= 0) {
    final start = index - 512 < 0 ? 0 : index - 512;
    final end = index + 1024 > bundleJs.length ? bundleJs.length : index + 1024;
    final near = RegExp('''["']([0-9a-f]{64,68})["']''').firstMatch(bundleJs.substring(start, end));
    if (near != null && !_isAllRepeatHex(near.group(1)!)) return near.group(1)!;
  }
  for (final match in RegExp('''["']([0-9a-f]{64,68})["']''').allMatches(bundleJs)) {
    if (!_isAllRepeatHex(match.group(1)!)) return match.group(1)!;
  }
  return '';
}

bool _isAllRepeatHex(String value) {
  if (value.isEmpty) return true;
  return value.split('').every((ch) => ch == value[0]);
}

const _ignoredCookieAttrs = {'path', 'domain', 'expires', 'max-age', 'samesite', 'httponly', 'secure', 'priority'};

/// Parses an imported cookie string (a bare token, `Cookie: ...`, or a
/// `name=value; ...` header) down to the session token. Throws
/// [FormatException] when no session cookie is present.
String parseDongpianSessionCookie(String raw) {
  var value = raw.trim();
  if (value.toLowerCase().startsWith('cookie:')) {
    value = value.substring('cookie:'.length).trim();
  }
  if (value.isEmpty || value.contains('\n') || value.contains('\r')) {
    throw const FormatException('invalid cookie value');
  }
  if (!value.contains('=')) {
    final token = value.replaceAll(RegExp(r'''^["'\s]+|["'\s]+$'''), '');
    if (token.isEmpty || token.contains(';')) {
      throw const FormatException('invalid session token');
    }
    return token;
  }
  for (final part in value.split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    if (eq < 0) continue;
    final name = trimmed.substring(0, eq).trim();
    final cookieValue = trimmed.substring(eq + 1).trim().replaceAll(RegExp(r'^"+|"+$'), '');
    if (_ignoredCookieAttrs.contains(name.toLowerCase())) continue;
    if (name == dongpianSessionCookieName && cookieValue.isNotEmpty) return cookieValue;
  }
  throw const FormatException('cookie missing $dongpianSessionCookieName');
}
