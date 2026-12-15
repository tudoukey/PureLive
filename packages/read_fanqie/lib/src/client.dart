import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:read_fanqie/src/crypto.dart';
import 'package:read_fanqie/src/flex.dart';
import 'package:read_fanqie/src/models.dart';
import 'package:read_fanqie/src/protocol.dart';
import 'package:read_fanqie/src/sign.dart';

/// One HTTP exchange; injectable for tests. Result [headers] are
/// response headers with lower-cased names; `set-cookie` joins cookies
/// with `\n` when several arrive. Request [body] is text, except the
/// device-registration call whose binary body is a latin1 byte string
/// (content type `application/octet-stream`); a custom transport must
/// latin1-encode it back to bytes. The default transport does.
typedef FanqieTransport = Future<({int status, Map<String, String> headers, String body, Uri finalUri})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// A Fanqie API failure. [status] is the HTTP status (0 for network
/// failures, 402 for paid chapters), [code] the API error code when
/// the server sent one.
final class FanqieException implements Exception {
  /// Creates the exception.
  const new(this.status, this.message, {this.code = ''});

  /// HTTP status.
  final int status;

  /// Human-readable message (server wording when sent).
  final String message;

  /// API error code when sent.
  final String code;

  @override
  String toString() => 'FanqieException(HTTP $status${code.isEmpty ? '' : ' $code'}): $message';
}

/// Internal marker for the app API's empty-body throttle response.
final class _EmptyResponse implements Exception {
  const new();
}

/// Pure Dart client for Fanqie Novel （番茄小说）.
///
/// Discovery lists (recommend / ranking / categories / category books)
/// use the web API. Search, book detail, directory and chapter text
/// use the anonymous app API: the client registers a throwaway device
/// (no login), signs requests (Gorgon/Helios/Medusa), negotiates the
/// chapter content key and decrypts free chapters. Paid chapters are
/// reported as [FanqieException] with status 402, never bypassed.
///
/// An imported web cookie (see [importCookie]) identifies the user for
/// [currentUser] and is attached to web requests; app reading stays
/// anonymous. State lives in memory only: persist [cookie] and
/// [deviceId] yourself and pass them back to the constructor to reuse
/// the session and the registered device.
final class FanqieClient {
  /// Creates a client; transport defaults to dart:io. A non-empty
  /// [cookie] is imported through the allowlist (throws
  /// [FormatException] when invalid). [deviceId] is the opaque token
  /// previously read from [deviceId]; anything else registers a fresh
  /// anonymous device on first app-API use.
  new({
    FanqieTransport? transport,
    String cookie = '',
    String deviceId = '',
    String webBaseUrl = fanqieWebBaseUrl,
    String appApiOrigin = fanqieAppApiOrigin,
    String registerOrigin = fanqieRegisterOrigin,
    int Function()? nowMillis,
  }) : _transport = transport ?? _ioTransport,
       _webBaseUrl = webBaseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
       _appApiOrigin = appApiOrigin.trim().replaceAll(RegExp(r'/+$'), ''),
       _registerOrigin = registerOrigin.trim().replaceAll(RegExp(r'/+$'), ''),
       _nowMillis = nowMillis ?? (() => DateTime.now().millisecondsSinceEpoch),
       _profile = FanqieDeviceProfile.fromToken(deviceId) {
    if (cookie.trim().isNotEmpty) importCookie(cookie);
  }

  final FanqieTransport _transport;
  final String _webBaseUrl;
  final String _appApiOrigin;
  final String _registerOrigin;
  final int Function() _nowMillis;
  final Random _random = Random.secure();

  Map<String, String> _cookies = {};
  FanqieDeviceProfile? _profile;
  Future<FanqieDeviceProfile>? _guestFuture;
  Uint8List? _contentKey;
  final Set<int> _keyTried = {};

  /// Current allowlisted cookie header, empty when no session imported.
  String get cookie => _cookies.isEmpty ? '' : formatFanqieCookieHeader(_cookies);

  /// Opaque registered-device token to persist and pass back as the
  /// constructor `deviceId`; empty until the first app-API call
  /// registers (or restores) a device.
  String get deviceId => _profile?.token ?? '';

  /// Whether an imported logged-in session cookie exists.
  bool get hasSession => hasFanqieSession(_cookies);

