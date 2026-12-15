// Device ids in fixtures exceed JavaScript's exact integer range;
// tests run on the native VM.
// ignore_for_file: avoid_js_rounded_ints

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:read_fanqie/read_fanqie.dart';
import 'package:read_fanqie/src/crypto.dart';
import 'package:read_fanqie/src/sign.dart';
import 'package:test/test.dart';

typedef _Result = ({int status, Map<String, String> headers, String body, Uri finalUri});

_Result _ok(Object? json, Uri uri, {Map<String, String> headers = const {}}) =>
    (status: 200, headers: headers, body: json is String ? json : jsonEncode(json), finalUri: uri);

// Vectors copied verbatim from the desktop client's signer tests
// (themselves from openfanqie's src/sign/selftest.mjs, MIT).
const _selftestQuery =
    'iid=7100000000000012&device_id=7100000000000011&ac=wifi&channel=update_64&aid=8662&app_name=novelread'
    '&version_code=71332&version_name=7.1.3.32&device_platform=android&os=android&ssmix=a'
    '&device_type=25053RT47C&device_brand=Redmi&language=zh&os_api=36&os_version=16'
    '&manifest_version_code=71332&resolution=1280*2772&dpi=520&update_version_code=71332&host_abi=arm64-v8a'
    '&dragon_device_type=phone&pv_player=71332&compliance_status=0&need_personal_recommend=1'
    '&player_so_load=1&is_android_pad_screen=0&ts=1700000000&_rticket=1700000000123';

const _selftestMedusaWant =
    'A/FTZfcZDJ/XJo9e1tubFVc+Mn3NSAAB4RWCpV+GAdaPOPbQwn0PhjBQM141diJtmyl2T/a/e9l/Ua76GAD7lVE8iO8JVM+r9GQqz4WMG82NmcW/ekCvP4DJjlf1JJA/hmAEqCjVlwTOnncyVKltrET+VgsiLXNjIiiYYC68mY2TlAoueYJlX0nN8o7fk6HZ+6oGDv9RWXiMsG691qofqdqd2w5QM3xh62u/JorQba4j6RuSXO5hZGFld7jtZwsyeEBzSRqwfepE1kpos/70xf+pOSW7JwWi1y4iGxXYB+2D98AbwiSBUMnhsk7dpEFETYaA3UzmhImgsRbIsTz7MrqlXXXjH8N/ejexnTi4Wde8IrOVNYTFKBjMlzKNgHOXFS7fjkwbq8KIWMInETK+CuiYyPPnv/KwZ1S3ImbmH7/WTQ+mIMnv6LxKIlcm080eWvXYhS00Tqcb/ywQaQzDm1eBAxc1SgDLnzwzLAPLrmDI4rDLqaAWcL6yhsqXydzBShsdZOwreQE9pHzhm3Kaw1ZdV/FLHMqIKnuGoGOOAv19acvxPext43+ckznl5fV5pIj1txHIxcgg8/fQMx0xYM9ubLBnL3lZr+x7226u1kUngjM/IFDSCsVcs3QRzyjAGo+2SWLa8Sicyiq1QsQB5Xw0KWMNlA7lA8dRmxrs2ANytt9GeELT6TZqAWwwoCRbae6aXm+j2qgybmCrmffHBE3gZWgQ8pTjpWWRedesWrwwfioLmyWqRmZRl9TgaWiJpFQZwLFz9WnDhbk8/rFeQjtPH+/my02pcdEXl2Onwwg7/iS5nhWwmKn/k378VIdufE0rFeIAKs9npH8SwAuxaT0GEiWv0AZuXppB6clslZlunKcJHHZK2g/UtbSWEodVLcYPhnFt7cZe46GeFxdSUxNb26BpkjTtwLQGqVFFlFqGb5ijjxz6BVEBpXbZVpLW0+OKFDlfKj166UTiQdk4GfWp28mwvGYFiVqlBDGw//nfsP/4n8SN';

// Chapter fixture captured by the desktop client from the live API
// (device 876729235416444, book 7143038691944959011 chapter 5).
const _fixtureRegContent = 'Nzg1NWZjMzYtOWQ1Zi00NW+ci2MCLa0Zq6NPYvqYIKTGw7Wo2Ifq8/Gi4Gw3TeDc';
const _fixtureRegIv = '7855fc36-9d5f-45';
const _fixtureChapterContent =
    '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';
