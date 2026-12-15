import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:read_fanqie/src/crypto.dart';
import 'package:read_fanqie/src/flex.dart';

/// Fanqie web base (recommend/rank/category lists, cookie session).
const fanqieWebBaseUrl = 'https://fanqienovel.com';

/// Fanqie app API origin (signed anonymous reading endpoints).
const fanqieAppApiOrigin = 'https://api5-normal-sinfonlinea.fqnovel.com';

/// Anonymous device registration origin.
const fanqieRegisterOrigin = 'https://log5-applog-lq.fqnovel.com';

/// Device registration path.
const fanqieRegisterPath = '/service/2/device_register/';

/// App id (`aid`) of Fanqie Novel.
const fanqieAppAid = '1967';

/// App version name sent in device query pairs and signing.
const fanqieAppVersionName = '6.1.7.32';

/// App version code.
const fanqieAppVersionCode = '61732';

/// App package name.
const fanqieAppPackage = 'com.dragon.read';

/// Browser user agent for the web endpoints.
const fanqieWebUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// App user agent for the signed app endpoints.
const fanqieAppUserAgent =
    'com.dragon.read/61732 (Linux; U; Android 14; zh_CN; 23127PN0CC; Build/UKQ1.230804.001; '
    'Cronet/TTNetVersion:8d40f833 2026-03-03 QuicVersion:21ac1950 2025-11-18)';

/// Cookie names accepted on import; everything else is dropped.
const fanqieAllowedCookies = <String>{
  'sessionid',
  'sessionid_ss',
  'sid_tt',
  'sid_guard',
  'sid_ucp_v1',
  'ssid_ucp_v1',
  'tt_sessionid',
  'uid_tt',
  'uid_tt_ss',
  'ttwid',
  'passport_csrf_token',
  'passport_auth_status',
  'passport_auth_status_ss',
  'passport_csrf_token_default',
  'csrf_session_id',
};

/// Cookie names that count as a logged-in session.
const fanqieSessionCookies = <String>{
  'sessionid',
  'sessionid_ss',
  'sid_tt',
  'sid_guard',
  'sid_ucp_v1',
  'ssid_ucp_v1',
  'tt_sessionid',
  'uid_tt',
  'uid_tt_ss',
};

bool _isPrintableAscii(String s) => s.codeUnits.every((c) => c >= 0x20 && c <= 0x7e);

/// Parses a browser Cookie header string, rejecting control/non-ASCII
/// characters and retaining only allowlisted Fanqie cookies. Throws
/// [FormatException] when nothing allowlisted (or an invalid value for
/// an allowlisted name) is present.
Map<String, String> parseFanqieCookies(String raw) {
  if (!_isPrintableAscii(raw)) {
    throw const FormatException('cookie contains control or non-ASCII characters');
  }
  var trimmed = raw.trim();
  if (trimmed.length >= 7 && trimmed.substring(0, 7).toLowerCase() == 'cookie:') {
    trimmed = trimmed.substring(7).trim();
  }
  if (trimmed.isEmpty) {
    throw const FormatException('empty cookie string');
  }
  final out = <String, String>{};
  for (final part in trimmed.split(';')) {
    final piece = part.trim();
    if (piece.isEmpty) continue;
    final eq = piece.indexOf('=');
    if (eq < 0) continue;
    final name = piece.substring(0, eq).trim();
    final value = piece.substring(eq + 1).trim();
    if (!fanqieAllowedCookies.contains(name)) continue;
    if (value.isEmpty || !_isPrintableAscii(value) || value.contains(' ') || value.contains('\t')) {
      throw FormatException('invalid value for cookie "$name"');
    }
    out[name] = value;
  }
  if (out.isEmpty) {
    throw const FormatException('no allowlisted Fanqie session cookies found');
  }
  return out;
}

/// Formats cookies as a Cookie header, names sorted.
String formatFanqieCookieHeader(Map<String, String> cookies) {
  final names = cookies.keys.toList()..sort();
  return names.map((name) => '$name=${cookies[name]}').join('; ');
}

/// Whether [cookies] carry a logged-in session cookie.
bool hasFanqieSession(Map<String, String> cookies) =>
    cookies.entries.any((e) => fanqieSessionCookies.contains(e.key) && e.value.isNotEmpty);