  /// Imports a browser Cookie header, keeping only allowlisted Fanqie
  /// cookies. Throws [FormatException] when the value is malformed or
  /// carries no allowlisted cookie.
  void importCookie(String raw) {
    _cookies = parseFanqieCookies(raw);
  }

  /// Drops the imported session. The anonymous device is kept.
  void clearSession() {
    _cookies = {};
  }

  // ------------------------------------------------------------ web lists

  /// Home recommendation list. [page] is 0-based.
  Future<List<FanqieBook>> recommend({int page = 0, int limit = 20}) {
    final size = limit <= 0 ? 20 : limit;
    final offset = (page < 0 ? 0 : page) * size;
    return _webBookList('/api/rank/recommend/list', {'limit': '$size', 'offset': '$offset'});
  }

  /// Hot ranking list. [page] is 0-based.
  Future<List<FanqieBook>> ranking({int page = 0, int limit = 20}) {
    final size = limit <= 0 ? 20 : limit;
    final offset = (page < 0 ? 0 : page) * size;
    return _webBookList('/api/author/misc/top_book_list/v1/', {'limit': '$size', 'offset': '$offset'});
  }

  /// Top-level categories. [gender] accepts '1'/'male'/'男' (male),
  /// '0'/'2'/'female'/'女' (female) and '' (all); the returned
  /// [FanqieCategory.gender] is normalised to '1', '0' or ''.
  Future<List<FanqieCategory>> categories({String gender = ''}) async {
    final channel = _genderChannel(gender);
    final data = await _webJson('/api/author/book/category_list/v0/', {if (channel.isNotEmpty) 'gender': channel});
    final main = <FanqieCategory>[];
    final all = <FanqieCategory>[];
    final seenMain = <String>{};
    final seenAll = <String>{};
    for (final row in flexList(data)) {
      final map = flexMap(row);
      if (map == null) continue;
      final id = firstNonEmpty([flexStr(map['category_id']), flexStr(map['id'])]);
      final name = stripHtml(firstNonEmpty([flexStr(map['name']), flexStr(map['category_name'])]));
      if (id.isEmpty || name.isEmpty) continue;
      final category = FanqieCategory(id: id, name: name, gender: channel);
      if (seenAll.add(id)) all.add(category);
      if (flexStr(map['label']) == '主分类' && seenMain.add(id)) main.add(category);
    }
    return main.isNotEmpty ? main : all;
  }

  /// Books under one category (rank list for that category).
  /// [gender] takes the same values as [categories]; empty means the
  /// male channel, matching the web rank page default.
  Future<List<FanqieBook>> categoryBooks(String categoryId, {int page = 0, int limit = 20, String gender = ''}) {
    final size = limit <= 0 ? 20 : limit;
    final offset = (page < 0 ? 0 : page) * size;
    return _webBookList('/api/rank/category/list', {
      'app_id': fanqieAppAid,
      'rank_list_type': '3',
      'offset': '$offset',
      'limit': '$size',
      'category_id': categoryId.trim(),
      'rank_version': '',
      'gender': _genderChannel(gender) == '0' ? '2' : '1',
      'rankMold': '1',
    });
  }

  static String _genderChannel(String gender) => switch (gender.trim().toLowerCase()) {
    '1' || 'male' || 'm' || '男' || '男生' || '男频' => '1',
    '0' || '2' || 'female' || 'f' || '女' || '女生' || '女频' => '0',
    _ => '',
  };

  Future<List<FanqieBook>> _webBookList(String path, Map<String, String> query) async {
    final data = await _webJson(path, query);
    final rows = _bookRows(data);
    return [
      for (final row in rows)
        if (row.id.isNotEmpty || row.title.isNotEmpty) row,
    ];
  }

  List<FanqieBook> _bookRows(Object? data) {
    List<Object?> rowsOf(Object? value) {
      if (value is List) return flexList(value);
      final map = flexMap(value);
      if (map == null) return const [];
      for (final key in ['book_list', 'publication_list', 'data_list', 'list', 'books']) {
        final rows = flexList(map[key]);
        if (rows.isNotEmpty) return rows;
      }
      return const [];
    }

    return [
      for (final row in rowsOf(data))
        if (flexMap(row) != null) FanqieBook.fromJson(flexMap(row)!),
    ];
  }