const _fixtureChapterKey = 'E0254E385385BD990A879E7FEE29AF74';
const _fixtureChapterParas = <String>[
  '“你小子不要挑拨离间了。”李警官瞪着乔家劲，非常严厉的说，“你是放贷的，而我是警察，你觉得大家会相信谁？”',
  '齐夏看了看正在吵闹的众人，他知道李警官应该没有说谎，他真的是个刑警。',
];

void main() {
  group('crypto vectors', () {
    test('md5/sha512/sm3 of "abc"', () {
      expect(hexEncode(Md5.digest(utf8.encode('abc'))), '900150983cd24fb0d6963f7d28e17f72');
      expect(
        hexEncode(Sha512.digest(utf8.encode('abc'))),
        'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a'
        '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
      );
      expect(
        hexEncode(Sm3.digest(utf8.encode('abc'))),
        '66c7f0f462eeedd9d1f2d46bdc10e4e24167c4875cf2f7a2297da02b8f4ba8e0',
      );
    });

    test('aes-128/256 FIPS-197 block vectors via CBC with zero iv', () {
      final plain = hexDecode('00112233445566778899aabbccddeeff');
      final zeroIv = Uint8List(16);
      expect(
        hexEncode(Aes.encryptCbcRaw(hexDecode('000102030405060708090a0b0c0d0e0f'), zeroIv, plain)),
        '69c4e0d86a7b0430d8cdb78070b4c55a',
      );
      expect(
        hexEncode(
          Aes.encryptCbcRaw(
            hexDecode('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f'),
            zeroIv,
            plain,
          ),
        ),
        '8ea2b7ca516745bfeafc49904b496089',
      );
      expect(
        Aes.decryptCbcRaw(
          hexDecode('000102030405060708090a0b0c0d0e0f'),
          zeroIv,
          hexDecode('69c4e0d86a7b0430d8cdb78070b4c55a'),
        ),
        plain,
      );
    });
  });

  group('signing vectors', () {
    test('x-gorgon', () {
      expect(
        xGorgon(_selftestQuery, utf8.encode('{"a":1}'), 1700000000, 0x1234),
        '84043412400154ed198c3230d5ff1364e71df6105a46126993c0',
      );
    });

    test('x-helios', () {
      expect(assembleHelios(1700000000, 2028160147), 'k0TjeHB0e6z7jKrzVEdc7AgJOvAJLAmCsz9hNH7m/p6kqBmX');
    });

    test('keyHash and xmxor', () {
      final signKey = hexDecode('8ebdfa3806ecc5cee79423e6029ed82540bc2218bb7eaef71cb691f7aa8aa2f5');
      final (:hash, :seed) = keyHash(signKey, 2378451149);
      expect(hexEncode(hash), '1b35023431b99a949ab7b70fc50a30216076492a6229d102a7a33fa3a1104170');
      expect(hexEncode(seed), 'b0dff9ff');
      expect(hexEncode(xmxor(utf8.encode('0123456789abcdefghij'), hash)), '5c69c37694106e8cbdb2e074619a1dda6c5a5a65');
    });

    test('x-medusa', () {
      final got = assembleMedusa(
        'https://api5-normal-sinfonlineb.fqnovel.com/x/v1?aid=8662&device_id=7100000000000011&ts=1700000000',
        utf8.encode('{"a":1}'),
        1700000000,
        '7100000000000011',
        '7.1.3.32',
        const SignEntropy(
          envLaunch: 103,
          envPid: 11691,
          nowSecs: 1700000000,
          messageRandom: 1273073252,
          random: 2378451149,
          packedRandom: 2253366658,
        ),
      );
      expect(got, _selftestMedusaWant);
    });

    test('sign POST/GET shape', () {
      final body = utf8.encode('{"series_id":"1"}');
      const pairs = [('aid', '8662')];
      const ent = SignEntropy(
        nowSecs: 1700000000,
        gorgonRandom: 0x1234,
        heliosRandom: 1,
        messageRandom: 1,
        random: 1,
        packedRandom: 1,
        envLaunch: 100,
        envPid: 10001,
      );
      final post = signPost('/novel/player/video_detail/v1/', pairs, 1700000000123, '1', '7.3.9.32', body, ent);
      final get = signGet(pairs, 1700000000123, '1', '7.3.9.32', ent);
      expect(post.headers['x-ss-stub'], hexEncode(Md5.digest(body)).toUpperCase());
      expect(post.headers['x-gorgon'], isNot(get.headers['x-gorgon']));
      expect(get.headers.containsKey('x-ss-stub'), isFalse);
      expect(get.headers['x-tt-dt'], '');
      expect(get.query, contains('ts=1700000000'));
      expect(get.query, contains('_rticket='));
    });
  });

  group('content key and chapter fixture', () {
    test('registerkey content round-trips the fixture device id', () {
      final raw = base64Decode(_fixtureRegContent);
      expect(utf8.decode(raw.sublist(0, 16)), _fixtureRegIv);
      final staticKey = hexDecode('ac25c67ddd8f38c1b37a2348828e222e');
      final plain = Aes.pkcs7Unpad(Aes.decryptCbcRaw(staticKey, raw.sublist(0, 16), raw.sublist(16)));
      expect(plain.length, 16);
      var deviceId = 0;
      for (var i = 0; i < 8; i++) {
        deviceId |= plain[i] << (8 * i);
      }
      expect(deviceId, 876729235416444);

      final built = buildFanqieRegisterKeyContent('876729235416444', '0', utf8.encode('0123456789abcdef'));
      final builtRaw = base64Decode(built);
      expect(utf8.decode(builtRaw.sublist(0, 16)), '0123456789abcdef');
      final builtPlain = Aes.decryptCbcRaw(staticKey, builtRaw.sublist(0, 16), builtRaw.sublist(16));
      var builtDeviceId = 0;
      for (var i = 0; i < 8; i++) {
        builtDeviceId |= builtPlain[i] << (8 * i);
      }
      expect(builtDeviceId, 876729235416444);
    });

    test('captured chapter decrypts to the fixture paragraphs', () {
      final key = fanqieContentKeyBytes(_fixtureChapterKey);
      expect(key.length, 16);
      expect(hexEncode(key), _fixtureChapterKey.toLowerCase());
      final markup = utf8.decode(decryptFanqieChapterContent(_fixtureChapterContent, key, 1));
      final paras = fanqieMarkupToParagraphs(markup);
      expect(paras.length, greaterThanOrEqualTo(2));
      expect(paras[0], _fixtureChapterParas[0]);
      expect(paras[1], _fixtureChapterParas[1]);
    });

    test('markup paragraphs: p blocks, entities, plain fallback', () {
      expect(fanqieMarkupToParagraphs('<p>第一段：他醒来了。</p><p>第二段：窗外在下&amp;雨。</p>'), ['第一段：他醒来了。', '第二段：窗外在下&雨。']);
      expect(fanqieMarkupToParagraphs('一行\n\n二行'), ['一行', '二行']);
    });
  });

  group('cookie allowlist', () {
    test('parse keeps only allowlisted cookies, sorted header', () {
      final cookies = parseFanqieCookies('Cookie: sessionid=abc123; other=drop; uid_tt=42; ttwid=xyz');
      expect(cookies, {'sessionid': 'abc123', 'uid_tt': '42', 'ttwid': 'xyz'});
      expect(formatFanqieCookieHeader(cookies), 'sessionid=abc123; ttwid=xyz; uid_tt=42');
      expect(hasFanqieSession(cookies), isTrue);
      expect(hasFanqieSession(parseFanqieCookies('ttwid=only')), isFalse);
    });

    test('parse rejects empty, non-allowlisted and malformed values', () {
      expect(() => parseFanqieCookies(''), throwsFormatException);
      expect(() => parseFanqieCookies('other=1; another=2'), throwsFormatException);
      expect(() => parseFanqieCookies('sessionid=has space'), throwsFormatException);
      expect(() => parseFanqieCookies('sessionid=中文'), throwsFormatException);
    });

    test('client import/clear session', () {
      final client = FanqieClient(transport: _unusedTransport);
      expect(client.hasSession, isFalse);
      expect(client.cookie, '');
      client.importCookie('sid_tt=tok; junk=1');
      expect(client.hasSession, isTrue);
      expect(client.cookie, 'sid_tt=tok');
      client.clearSession();
      expect(client.hasSession, isFalse);
      expect(() => FanqieClient(transport: _unusedTransport, cookie: 'junk=1'), throwsFormatException);
    });
  });

  group('web lists and user', () {
    test('recommend/ranking parse both wire shapes, page offsets', () async {
      final seen = <Uri>[];
      final client = FanqieClient(
        transport: (method, uri, headers, body) async {
          seen.add(uri);
          if (uri.path == '/api/rank/recommend/list') {
            return _ok({
              'code': 0,
              'data': {
                'total': 9,
                'list': [
                  {
                    'bookId': '7080092010052324352',
                    'bookName': '特工易冷',
                    'author': '骁骑校',
                    'category': '都市日常',
                    'thumbUri': 'https://img.example.com/r.jpg',
                    'score': '9.1',
                    'wordNumber': '3000000',
                  },
                ],
              },
            }, uri);
          }
          return _ok({
            'code': 0,
            'data': {
              'book_list': [
                {'book_id': '1', 'book_name': '热门书', 'author': '甲', 'score': '2550万热度'},
              ],
            },
          }, uri);
        },
      );
      final rec = await client.recommend(page: 2, limit: 10);
      expect(seen.first.queryParameters['offset'], '20');
      expect(seen.first.queryParameters['limit'], '10');
      expect(rec.single.title, '特工易冷');
      expect(rec.single.score, 9.1);
      expect(rec.single.wordCount, 3000000);
      final rank = await client.ranking();
      expect(seen.last.path, '/api/author/misc/top_book_list/v1/');
      expect(rank.single.title, '热门书');
      expect(rank.single.score, 0); // popularity string is not a rating
    });

    test('categories prefer main categories and map gender', () async {
      final seenGenders = <String?>[];
      final client = FanqieClient(
        transport: (method, uri, headers, body) async {
          seenGenders.add(uri.queryParameters['gender']);
          return _ok({
            'code': 0,
            'data': [
              {'category_id': 1141, 'label': '主分类', 'name': '西方奇幻'},
              {'category_id': 1141, 'label': '主分类', 'name': '西方奇幻'},
              {'category_id': 68, 'label': '主题', 'name': '末世'},
              {'category_id': 1140, 'label': '主分类', 'name': '东方仙侠'},
            ],
          }, uri);
        },
      );
      final all = await client.categories();
      expect(all.map((c) => c.id), ['1141', '1140']);
      expect(all.first.gender, '');
      final female = await client.categories(gender: 'female');
      expect(female.first.gender, '0');
      expect(seenGenders, [null, '0']);
    });

    test('categoryBooks hits rank category list with rank gender', () async {
      late Uri seen;
      final client = FanqieClient(
        transport: (method, uri, headers, body) async {
          seen = uri;
          return _ok({
            'code': 0,
            'data': {
              'book_list': [
                {'book_id': '2', 'book_name': '分类书', 'author': '乙'},
              ],
            },
          }, uri);
        },
      );
      final books = await client.categoryBooks('1140', page: 1, limit: 5, gender: '0');
      expect(books.single.title, '分类书');
      expect(seen.path, '/api/rank/category/list');
      expect(seen.queryParameters['category_id'], '1140');
      expect(seen.queryParameters['offset'], '5');
      expect(seen.queryParameters['gender'], '2'); // rank page female channel
      expect(seen.queryParameters['rankMold'], '1');
    });

    test('web api error surfaces as FanqieException', () async {
      final client = FanqieClient(
        transport: (method, uri, headers, body) async => _ok({'code': 1001, 'message': '参数错误'}, uri),
      );
      await expectLater(client.recommend(), throwsA(isA<FanqieException>().having((e) => e.code, 'code', '1001')));
    });

    test('currentUser: no session, expired, and logged in', () async {
      var mode = 'expired';
      final client = FanqieClient(
        transport: (method, uri, headers, body) async {
          expect(uri.path, '/api/reader/user/info');
          expect(headers['Cookie'], contains('sessionid=abc'));
          if (mode == 'expired') {
            return (status: 401, headers: const <String, String>{}, body: '{}', finalUri: uri);
          }
          return _ok({
            'code': 0,
            'data': {'user_id': '12345', 'nickname': '读者甲', 'avatar_url': 'https://img.example.com/a.png'},
          }, uri);
        },
      );
      expect(await client.currentUser(), isNull);
      client.importCookie('sessionid=abc; ttwid=t');
      expect(await client.currentUser(), isNull);
      mode = 'ok';
      final user = await client.currentUser();
      expect(user?.id, '12345');
      expect(user?.nickname, '读者甲');
      expect(user?.avatarUrl, 'https://img.example.com/a.png');
    });
  });

  group('app channel end to end', () {
    test('register, directory, detail, search, chapter decrypt', () async {
      final server = _FakeAppServer();
      final client = FanqieClient(transport: server.call, nowMillis: () => 1700000000123);

      final chapters = await client.directory('999');
      expect(chapters.map((c) => c.id), ['100', '101', '102']);
      expect(chapters.first.index, 1);
      expect(chapters.first.volumeTitle, '正文');
      expect(chapters.every((c) => !c.isVip), isTrue);
      expect(server.registerCount, 1);
      expect(client.deviceId, startsWith('v1.987654321012345678.876543210987654321.'));

      final detail = await client.bookDetail('999');
      expect(detail.title, '测试之书');
      expect(detail.intro, '完整简介内容');
      expect(detail.category, '都市脑洞');
      expect(detail.status, '连载中');
      expect(detail.score, 9.4);
      expect(detail.chapterCount, 3);
      expect(detail.tags, containsAll(['都市', '脑洞', '都市脑洞']));

      final results = await client.search('十日终焉');
      expect(server.lastSearchQuery, '十日终焉');
      expect(results.map((b) => b.id), ['7143038691944959011', '7143038691944959022']);
      expect(results.first.title, '十日终焉');
      expect(results.first.score, 9.8);
      expect(results.first.status, '已完结');

      final content = await client.chapterContent('999', '101');
      expect(content.title, '测试章节');
      expect(content.paragraphs, ['第一段：他醒来了。', '第二段：窗外在下&雨。', '第三段结尾。']);
      expect(content.previousChapterId, '100');
      expect(content.nextChapterId, '102');
      // crypt_status=2 placeholder first, then registerkey, then refetch.
      expect(server.readerRequests, greaterThanOrEqualTo(2));
      expect(server.sawGorgon, isTrue);
      expect(server.sawMedusa, isTrue);
      // Device registered once and reused across calls.
      expect(server.registerCount, 1);
    });

    test('paid chapter reports 402 need_pay', () async {
      final server = _FakeAppServer(paidBook: true);
      final client = FanqieClient(transport: server.call);
      final chapters = await client.directory('999');
      expect(chapters.every((c) => c.isVip), isTrue);
      await expectLater(
        client.chapterContent('999', '101'),
        throwsA(
          isA<FanqieException>().having((e) => e.status, 'status', 402).having((e) => e.code, 'code', 'need_pay'),
        ),
      );
    });

    test('deviceId token restores the registered device', () async {
      final server = _FakeAppServer();
      final first = FanqieClient(transport: server.call);
      await first.directory('999');
      expect(server.registerCount, 1);
      final restored = FanqieClient(transport: server.call, deviceId: first.deviceId);
      expect(restored.deviceId, first.deviceId);
      await restored.directory('999');
      expect(server.registerCount, 1); // no re-registration
      expect(server.lastDeviceId, '987654321012345678');
    });

    test('empty response retries once with a fresh device', () async {
      final server = _FakeAppServer(emptyDirectoryOnce: true);
      final client = FanqieClient(transport: server.call);
      final chapters = await client.directory('999');
      expect(chapters.length, 3);
      expect(server.registerCount, 2);
    });
  });
}

