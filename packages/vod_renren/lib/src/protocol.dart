import 'dart:convert';

import 'package:vod_renren/src/crypto.dart';

/// Default API base.
const renrenDefaultApiBase = 'https://api.yichengwlkj.com';

/// Fallback API base, used when the default fails at transport/5xx level.
const renrenFallbackApiBase = 'https://api.rrmj.plus';

/// Web origin the API expects.
const renrenWebOrigin = 'https://mh.yichengwlkj.com';

/// Web referer the API and media CDN expect.
const renrenWebReferer = 'https://mh.yichengwlkj.com/';

/// Browser user agent the web_pc client sends.
const renrenUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const _signSecret = 'ES513W0B1CsdUrR13Qk5EgDAKPeeKZY';
const _responseAesKey = '3b744389882a4067';
const _playUrlIv = 'b1da7878016e4e2b';
const _clientType = 'web_pc';
const _clientVersion = '1.0.0';
const _imgResizeQuery = 'imageMogr2/thumbnail/400x/strip/quality/70/format/webp';

/// Computes the `x-ca-sign` header for one API request. [sortedQuery] must
/// be the exact encoded query string sent in the URL (see
/// [encodeRenrenQuery]).
String signRenrenRequest({
  required String method,
  required String aliId,
  required String timestamp,
  required String path,
  required String sortedQuery,
}) {
  final signPath = sortedQuery.isEmpty ? path : '$path?$sortedQuery';
  final message = '${method.toUpperCase()}\naliId:$aliId\nct:$_clientType\ncv:$_clientVersion\nt:$timestamp\n$signPath';
  return base64Encode(HmacSha256.mac(utf8.encode(_signSecret), utf8.encode(message)));
}

/// Encodes query values with keys sorted lexicographically, matching the
/// reference client's form encoding so signing and transport agree byte
/// for byte (space becomes `+`, everything outside `[A-Za-z0-9-_.~]` is
/// percent-escaped).
String encodeRenrenQuery(Map<String, String> query) {
  if (query.isEmpty) return '';
  final keys = query.keys.toList()..sort();
  return [for (final key in keys) '${_queryEscape(key)}=${_queryEscape(query[key]!)}'].join('&');
}

String _queryEscape(String value) {
  final buffer = StringBuffer();
  for (final byte in utf8.encode(value)) {
    final unreserved =
        (byte >= 0x41 && byte <= 0x5a) || // A-Z
        (byte >= 0x61 && byte <= 0x7a) || // a-z
        (byte >= 0x30 && byte <= 0x39) || // 0-9
        byte == 0x2d || // -
        byte == 0x5f || // _
        byte == 0x2e || // .
        byte == 0x7e; // ~
    if (unreserved) {
      buffer.writeCharCode(byte);
    } else if (byte == 0x20) {
      buffer.write('+');
    } else {
      buffer.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return buffer.toString();
}

/// Returns the JSON payload of an API body: plain JSON passes through,
/// anything else is Base64 AES-128-ECB with PKCS7 padding.
String decryptRenrenResponse(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) return trimmed;
  final cleaned = trimmed.replaceAll(RegExp(r'^"+|"+$'), '').replaceAll(RegExp(r'[\r\n \t]'), '');
  final cipher = _decodeBase64Loose(cleaned);
  return utf8.decode(Aes128.decryptEcb(utf8.encode(_responseAesKey), cipher));
}

/// Decrypts an encrypted media URL (m3u8 url, five-minute preview, trailer)
/// with AES-128-CBC keyed by `newSign[4:20]`. Plain http(s) URLs pass
/// through unchanged.
String decryptRenrenPlayUrl(String raw, String newSign) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
  if (newSign.length < 20) {
    throw const FormatException('invalid newSign length for play url decryption');
  }
  final cleaned = trimmed.replaceAll(RegExp(r'[\r\n \t]'), '');
  final cipher = _decodeBase64Loose(cleaned);
  final plain = Aes128.decryptCbc(utf8.encode(newSign.substring(4, 20)), utf8.encode(_playUrlIv), cipher);
  return utf8.decode(plain).trim();
}

List<int> _decodeBase64Loose(String value) {
  try {
    return base64Decode(value);
  } on FormatException {
    final padded = value.padRight((value.length + 3) ~/ 4 * 4, '=');
    return base64Decode(padded);
  }
}

/// Upgrades `http://img.bwcgee.cn` URLs to https and, with [resizeWebP]
/// and no existing query, appends the WebP thumbnail transformation.
String normalizeRenrenImageUrl(String raw, {bool resizeWebP = false}) {
  var value = raw.trim();
  if (value.isEmpty) return '';
  if (value.startsWith('//')) value = 'https:$value';
  final uri = Uri.tryParse(value);
  if (uri == null) return value;
  if (uri.host.toLowerCase() == 'img.bwcgee.cn') {
    var upgraded = uri;
    if (uri.scheme.toLowerCase() == 'http') {
      upgraded = uri.replace(scheme: 'https');
    }
    if (resizeWebP && uri.query.isEmpty) {
      upgraded = upgraded.replace(query: _imgResizeQuery);
    }
    return upgraded.toString();
  }
  return value;
}