  /// GETs a web JSON endpoint and returns its `data` payload (or the
  /// whole body when there is no envelope).
  Future<Object?> _webJson(String path, Map<String, String> query) async {
    final uri = Uri.parse('$_webBaseUrl$path').replace(queryParameters: query.isEmpty ? null : query);
    final result = await _send('GET', uri, _webHeaders(), null);
    final decoded = _decodeJson(result.body);
    final envelope = flexMap(decoded);
    if (result.status < 200 || result.status >= 300) {
      throw FanqieException(
        result.status,
        _envelopeMessage(envelope) ?? 'HTTP ${result.status}',
        code: _envelopeCode(envelope),
      );
    }
    if (envelope == null) {
      throw FanqieException(result.status, 'response is not json', code: 'bad_json');
    }
    final code = flexInt(envelope['code']);
    if (code != 0) {
      throw FanqieException(result.status, _envelopeMessage(envelope) ?? 'api error $code', code: '$code');
    }
    return envelope.containsKey('data') ? envelope['data'] : envelope;
  }

  Map<String, String> _webHeaders() => {
    'User-Agent': fanqieWebUserAgent,
    'Accept': 'application/json',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Referer': '$_webBaseUrl/',
    if (hasSession) 'Cookie': cookie,
  };

  // ------------------------------------------------------------- app api

  /// Searches books through the anonymous app search tab.
  /// [page] is 0-based.
  Future<List<FanqieBook>> search(String keyword, {int page = 0, int limit = 20}) async {
    final query = keyword.trim();
    if (query.isEmpty) return const [];
    final size = limit <= 0 ? 20 : limit;
    final offset = (page < 0 ? 0 : page) * size;
    final data = await _appCall(
      () => _appGet('/reading/bookapi/search/tab/v', [
        ('query', query),
        ('offset', '$offset'),
        ('count', '$size'),
        ('tab_type', '3'),
        ('search_source', '1'),
        ('tab_name', 'feed'),
        ('user_is_login', '0'),
      ]),
    );
    final root = flexMap(data);
    final tabs = flexList(root?['search_tabs']);
    if (tabs.isEmpty) return const [];
    Map<String, Object?>? selected;
    for (final tab in tabs) {
      final map = flexMap(tab);
      if (map == null) continue;
      selected ??= map;
      if (flexInt(map['tab_type']) == 3) {
        selected = map;
        break;
      }
    }
    final books = <FanqieBook>[];
    final seen = <String>{};
    void collect(List<Object?> cells, int depth) {
      if (depth >= 16) return;
      for (final cell in cells) {
        final map = flexMap(cell);
        if (map == null) continue;
        for (final key in ['book_data', 'bookData']) {
          for (final row in flexList(map[key])) {
            final bookMap = flexMap(row);
            if (bookMap == null) continue;
            final book = FanqieBook.fromJson(bookMap);
            if (book.id.isEmpty || book.title.isEmpty || !seen.add(book.id)) continue;
            books.add(book);
          }
        }
        collect(flexList(map['cell_data']), depth + 1);
      }
    }

    collect(flexList(selected?['data']), 0);
    return books;
  }

  /// Book detail from the app directory endpoint's `book_info`.
  Future<FanqieBook> bookDetail(String bookId) async {
    final raw = await _directoryRaw(bookId);
    final info = flexMap(raw['book_info']);
    if (info == null) {
      throw const FanqieException(404, 'book not found', code: 'not_found');
    }
    var book = FanqieBook.fromJson(info);
    if (book.id.isEmpty) book = book.copyWith(id: bookId.trim());
    final itemCount = flexList(raw['item_data_list']).length;
    if (book.chapterCount == 0 && itemCount > 0) {
      book = book.copyWith(chapterCount: itemCount);
    }
    if (book.title.isEmpty && itemCount == 0) {
      throw const FanqieException(404, 'book not found', code: 'not_found');
    }
    return book;
  }