// ------------------------------------------------- registration envelope

final Uint8List _ttEncryptConstant = hexDecode(
  '4dd4c2e6b83162090e52b3c7a6733ba41cb2462b829ab58a196b39db57177524f49baf7f08e8d68d26a72e37c1a95a2f1f05a51892aef2949732b62a38aadd58',
);
final Uint8List _ttEncryptPrefix = hexDecode('3176c9b6d71579d7e82179c9e7cbde787b54d541bad3b15f2e8fed92293fa25a');

/// The tt-data envelope wrapping the gzipped registration plaintext:
/// magic + prefix + AES-128-CBC(sha512(input) || input), key/iv derived
/// from sha512 hashes of the fixed prefix and constant.
Uint8List ttEncrypt(List<int> input) {
  final prefixHash = Sha512.digest(_ttEncryptPrefix);
  final keyIv = Sha512.digest([...prefixHash, ..._ttEncryptConstant]);
  final digest = Sha512.digest(input);
  final plain = Aes.pkcs7Pad([...digest, ...input]);
  final cipher = Aes.encryptCbcRaw(keyIv.sublist(0, 16), keyIv.sublist(16, 32), plain);
  return Uint8List.fromList([0x74, 0x63, 0x05, 0x10, 0x00, 0x00, ..._ttEncryptPrefix, ...cipher]);
}

/// Local identity half of one anonymous install, generated before
/// registration; the server ids arrive afterwards.
final class FanqieDeviceProfile {
  /// Creates a profile.
  const new({
    this.cdid = '',
    this.openUdid = '',
    this.clientUdid = '',
    this.oaid = '',
    this.reqId = '',
    this.deviceId = '',
    this.installId = '',
    this.ttReq = '',
    this.storeRegion = '',
    this.storeRegionSrc = '',
  });

  /// Client device id (UUID).
  final String cdid;

  /// OpenUDID (16 hex chars).
  final String openUdid;

  /// Client UDID (UUID).
  final String clientUdid;

  /// OAID (UUID).
  final String oaid;

  /// Registration request id (UUID).
  final String reqId;

  /// Server-assigned device id, empty before registration.
  final String deviceId;

  /// Server-assigned install id, empty before registration.
  final String installId;

  /// `ttreq` guest cookie from registration.
  final String ttReq;

  /// `store-region` guest cookie from registration.
  final String storeRegion;

  /// `store-region-src` guest cookie from registration.
  final String storeRegionSrc;

  /// Whether the server ids are present.
  bool get isRegistered => deviceId.isNotEmpty && deviceId != '0' && installId.isNotEmpty && installId != '0';

  /// Copies with server ids / guest cookies filled in.
  FanqieDeviceProfile copyWith({
    String? deviceId,
    String? installId,
    String? ttReq,
    String? storeRegion,
    String? storeRegionSrc,
  }) => FanqieDeviceProfile(
    cdid: cdid,
    openUdid: openUdid,
    clientUdid: clientUdid,
    oaid: oaid,
    reqId: reqId,
    deviceId: deviceId ?? this.deviceId,
    installId: installId ?? this.installId,
    ttReq: ttReq ?? this.ttReq,
    storeRegion: storeRegion ?? this.storeRegion,
    storeRegionSrc: storeRegionSrc ?? this.storeRegionSrc,
  );

  /// Opaque token the host app persists and passes back as the
  /// client's `deviceId` to reuse this registered device. Carries the
  /// server ids, the local identity the signed query needs, and the
  /// guest cookies. Not a credential for the user's account.
  String get token {
    if (!isRegistered) return '';
    String enc(String v) => base64Url.encode(utf8.encode(v)).replaceAll('=', '');
    return ['v1', deviceId, installId, cdid, openUdid, enc(ttReq), enc(storeRegion), enc(storeRegionSrc)].join('.');
  }