Future<_Result> _unusedTransport(String method, Uri uri, Map<String, String> headers, String? body) async =>
    throw StateError('transport should not be called');

/// Offline fake of the Fanqie app API mirroring the desktop client's
/// fake server: real registration envelope checks, content-key
/// handout, encrypted chapters with crypt_status flips.
final class _FakeAppServer {
  new({this.paidBook = false, this.emptyDirectoryOnce = false});

  final bool paidBook;
  final bool emptyDirectoryOnce;

  int registerCount = 0;
  int readerRequests = 0;
  bool sawGorgon = false;
  bool sawMedusa = false;
  String lastSearchQuery = '';
  String lastDeviceId = '';
  bool _keyRegistered = false;
  bool _emptied = false;

  static final Uint8List _contentKey = hexDecode('0123456789abcdeffedcba9876543210');
  static final Uint8List _staticKey = hexDecode('ac25c67ddd8f38c1b37a2348828e222e');

  Future<_Result> call(String method, Uri uri, Map<String, String> headers, String? body) async {
    switch (uri.path) {
      case '/service/2/device_register/':
        return _register(uri, headers, body);
      case '/reading/crypt/registerkey':
        _checkSign(uri, headers);
        return _registerKey(uri, body);
      case '/reading/reader/full/v':
        _checkSign(uri, headers);
        return _readerFull(uri);
      case '/reading/bookapi/directory/all_items/v':
        _checkSign(uri, headers);
        if (emptyDirectoryOnce && !_emptied) {
          _emptied = true;
          return (status: 200, headers: const <String, String>{}, body: '', finalUri: uri);
        }
        return _directory(uri);
      case '/reading/bookapi/search/tab/v':
        _checkSign(uri, headers);
        lastSearchQuery = uri.queryParameters['query'] ?? '';
        expect(uri.queryParameters['tab_type'], '3');
        return _search(uri);
      default:
        return (status: 404, headers: const <String, String>{}, body: '{}', finalUri: uri);
    }
  }