  /// Chapter directory in reading order.
  Future<List<FanqieChapter>> directory(String bookId) async {
    final raw = await _directoryRaw(bookId);
    final info = flexMap(raw['book_info']);
    var bookPaid = false;
    if (info != null) {
      bookPaid = flexInt(info['vip_book']) != 0 || flexInt(info['need_pay']) != 0;
      if (flexStr(info['sale_type']).toLowerCase() == 'paid_publication' && flexInt(info['book_type']) != 0) {
        bookPaid = true;
      }
    }
    final chapters = <FanqieChapter>[];
    var seq = 0;
    for (final item in flexList(raw['item_data_list'])) {
      final map = flexMap(item);
      if (map == null) continue;
      final id = firstNonEmpty([flexStr(map['item_id']), flexStr(map['itemId']), flexStr(map['id'])]);
      if (id.isEmpty) continue;
      seq++;
      final itemPaid =
          bookPaid ||
          flexInt(map['need_pay']) != 0 ||
          flexBool(map['is_vip']) ||
          flexBool(map['isVip']) ||
          flexBool(map['vip']);
      chapters.add(
        FanqieChapter(
          id: id,
          bookId: bookId.trim(),
          title: stripHtml(flexStr(map['title'])),
          index: seq,
          wordCount: flexInt(map['chapter_word_number'] ?? map['word_count']),
          isVip: itemPaid,
          volumeTitle: flexStr(map['volume_name']),
        ),
      );
    }
    if (chapters.isEmpty) {
      throw const FanqieException(404, 'directory not found', code: 'not_found');
    }
    return chapters;
  }

  Future<Map<String, Object?>> _directoryRaw(String bookId) async {
    final id = bookId.trim();
    if (id.isEmpty) {
      throw const FanqieException(400, 'bookId is empty', code: 'bad_id');
    }
    final data = await _appCall(
      () => _appGet('/reading/bookapi/directory/all_items/v', [
        ('book_id', id),
        ('need_book_info', '1'),
        ('tab_type', '0'),
      ]),
    );
    return flexMap(data) ?? const {};
  }

  /// Reads one chapter's decrypted paragraphs. Free chapters of free
  /// books read anonymously; a paid chapter throws [FanqieException]
  /// with status 402 and code `need_pay`.
  Future<FanqieChapterContent> chapterContent(String bookId, String chapterId) {
    return _appCall(() => _chapterContentOnce(bookId.trim(), chapterId.trim()));
  }

  Future<FanqieChapterContent> _chapterContentOnce(String bookId, String chapterId) async {
    if (bookId.isEmpty || chapterId.isEmpty) {
      throw const FanqieException(400, 'bookId/chapterId is empty', code: 'bad_id');
    }
    final pairs = [('book_id', bookId), ('item_id', chapterId)];
    var raw = flexMap(await _appGet('/reading/reader/full/v', pairs)) ?? const <String, Object?>{};
    _throwIfPaid(raw);
    // Key registration comes first, as in the real app: crypt_status=2
    // with an "Invalid" placeholder otherwise, then refetch.
    if (flexInt(raw['crypt_status']) == 2) {
      await _ensureContentKey(flexInt(raw['key_version']));
      raw = flexMap(await _appGet('/reading/reader/full/v', pairs)) ?? const <String, Object?>{};
      _throwIfPaid(raw);
    }
    final content = flexStr(raw['content']);
    if (content.isEmpty) throw const _EmptyResponse();
    if (content == 'Invalid') {
      throw const FanqieException(502, 'chapter content placeholder (crypt key negotiation failed)', code: 'crypt');
    }
    final key = await _ensureContentKey(flexInt(raw['key_version']));
    final Uint8List markupBytes;
    try {
      markupBytes = decryptFanqieChapterContent(content, key, flexInt(raw['compress_status']));
    } on FormatException catch (e) {
      throw FanqieException(502, 'chapter decrypt failed: ${e.message}', code: 'decrypt');
    }
    final novel = flexMap(raw['novel_data']) ?? const <String, Object?>{};
    String navId(Object? value) {
      final id = flexStr(value);
      return id == '0' ? '' : id;
    }

    return FanqieChapterContent(
      bookId: firstNonEmpty([flexStr(novel['book_id']), bookId]),
      chapterId: firstNonEmpty([flexStr(novel['item_id']), chapterId]),
      title: stripHtml(firstNonEmpty([flexStr(raw['title']), flexStr(novel['title'])])),
      paragraphs: fanqieMarkupToParagraphs(utf8.decode(markupBytes, allowMalformed: true)),
      previousChapterId: navId(novel['pre_item_id']),
      nextChapterId: navId(novel['next_item_id']),
    );
  }