  /// Parses a [token] back into a profile; null when malformed. A bare
  /// numeric device id (no install id) cannot be reused and also
  /// returns null, so the client registers a fresh device.
  static FanqieDeviceProfile? fromToken(String token) {
    final parts = token.trim().split('.');
    if (parts.length != 8 || parts[0] != 'v1') return null;
    String dec(String v) {
      if (v.isEmpty) return '';
      final padded = v.padRight((v.length + 3) ~/ 4 * 4, '=');
      try {
        return utf8.decode(base64Url.decode(padded));
      } on FormatException {
        return '';
      }
    }

    final profile = FanqieDeviceProfile(
      deviceId: parts[1],
      installId: parts[2],
      cdid: parts[3],
      openUdid: parts[4],
      ttReq: dec(parts[5]),
      storeRegion: dec(parts[6]),
      storeRegionSrc: dec(parts[7]),
    );
    return profile.isRegistered && profile.cdid.isNotEmpty ? profile : null;
  }
}

/// Builds a UUID (v4 layout) from 16 random bytes.
String fanqieUuid(List<int> randomBytes) {
  final b = Uint8List.fromList(randomBytes.sublist(0, 16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = hexEncode(b);
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Registration plaintext JSON (ss_app_log header envelope). Field
/// order mirrors the app's envelope.
String buildFanqieRegisterPlaintext(FanqieDeviceProfile profile, int nowMillis) {
  final header = <String, Object?>{
    'display_name': '番茄免费小说',
    'update_version_code': 61732,
    'manifest_version_code': 61732,
    'app_version_minor': fanqieAppVersionName,
    'aid': 1967,
    'channel': 'xiaomi_1967_64',
    'package': fanqieAppPackage,
    'app_version': fanqieAppVersionName,
    'version_code': 61732,
    'os': 'Android',
    'os_version': '14',
    'os_api': 34,
    'device_model': '23127PN0CC',
    'device_brand': 'Xiaomi',
    'device_manufacturer': 'Xiaomi',
    'cpu_abi': 'arm64-v8a',
    'language': 'zh',
    'timezone': 8,
    'access': 'wifi',
    'region': 'CN',
    'tz_name': 'Asia/Shanghai',
    'tz_offset': 28800,
    'cdid': profile.cdid,
    'openudid': profile.openUdid,
    'clientudid': profile.clientUdid,
    'ipv6_list': <String>[],
    'sim_serial_number': <String>[],
    'oaid': <String, Object?>{
      'req_id': profile.oaid,
      'hw_id_version_code': '0',
      'take_ms': '6',
      'is_track_limited': 'false',
      'query_times': '1',
      'id': profile.oaid,
      'time': '${nowMillis - 200}',
    },
    'oaid_may_support': true,
    'req_id': profile.reqId,
    'device_platform': 'android',
    'guest_mode': 0,
    'is_system_app': 0,
    'sdk_flavor': 'china',
    'device_id': '0',
    'install_id': '0',
  };
  return '{"magic_tag":"ss_app_log","header":${jsonEncode(header)},"_gen_time":$nowMillis}';
}

/// Full registration request body: ttEncrypt(gzip(plaintext)).
Uint8List buildFanqieRegisterBody(FanqieDeviceProfile profile, int nowMillis) {
  final plain = utf8.encode(buildFanqieRegisterPlaintext(profile, nowMillis));
  return ttEncrypt(gzip.encode(plain));
}

/// Ordered device query pairs prepended to every signed app request.
List<(String, String)> fanqieDeviceQueryPairs(FanqieDeviceProfile profile) => [
  ('iid', profile.installId),
  ('device_id', profile.deviceId),
  ('ac', 'wifi'),
  ('channel', 'xiaomi_1967_64'),
  ('aid', fanqieAppAid),
  ('app_name', 'novelapp'),
  ('cdid', profile.cdid),
  ('version_code', fanqieAppVersionCode),
  ('version_name', fanqieAppVersionName),
  ('device_platform', 'android'),
  ('os', 'android'),
  ('ssmix', 'a'),
  ('device_type', '23127PN0CC'),
  ('device_brand', 'Xiaomi'),
  ('language', 'zh'),
  ('os_api', '34'),
  ('os_version', '14'),
  ('manifest_version_code', fanqieAppVersionCode),
  ('resolution', '1200*2670'),
  ('dpi', '460'),
  ('update_version_code', fanqieAppVersionCode),
  ('host_abi', 'arm64-v8a'),
  ('dragon_device_type', 'phone'),
  ('pv_player', fanqieAppVersionCode),
  ('compliance_status', '0'),
  ('need_personal_recommend', '1'),
  ('player_so_load', '1'),
  ('is_android_pad_screen', '0'),
  ('openudid', profile.openUdid),
];

/// Guest Cookie header for signed app requests.
String fanqieGuestCookie(FanqieDeviceProfile profile) {
  final parts = <String>[
    if (profile.storeRegion.isNotEmpty) 'store-region=${profile.storeRegion}',
    if (profile.storeRegionSrc.isNotEmpty) 'store-region-src=${profile.storeRegionSrc}',
    if (profile.installId.isNotEmpty) 'install_id=${profile.installId}',
    if (profile.ttReq.isNotEmpty) 'ttreq=${profile.ttReq}',
  ];
  return parts.join('; ');
}

// ------------------------------------------------------- content key

final Uint8List _registerContentKeyStatic = hexDecode('ac25c67ddd8f38c1b37a2348828e222e');

Uint8List _le64(int v) {
  final out = Uint8List(8);
  var x = v;
  for (var i = 0; i < 8; i++) {
    out[i] = x & 0xff;
    x >>= 8;
  }
  return out;
}

/// Builds the `/reading/crypt/registerkey` content field:
/// base64(iv(16 ascii) || AES-128-CBC(LE64(deviceId) || LE64(userId)))
/// with no padding, matching the app's request builder.
String buildFanqieRegisterKeyContent(String deviceId, String userId, List<int> iv) {
  final did = deviceId.isEmpty ? 0 : int.parse(deviceId);
  final uid = userId.isEmpty ? 0 : int.parse(userId);
  final plain = Uint8List.fromList([..._le64(did), ..._le64(uid)]);
  final cipher = Aes.encryptCbcRaw(_registerContentKeyStatic, iv, plain);
  return base64Encode([...iv, ...cipher]);
}

/// Decodes the registerkey response key:
/// base64(iv || AES-CBC(key bytes)) with PKCS7 padding.
Uint8List decryptFanqieRegisteredKey(String keyBase64) {
  final raw = base64Decode(keyBase64);
  if (raw.length <= 16) {
    throw const FormatException('registerkey key too short');
  }
  final plain = Aes.decryptCbcRaw(_registerContentKeyStatic, raw.sublist(0, 16), raw.sublist(16));
  return Aes.pkcs7Unpad(plain);
}

/// Mirrors the app's hexToKey: the registered key text is uppercase
/// hex; anything that does not decode to 16/32 bytes falls back to
/// ascii padding/truncation to 16.
Uint8List fanqieContentKeyBytes(String keyHexUpper) {
  try {
    final raw = hexDecode(keyHexUpper);
    if (raw.length == 16 || raw.length == 32) return raw;
  } on FormatException {
    // Fall through to the ascii fallback.
  }
  var text = keyHexUpper.toUpperCase();
  if (text.length < 16) text = text.padRight(16, '0');
  if (text.length > 16) text = text.substring(0, 16);
  return Uint8List.fromList(utf8.encode(text));
}

/// Decodes chapter content: base64(iv || AES-CBC(gzip-or-plain markup)).
Uint8List decryptFanqieChapterContent(String contentBase64, List<int> contentKey, int compressStatus) {
  final raw = base64Decode(contentBase64);
  if (raw.length <= 16) {
    throw const FormatException('chapter content too short');
  }
  final plain = Aes.pkcs7Unpad(Aes.decryptCbcRaw(contentKey, raw.sublist(0, 16), raw.sublist(16)));
  if (compressStatus == 1) {
    try {
      return Uint8List.fromList(gzip.decode(plain));
    } on FormatException {
      // Not actually gzipped; keep the plain bytes.
    }
  }
  return plain;
}

final _paragraphRe = RegExp(r'<p\b[^>]*>(.*?)</p>', dotAll: true);
final _tagRe = RegExp('<[^>]+>');

/// Flattens decrypted chapter markup into paragraphs: `<p>` blocks
/// first, plain-text line split as fallback.
List<String> fanqieMarkupToParagraphs(String markup) {
  final paragraphs = <String>[];
  for (final match in _paragraphRe.allMatches(markup)) {
    final text = unescapeHtml(match.group(1)!.replaceAll(_tagRe, '')).trim();
    if (text.isNotEmpty) paragraphs.add(text);
  }
  if (paragraphs.isNotEmpty) return paragraphs;
  final text = unescapeHtml(markup.replaceAll(_tagRe, '')).trim();
  return [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
}
