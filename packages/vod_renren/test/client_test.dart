import 'dart:convert';

import 'package:test/test.dart';
import 'package:vod_renren/vod_renren.dart';

typedef _Result = ({int status, Map<String, String> headers, String body, Uri finalUri});

_Result _ok(String body, {Map<String, String> headers = const {}}) =>
    (status: 200, headers: headers, body: body, finalUri: Uri.parse('http://127.0.0.1:9/'));

String _envelope(Object? data, {String code = '0000', int recordsTotal = 0}) =>
    jsonEncode({'code': code, 'msg': 'Success', 'recordsTotal': recordsTotal, 'data': data});

void main() {
  group('protocol vectors', () {
    test('sign matches the reference HMAC-SHA256 construction', () {
      expect(
        signRenrenRequest(
          method: 'GET',
          aliId: 'DEVICE-1',
          timestamp: '1700000000000',
          path: '/m-station/app/category',
          sortedQuery: '',
        ),
        'CCSW/kXQ4AVGnuWIL2o0lPP3K46JpFIOpnK4iZcYDt8=',
      );
    });

    test('query encoding sorts keys and form-escapes like the reference', () {
      expect(encodeRenrenQuery({'b': 'x y', 'a': '终'}), 'a=%E7%BB%88&b=x+y');
      expect(encodeRenrenQuery(const {}), '');
    });

    test('response decryption: AES-128-ECB body and plain passthrough', () {
      expect(
        decryptRenrenResponse('yIwrxsQk4MIOiA3phb+JChafr5N9LoqRXfXZEyFfE9fJtp9KDtN1ofn+gCXqPeaJ'),
        '{"code":"0000","msg":"Success","data":{"x":1}}',
      );
      expect(decryptRenrenResponse(' {"code":"0000"} '), '{"code":"0000"}');
      expect(decryptRenrenResponse(''), '');
    });

    test('play url decryption: AES-128-CBC keyed by newSign[4:20]', () {
      expect(
        decryptRenrenPlayUrl(
          'a8QQrUFh0QcSOMOPLiqpDUytFVWw1L9xUUXyJzEwhfVg6DXzAZzTnfHMi59Ebel32QKl9rlitec+yaxJzTgzBWTP48ucWfa3k6JyvuyZZr4=',
          'abcd0123456789ABCDEFzzzz',
        ),
        'https://ali-cdn-play.bwcgee.cn/video/ep1.mp4?auth_key=1890000000-abc-0-def',
      );
      expect(decryptRenrenPlayUrl('https://example.com/a.mp4', ''), 'https://example.com/a.mp4');
    });

    test('image url normalization upgrades the image host', () {
      expect(normalizeRenrenImageUrl('http://img.bwcgee.cn/a.jpg'), 'https://img.bwcgee.cn/a.jpg');
      expect(
        normalizeRenrenImageUrl('http://img.bwcgee.cn/a.jpg', resizeWebP: true),
        'https://img.bwcgee.cn/a.jpg?imageMogr2/thumbnail/400x/strip/quality/70/format/webp',
      );
      expect(normalizeRenrenImageUrl('//cdn.example.com/a.jpg'), 'https://cdn.example.com/a.jpg');
    });
  });

  RenrenClient clientWith(
    Future<_Result> Function(String method, Uri uri, Map<String, String> headers, String? body) transport, {
    String token = '',
  }) => RenrenClient(
    transport: transport,
    apiBase: 'http://127.0.0.1:9',
    deviceId: 'DEVICE-1',
    token: token,
    nowMillis: () => 1700000000000,
  );

  test('categories sends signed web_pc headers and parses flex ids', () async {
    late Map<String, String> seenHeaders;
    final client = clientWith((method, uri, headers, body) async {
      seenHeaders = headers;
      expect(uri.path, '/m-station/app/category');
      return _ok(
        _envelope([
          {'id': 571, 'name': '精选', 'target': 'CHANNEL_INDEX'},
          {'id': 721, 'name': '电影', 'target': ''},
          {'id': 1, 'name': ''},
        ]),
      );
    });
    final categories = await client.categories();
    expect(categories.map((c) => c.name), ['精选', '电影']);
    expect(categories.first.id, '571');
    expect(categories.last.position, 'CHANNEL_INDEX');
    expect(seenHeaders['aliId'], 'DEVICE-1');
    expect(seenHeaders['deviceId'], 'DEVICE-1');
    expect(seenHeaders['ct'], 'web_pc');
    expect(seenHeaders['t'], '1700000000000');
    expect(seenHeaders['x-ca-sign'], 'CCSW/kXQ4AVGnuWIL2o0lPP3K46JpFIOpnK4iZcYDt8=');
    expect(seenHeaders['token'], '');
  });

  test('home page parses banners, shelves and the info flow', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.queryParameters['position'], 'CHANNEL_INDEX');
      return _ok(
        _envelope({
          'bannerTop': [
            {
              'id': 1,
              'name': '横幅剧',
              'filmSubtitle': '副标题',
              'webImgUrl': 'http://img.bwcgee.cn/b.jpg',
              'redirectUrl': 'https://mh.example.com/drama?seasonId=42',
            },
          ],
          'sections': [
            {
              'id': 's1',
              'name': '热门',
              'sectionType': 'NORMAL',
              'sectionContents': [
                {
                  'series': [
                    {'dramaId': '10', 'title': '剧一', 'score': '9.8', 'year': 2025},
                  ],
                },
                {'dramaId': 11, 'title': '剧二'},
                {'dramaId': 11, 'title': '剧二重复'},
              ],
            },
            {'id': 'flow1', 'name': '猜你喜欢', 'sectionType': 'INFO_FLOW', 'sectionContents': <Object?>[]},
          ],
          'isEnd': false,
        }),
      );
    });
    final home = await client.homePage();
    expect(home.banners.single.dramaId, '42');
    expect(home.banners.single.coverUrl, 'https://img.bwcgee.cn/b.jpg');
    expect(home.sections.single.items.map((d) => d.title), ['剧一', '剧二']);
    expect(home.sections.single.items.first.score, '9.8');
    expect(home.flow?.componentId, 'flow1');
    expect(home.hasMore, isTrue);
  });

  test('recommend flow pages by nextPosition', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.path, '/m-station/group/recommend');
      expect(uri.queryParameters['onlyDrama'], 'true');
      return _ok(
        _envelope({
          'content': [
            {
              'recommendType': 'DRAMA',
              'recommendContent': {'dramaId': 1, 'title': '推荐剧'},
            },
            {'recommendType': 'AD', 'recommendContent': null},
          ],
          'nextPosition': 20,
          'end': false,
        }),
      );
    });
    final page = await client.recommendFlow(const RenrenInfoFlow(componentId: 'flow1', name: '猜你喜欢'));
    expect(page.items.single.title, '推荐剧');
    expect(page.next, 20);
    expect(page.hasMore, isTrue);
  });

  test('search uses cursor pagination and maps classify', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.queryParameters['keywords'], '终极');
      return _ok(
        _envelope({
          'searchDramaList': [
            {
              'id': '58458',
              'title': '<em>终极</em>名单',
              'classify': '电视剧',
              'year': 2026,
              'score': 9.3,
              'search_after': 'cursor-2',
              'tag_special': [
                {'name': '动作'},
              ],
            },
          ],
        }),
      );
    });
    final page = await client.search('终极', size: 1);
    expect(page.items.single.title, '终极名单');
    expect(page.items.single.dramaType, 'TV');
    expect(page.items.single.tags, ['动作']);
    expect(page.nextCursor, 'cursor-2');
    expect(page.hasMore, isTrue);
  });

  test('drama page decrypts the ECB response and the CBC play url', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.path, '/m-station/drama/page');
      expect(uri.queryParameters['quality'], 'AI4K');
      return _ok(
        'yqwTH22NGP5QqVCpCWst07S3AidqeFlbdt13SslKUWF14yanoj5CsXF/4+bpHdhZolRJpab6HbQ06Dwdz+lTSlCjOyOrH7wtFRli3Ouk+pGoV979+Oig0H7x9P9EimYokHq+EShg3yITbCmu73aiGdcLOqCin78LQrIF/uNNO+f2SDsL3HUtlxKqDlyzifUCtLp3v6pWJ7/QofysKaM/Y4sgvb88FFed/AswYjOrfIYv7Xh+dznynJbebP371Fc+O3pX0hK5eSvFzCDSrZZfAWc9TNoVm6+X761yX+MIs/vN/HsG7ucVD4mWsjMXmcpNGsLht4tL/DIiZ0sVZeNJZ9Mg4X6DSk99K1GQozA0XPrm7kx7TkLSP8cxXhHJQwHFSrMGzoZBlEF75u0GxXcAUkgiUrzHYRRwfxOj7cXysMGiw8Y+pkvNR3+YDbY7ejPkBEZYlL7eOJvLcjmQrSsJK4w+Bq4Szh2oV2/yNq7ClwbgRh4ZGRFpYZPa+w2+sTEu8co61Zbn00nr1bge739BkQHHwKyc91R8GvP8kf+BwSLiNIWJ35byjKxUheqEmwboWtu1rmiLAhMg/WCguItVKpObFByGi+wkqDqAuFphE5DMNjtQnFSXDrinBYX/HeuHMuDbS8+j0fq7VLdVgf7VZj02oSgDmuCX4rtbBVP/Ejdob64OlTbz6kn0tTb4tnGjxeo060yVudu8TD1T+cwuX7gIoAVY1zppfqDod21CYmJTfnYERyIVvAb5jWgRZUrtu4W5ox3Rsmh+XfqyeOc0H39DggQqh6I4yP3UgHjgrgFKbtSR2F51192RPK7k1Yx7pfKT9hhb+Vn8dpXX5uodJO85V6+6b0hp44igetyHcux8qdFsV4hAx57tMif9RYLUjLAAp9+HpS5blLay0q2LOx+8lyMqIAqtY++s92+ZiPewan5XK7ksaWGqrnOV0yxQiT1bup5hxBsrT1RU/JYjBU/HOWy5LgFnomYFPhDIle9qeczyZrEiCKsT7Urhid2Slj3eCVp7WIbHu9Wnd9Q0zBywKYMnZgtJEy+y34CT9D+gTT25ZsFzCVy2VojsfhNC6LDqbsi8LxyZd+YNX2p9HVYS0fewp2vBnWxejgaAxiXcrpvQdYw3eimLg4vSCuAnAC2fELxkcGGMnEUXcraW/u92b/03XxnhNx7GUoMF9P3WRJF7qWUFrWm69DAzb1vnAM5Z6fXTsgknxnQeRRgF4Z7R3XbSGQsxo5fvdLJY6XmZe96k6GDGAWC6TaRu6jDNg853LIvX/YRgAFgCw1XliBobHACTgzvXzuw3V0tx4f8rrcGNzNIGzb/PPgm1+23rPmzwVD7ckqawQl3AU4nE0A==',
      );
    });
    final detail = await client.dramaPage('58458');
    expect(detail.drama.title, '终极名单 第二季');
    expect(detail.drama.score, '9.3');
    expect(detail.drama.coverUrl, 'https://img.bwcgee.cn/cover.jpg');
    expect(detail.episodes.single.sid, '438434');
    final play = detail.initialPlay!;
    expect(play.url, 'https://ali-cdn-play.bwcgee.cn/video/ep1.mp4?auth_key=1890000000-abc-0-def');
    expect(play.duration, const Duration(seconds: 3136));
    expect(play.startingLength, const Duration(seconds: 15));
    expect(play.expiresAt?.millisecondsSinceEpoch, 1890000000000);
    expect(play.fiveMinutePreview, isFalse);
    expect(play.qualities.map((q) => q.code), ['SD', 'AI4K']);
  });

  test('guest drama page prefers the five-minute preview', () async {
    final client = clientWith((method, uri, headers, body) async {
      return _ok(
        _envelope({
          'newSign': 'abcd0123456789ABCDEFzzzz',
          'dramaInfo': {'dramaId': 99999, 'title': 'VIP 试看剧', 'dramaType': 'TV'},
          'episodeList': [
            {'id': 1001, 'sid': '1001', 'episodeNo': 1},
          ],
          'watchInfo': {
            'm3u8': {'url': ''},
          },
          'fiveMinutePlayInfo': {
            'fiveMinutePlayUrl': 'https://cdn.example.com/preview.mp4',
            'currentQuality': 'HD',
            'startingLength': 5000,
            'duration': 300,
          },
        }),
      );
    });
    final detail = await client.dramaPage('99999', quality: 'HD');
    expect(detail.initialPlay?.fiveMinutePreview, isTrue);
    expect(detail.initialPlay?.url, 'https://cdn.example.com/preview.mp4');
    expect(detail.initialPlay?.quality, 'HD');
  });

  test('resolvePlay classifies a VIP-gated tier', () async {
    final client = clientWith((method, uri, headers, body) async {
      return _ok(
        _envelope({
          'm3u8': null,
          'newSign': '',
          'sortedItems': [
            {'qualityCode': 'AI4K', 'canPlay': false, 'canShowVip': true, 'canShowLogin': true},
          ],
        }),
      );
    });
    await expectLater(
      client.resolvePlay('1', '2'),
      throwsA(isA<RenrenException>().having((e) => e.kind, 'kind', RenrenErrorKind.vipRequired)),
    );
  });

  test('filter search posts the filter body and reads recordsTotal', () async {
    late String? seenBody;
    final client = clientWith((method, uri, headers, body) async {
      seenBody = body;
      return _ok(
        _envelope([
          {'dramaId': 1, 'title': '筛选剧'},
        ], recordsTotal: 61),
      );
    });
    final page = await client.filterSearch(const RenrenFilterQuery(dramaType: 'TV'));
    expect(page.total, 61);
    expect(page.hasMore, isFalse);
    final sent = jsonDecode(seenBody!) as Map<String, Object?>;
    expect(sent['dramaType'], 'TV');
    expect(sent['sort'], 'hot');
  });

  test('qr login stores the session; favorites and history use it', () async {
    final seenTokens = <String>[];
    final client = clientWith((method, uri, headers, body) async {
      seenTokens.add(headers['token'] ?? '');
      return switch (uri.path) {
        '/m-station/user/scan/mark' => _ok(_envelope({'mark': 'PC_QR_CODE::abc'})),
        '/m-station/user/scan/status' => _ok(
          _envelope({
            'token': 'tok-1',
            'user': {
              'id': 7,
              'nickName': '阿人',
              'vipMedal': {'isExpired': false, 'endTime': '1890000000'},
            },
          }),
        ),
        '/m-station/user/behavior/page' => _ok(
          _envelope({
            'results': [
              {'dramaId': 5, 'title': '追剧一'},
            ],
            'total': 1,
          }),
        ),
        '/user/history/list' => _ok(
          _envelope({
            'content': [
              {
                'seasonId': '5',
                'episodeId': '50',
                'episode': 3,
                'title': '追剧一',
                'seekToPosition': 600000,
                'totalLen': 2700,
                'finish': false,
              },
            ],
            'total': 1,
          }),
        ),
        _ => _ok(_envelope(null)),
      };
    });
    final session = await client.qrStart();
    final poll = await client.qrPoll(session.mark);
    expect(poll.status, RenrenQrStatus.success);
    expect(poll.account.nickname, '阿人');
    expect(poll.account.isVip, isTrue);
    expect(client.loggedIn, isTrue);
    final favorites = await client.favorites();
    expect(favorites.items.single.title, '追剧一');
    final history = await client.history();
    expect(history.items.single.episodeNo, 3);
    expect(history.items.single.duration, const Duration(seconds: 2700));
    expect(seenTokens.last, 'tok-1');
  });

  test('sms captcha gate and login', () async {
    var sendCount = 0;
    final client = clientWith((method, uri, headers, body) async {
      if (uri.path == '/m-station/user/send/code') {
        sendCount++;
        return _ok(_envelope({'verificationCode': sendCount == 1 ? 3001 : 0}));
      }
      return _ok(
        _envelope({
          'token': 'tok-2',
          'user': {'id': '8', 'nickName': '短信用户'},
        }),
      );
    });
    await expectLater(
      client.sendSmsCode('13800000000'),
      throwsA(isA<RenrenException>().having((e) => e.kind, 'kind', RenrenErrorKind.captchaRequired)),
    );
    await client.sendSmsCode('13800000000', rid: 'rid-1');
    final account = await client.loginWithSms('13800000000', '123456');
    expect(account.mobile, '13800000000');
    expect(client.currentAccount.token, 'tok-2');
  });

  test('api error codes map to kinds; favorites require login', () async {
    final client = clientWith((method, uri, headers, body) async {
      return _ok(jsonEncode({'code': '1024', 'msg': '请登录', 'data': null}));
    });
    await expectLater(
      client.categories(),
      throwsA(isA<RenrenException>().having((e) => e.kind, 'kind', RenrenErrorKind.needLogin)),
    );
    await expectLater(
      client.favorites(),
      throwsA(isA<RenrenException>().having((e) => e.kind, 'kind', RenrenErrorKind.needLogin)),
    );
  });

  test('primary 5xx fails over to the fallback base', () async {
    final hosts = <String>[];
    final client = RenrenClient(
      transport: (method, uri, headers, body) async {
        hosts.add(uri.host);
        if (uri.host == 'primary.example.com') {
          return (status: 502, headers: const <String, String>{}, body: 'bad gateway', finalUri: uri);
        }
        return _ok(_envelope(<Object?>[]));
      },
      apiBase: 'https://primary.example.com',
      fallbackBase: 'https://fallback.example.com',
      deviceId: 'DEVICE-1',
      nowMillis: () => 1700000000000,
    );
    expect(await client.categories(), isEmpty);
    expect(hosts, ['primary.example.com', 'fallback.example.com']);
  });
}