  void _throwIfPaid(Map<String, Object?> raw) {
    final novel = flexMap(raw['novel_data']);
    if (novel == null) return;
    final saleType = flexStr(novel['sale_type']).toLowerCase();
    final paid =
        flexInt(novel['need_pay']) != 0 ||
        flexBool(novel['is_paid_story']) ||
        saleType == 'paid_publication' ||
        saleType == 'publication';
    if (paid) {
      throw const FanqieException(402, '付费章节，当前账号无阅读权限', code: 'need_pay');
    }
  }

  /// The logged-in user for the imported cookie, or null when there is
  /// no session or it has expired.
  Future<FanqieUser?> currentUser() async {
    if (!hasSession) return null;
    final uri = Uri.parse('$_webBaseUrl/api/reader/user/info');
    final result = await _send('GET', uri, _webHeaders(), null);
    if (result.status == 401 || result.status == 403) return null;
    final envelope = flexMap(_decodeJson(result.body));
    if (result.status < 200 || result.status >= 300) {
      throw FanqieException(
        result.status,
        _envelopeMessage(envelope) ?? 'HTTP ${result.status}',
        code: _envelopeCode(envelope),
      );
    }
    if (envelope == null) {
      throw FanqieException(result.status, 'response is not json', code: 'bad_json');
    }
    final data = flexMap(envelope['data']) ?? const <String, Object?>{};
    final id = firstNonEmpty([
      flexStr(data['id']),
      flexStr(data['user_id']),
      flexStr(data['userId']),
      flexStr(data['uid']),
    ]);
    final nickname = stripHtml(
      firstNonEmpty([
        flexStr(data['nickname']),
        flexStr(data['nick_name']),
        flexStr(data['name']),
        flexStr(data['screen_name']),
      ]),
    );
    final isLogin = data['is_login'];
    final notLoggedIn =
        flexInt(envelope['code']) != 0 || (isLogin != null && !flexBool(isLogin)) || (id.isEmpty && nickname.isEmpty);
    if (notLoggedIn) return null;
    return FanqieUser(
      id: id,
      nickname: nickname,
      avatarUrl: firstNonEmpty([flexStr(data['avatar_url']), flexStr(data['avatarUrl']), flexStr(data['avatar'])]),
    );
  }

  // ------------------------------------------------------- app plumbing