  void _checkSign(Uri uri, Map<String, String> headers) {
    final q = uri.queryParameters;
    expect(q['iid'], '876543210987654321');
    expect(q['device_id'], '987654321012345678');
    expect(q['aid'], '1967');
    expect(q['ts'], isNotEmpty);
    expect(q['_rticket'], isNotEmpty);
    lastDeviceId = q['device_id'] ?? '';
    if ((headers['x-gorgon'] ?? '').length >= 40) sawGorgon = true;
    if ((headers['x-medusa'] ?? '').length > 100) sawMedusa = true;
    expect(headers['Cookie'], contains('install_id=876543210987654321'));
  }

  _Result _register(Uri uri, Map<String, String> headers, String? body) {
    registerCount++;
    final bytes = latin1.encode(body ?? '');
    expect(bytes.length, greaterThan(64));
    expect(bytes.sublist(0, 2), [0x74, 0x63]); // tt-data magic
    expect(headers['Content-Type'], startsWith('application/octet-stream'));
    expect(headers['log-encode-type'], 'gzip');
    expect(headers['X-SS-STUB'], hexEncode(Md5.digest(bytes)).toUpperCase());
    return _ok(
      {
        'device_id_str': '987654321012345678',
        'install_id_str': '876543210987654321',
        'device_id': 987654321012345678,
        'install_id': 876543210987654321,
      },
      uri,
      headers: const {
        'set-cookie': 'ttreq=1%3Afake-token; Path=/\nstore-region=cn-bj; Path=/\nstore-region-src=uid; Path=/',
      },
    );
  }