  /// Runs one app-API operation, retrying once with a fresh device
  /// when the server throttles into empty bodies or rejects the
  /// device registration (code 110).
  Future<T> _appCall<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on _EmptyResponse {
      _resetDevice();
      try {
        return await operation();
      } on _EmptyResponse {
        throw const FanqieException(502, 'app api returned empty response', code: 'empty');
      }
    } on FanqieException catch (e) {
      if (e.code != '110') rethrow;
      _resetDevice();
      return await operation();
    }
  }

  void _resetDevice() {
    _profile = null;
    _guestFuture = null;
    _contentKey = null;
    _keyTried.clear();
  }

  Future<FanqieDeviceProfile> _ensureGuest() {
    final profile = _profile;
    if (profile != null && profile.isRegistered) return Future.value(profile);
    return _guestFuture ??= _register().whenComplete(() => _guestFuture = null);
  }

  Future<FanqieDeviceProfile> _register() async {
    final random = [for (var i = 0; i < 72; i++) _random.nextInt(256)];
    var profile = FanqieDeviceProfile(
      cdid: fanqieUuid(random.sublist(0, 16)),
      openUdid: hexEncode(random.sublist(16, 24)),
      clientUdid: fanqieUuid(random.sublist(24, 40)),
      oaid: fanqieUuid(random.sublist(40, 56)),
      reqId: fanqieUuid(random.sublist(56, 72)),
    );
    final body = buildFanqieRegisterBody(profile, _nowMillis());
    final uri = Uri.parse(
      '$_registerOrigin$fanqieRegisterPath?req_id=${Uri.encodeQueryComponent(profile.reqId)}&tt_data=a',
    );
    final result = await _send('POST', uri, {
      'User-Agent': fanqieAppUserAgent,
      'Content-Type': 'application/octet-stream;tt-data=a',
      'log-encode-type': 'gzip',
      'sdk-version': '2',
      'passport-sdk-version': '5051452',
      'x-vc-bdturing-sdk-version': '4.0.3.cn',
      'x-ss-dp': fanqieAppAid,
      'X-SS-STUB': hexEncode(Md5.digest(body)).toUpperCase(),
    }, latin1.decode(body));
    if (result.status < 200 || result.status >= 300) {
      throw FanqieException(result.status, 'device registration failed: HTTP ${result.status}', code: 'register');
    }
    final parsed = flexMap(_decodeJson(result.body));
    if (parsed == null) {
      throw const FanqieException(502, 'device_register response is not json', code: 'register');
    }
    final deviceId = firstNonEmpty([flexStr(parsed['device_id_str']), flexStr(parsed['device_id'])]);
    final installId = firstNonEmpty([flexStr(parsed['install_id_str']), flexStr(parsed['install_id'])]);
    if (deviceId.isEmpty || deviceId == '0' || installId.isEmpty || installId == '0') {
      throw const FanqieException(502, 'anonymous registration returned no device_id/install_id', code: 'register');
    }
    final guestCookies = _parseSetCookies(result.headers['set-cookie'] ?? '');
    profile = profile.copyWith(
      deviceId: deviceId,
      installId: installId,
      ttReq: guestCookies['ttreq'] ?? '',
      storeRegion: guestCookies['store-region'] ?? '',
      storeRegionSrc: guestCookies['store-region-src'] ?? '',
    );
    _profile = profile;
    return profile;
  }

  Map<String, String> _parseSetCookies(String header) {
    final out = <String, String>{};
    for (final line in header.split('\n')) {
      final first = line.split(';').first.trim();
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      out[first.substring(0, eq).trim()] = first.substring(eq + 1).trim();
    }
    return out;
  }

  Map<String, String> _appHeaders(FanqieDeviceProfile profile, SignedRequest signed) {
    final headers = <String, String>{
      'User-Agent': fanqieAppUserAgent,
      'x-ss-dp': fanqieAppAid,
      'lc': '101',
      'Cookie': fanqieGuestCookie(profile),
      'Accept-Encoding': 'gzip',
      ...signed.headers,
      'x-reading-request': '${signed.ticket}-${_random.nextInt(0x7fffffff)}',
    };
    return headers..removeWhere((_, value) => value.isEmpty);
  }

  Future<Object?> _appGet(String path, List<(String, String)> extraPairs) async {
    final profile = await _ensureGuest();
    final pairs = [...fanqieDeviceQueryPairs(profile), ...extraPairs];
    final signed = signGet(pairs, _nowMillis(), profile.deviceId, fanqieAppVersionName);
    final uri = Uri.parse('$_appApiOrigin$path?${signed.query}');
    final result = await _send('GET', uri, _appHeaders(profile, signed), null);
    return _parseAppResponse(path, result);
  }

  Future<Object?> _appPost(String path, Map<String, Object?> bodyObject) async {
    final profile = await _ensureGuest();
    final body = utf8.encode(jsonEncode(bodyObject));
    final signed = signPost(
      path,
      fanqieDeviceQueryPairs(profile),
      _nowMillis(),
      profile.deviceId,
      fanqieAppVersionName,
      body,
    );
    final uri = Uri.parse('$_appApiOrigin$path?${signed.query}');
    final result = await _send('POST', uri, _appHeaders(profile, signed), utf8.decode(body));
    return _parseAppResponse(path, result);
  }

  Object? _parseAppResponse(
    String path,
    ({int status, Map<String, String> headers, String body, Uri finalUri}) result,
  ) {
    if (result.status < 200 || result.status >= 300) {
      throw FanqieException(result.status, 'app api HTTP ${result.status} @ $path');
    }
    if (result.body.trim().isEmpty) throw const _EmptyResponse();
    final envelope = flexMap(_decodeJson(result.body));
    if (envelope == null) {
      throw FanqieException(result.status, 'app api response is not json @ $path', code: 'bad_json');
    }
    final code = flexInt(envelope['code']);
    if (code != 0) {
      throw FanqieException(result.status, _envelopeMessage(envelope) ?? 'app api error $code @ $path', code: '$code');
    }
    return envelope.containsKey('data') ? envelope['data'] : envelope;
  }

  Future<Uint8List> _ensureContentKey(int version) async {
    final key = _contentKey;
    if (key != null && (version == 0 || _keyTried.contains(version))) return key;
    _keyTried.add(version);
    try {
      return await _registerContentKey(0);
    } on FanqieException {
      if (version == 0) rethrow;
      return await _registerContentKey(version);
    }
  }

  Future<Uint8List> _registerContentKey(int keyVersion) async {
    final profile = await _ensureGuest();
    final iv = utf8.encode(fanqieUuid([for (var i = 0; i < 16; i++) _random.nextInt(256)]).substring(0, 16));
    final String content;
    try {
      content = buildFanqieRegisterKeyContent(profile.deviceId, '0', iv);
    } on FormatException catch (e) {
      throw FanqieException(502, 'registerkey content build failed: ${e.message}', code: 'crypt');
    }
    final data = flexMap(await _appPost('/reading/crypt/registerkey', {'content': content, 'keyver': keyVersion}));
    final keyText = flexStr(data?['key']);
    if (keyText.isEmpty) {
      throw const FanqieException(502, 'registerkey returned no key', code: 'crypt');
    }
    final Uint8List keyBytes;
    try {
      keyBytes = decryptFanqieRegisteredKey(keyText);
    } on FormatException catch (e) {
      throw FanqieException(502, 'registerkey decrypt failed: ${e.message}', code: 'crypt');
    }
    // The server sends key bytes; the client holds them as uppercase
    // hex and re-derives the AES key from that text.
    final key = fanqieContentKeyBytes(hexEncode(keyBytes).toUpperCase());
    _contentKey = key;
    return key;
  }

  // ------------------------------------------------------------ transport

  Future<({int status, Map<String, String> headers, String body, Uri finalUri})> _send(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
  ) async {
    try {
      return await _transport(method, uri, headers, body);
    } on FanqieException {
      rethrow;
    } on _EmptyResponse {
      rethrow;
    } on Exception catch (e) {
      throw FanqieException(0, '$e', code: 'network');
    }
  }

  Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  String? _envelopeMessage(Map<String, Object?>? envelope) {
    if (envelope == null) return null;
    final message = firstNonEmpty([flexStr(envelope['message']), flexStr(envelope['msg'])]);
    return message.isEmpty ? null : message;
  }

  String _envelopeCode(Map<String, Object?>? envelope) {
    if (envelope == null) return '';
    final code = flexInt(envelope['code']);
    return code == 0 ? '' : '$code';
  }

  static Future<({int status, Map<String, String> headers, String body, Uri finalUri})> _ioTransport(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.openUrl(method, uri).timeout(const Duration(seconds: 20));
      headers.forEach(request.headers.set);
      if (body != null) {
        final contentType = headers['Content-Type'] ?? headers['content-type'] ?? '';
        final bytes = contentType.contains('octet-stream') ? latin1.encode(body) : utf8.encode(body);
        request
          ..contentLength = bytes.length
          ..add(bytes);
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      final chunks = await response.fold<BytesBuilder>(BytesBuilder(), (builder, chunk) => builder..add(chunk));
      var bytes = chunks.toBytes();
      final encoding = response.headers.value(HttpHeaders.contentEncodingHeader)?.toLowerCase() ?? '';
      if (encoding.contains('gzip') && bytes.isNotEmpty) {
        try {
          bytes = Uint8List.fromList(gzip.decode(bytes));
        } on FormatException {
          // Keep raw bytes; JSON decoding will report the failure.
        }
      }
      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        responseHeaders[name.toLowerCase()] = name.toLowerCase() == 'set-cookie'
            ? values.join('\n')
            : values.join(', ');
      });
      var finalUri = uri;
      if (response.redirects.isNotEmpty) {
        finalUri = uri.resolveUri(response.redirects.last.location);
      }
      return (
        status: response.statusCode,
        headers: responseHeaders,
        body: utf8.decode(bytes, allowMalformed: true),
        finalUri: finalUri,
      );
    } finally {
      client.close(force: true);
    }
  }
}