  _Result _registerKey(Uri uri, String? body) {
    final payload = jsonDecode(body ?? '{}') as Map<String, Object?>;
    final raw = base64Decode(payload['content']! as String);
    expect(raw.length, 32);
    final plain = Aes.decryptCbcRaw(_staticKey, raw.sublist(0, 16), raw.sublist(16));
    var deviceId = 0;
    for (var i = 0; i < 8; i++) {
      deviceId |= plain[i] << (8 * i);
    }
    expect(deviceId, 987654321012345678);
    _keyRegistered = true;
    final iv = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final cipher = Aes.encryptCbcRaw(_staticKey, iv, Aes.pkcs7Pad(_contentKey));
    return _ok({
      'data': {
        'key': base64Encode([...iv, ...cipher]),
        'keyver': 0,
      },
    }, uri);
  }

  String _encryptChapter(String markup) {
    if (!_keyRegistered) return 'Invalid';
    final iv = Uint8List.fromList(List<int>.generate(16, (i) => 0xa0 + i));
    final plain = Aes.pkcs7Pad(gzip.encode(utf8.encode(markup)));
    final cipher = Aes.encryptCbcRaw(_contentKey, iv, plain);
    return base64Encode([...iv, ...cipher]);
  }

  _Result _readerFull(Uri uri) {
    readerRequests++;
    final itemId = uri.queryParameters['item_id'] ?? '';
    final novel = <String, Object?>{
      'book_id': uri.queryParameters['book_id'],
      'item_id': itemId,
      'book_name': '测试之书',
      'author': '匿名作者',
      'title': '第$itemId章',
      'order': 1,
      'real_chapter_order': 1,
      'pre_item_id': '100',
      'next_item_id': '102',
      'need_pay': paidBook ? 1 : 0,
    };
    if (paidBook) {
      final registered = _keyRegistered;
      return _ok({
        'data': {
          'title': '付费章',
          'content': registered ? _encryptChapter('<p>试读第一段</p>') : 'Invalid',
          'crypt_status': registered ? 0 : 2,
          'compress_status': 1,
          'free_para_nums': 1,
          'paragraphs_num': 30,
          'novel_data': novel,
        },
      }, uri);
    }
    if (!_keyRegistered) {
      return _ok({
        'data': {'title': '占位', 'content': 'Invalid', 'crypt_status': 2, 'novel_data': novel},
      }, uri);
    }
    return _ok({
      'data': {
        'title': '测试章节',
        'content': _encryptChapter('<p>第一段：他醒来了。</p><p>第二段：窗外在下&amp;雨。</p><p>第三段结尾。</p>'),
        'crypt_status': 0,
        'compress_status': 1,
        'paragraphs_num': 3,
        'novel_data': novel,
      },
    }, uri);
  }

  _Result _directory(Uri uri) {
    return _ok({
      'data': {
        'item_data_list': [
          {
            'item_id': '100',
            'title': '第一章',
            'volume_name': '正文',
            'chapter_word_number': 2000,
            'first_pass_time': 1700000000,
          },
          {
            'item_id': '101',
            'title': '第二章',
            'volume_name': '正文',
            'chapter_word_number': 2100,
            'first_pass_time': 1700000100,
          },
          {
            'item_id': '102',
            'title': '第三章',
            'volume_name': '正文',
            'chapter_word_number': 2200,
            'first_pass_time': 1700000200,
          },
        ],
        'book_info': {
          'book_id': uri.queryParameters['book_id'],
          'book_name': '测试之书',
          'author': '匿名作者',
          'abstract': '短简介',
          'book_abstract_v2': '完整<em>简介</em>内容',
          'thumb_url': 'https://img.example.com/cover.heic',
          'category_v2': '[{"Name":"都市脑洞"}]',
          'creation_status': 1,
          'update_status': '连载中',
          'word_number': 123456,
          'serial_count': 3,
          'score': '9.4',
          'read_cnt_text': '12.3万人正在读',
          'tags': '都市,脑洞',
          'vip_book': paidBook ? 1 : 0,
          'need_pay': paidBook ? 1 : 0,
          'last_publish_time': '1700000200',
        },
      },
    }, uri);
  }

  _Result _search(Uri uri) {
    return _ok({
      'data': {
        'search_tabs': [
          {
            'tab_type': 1,
            'title': '综合',
            'data': [
              {
                'book_data': [
                  {'book_id': 'wrong', 'book_name': '综合条目'},
                ],
              },
            ],
          },
          {
            'tab_type': 3,
            'title': '书籍',
            'has_more': true,
            'offset': 20,
            'data': [
              {
                'book_data': [
                  {
                    'book_id': '7143038691944959011',
                    'book_name': '<em>十日</em>终焉',
                    'author': '杀虫队队员',
                    'book_abstract_v2': '完整悬疑简介',
                    'category': '悬疑脑洞',
                    'word_number': 2800000,
                    'score': 9.8,
                    'creation_status': 0,
                    'thumb_url': 'https://img.example.com/srz.heic',
                  },
                ],
              },
              {
                'cell_data': [
                  {
                    'bookData': [
                      {'book_id': '7143038691944959011', 'book_name': '十日终焉'},
                      {'book_id': '7143038691944959022', 'book_name': '嵌套结果', 'author': '作者乙', 'tags': '科幻'},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      },
    }, uri);
  }
}
