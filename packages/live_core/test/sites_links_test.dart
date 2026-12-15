import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

/// Answers requests with [handler]; records them.
final class _FakeHttp implements LiveHttp {
  new(this.handler);

  final Future<LiveResponse> Function(LiveRequest request) handler;
  final List<LiveRequest> requests = [];

  @override
  Future<LiveResponse> send(LiveRequest request) {
    requests.add(request);
    return handler(request);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async {
    final response = await send(request);
    return LiveStreamedResponse(
      status: response.status,
      body: Stream.value(response.bytes),
      url: response.url,
      headers: response.headers,
    );
  }

  @override
  void close() {}
}

LiveResponse _redirect(int status, String location, LiveRequest request) => LiveResponse(
  status: status,
  bytes: const [],
  url: request.url,
  headers: {
    'location': [location],
  },
);

/// Bilibili-like: `live.bilibili.com/<digits>`; b23.tv short links redirect.
final class _Bilibili extends LiveSite with LiveSiteLinks {
  @override
  String get id => 'bilibili';

  @override
  String get name => '哔哩哔哩';

  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.parse(url);
    return uri.host == 'live.bilibili.com' ? RoomPaths.firstSegment(uri, RegExp(r'^\d+$')) : null;
  }

  @override
  bool needsResolving(String url) => RoomPaths.hostIs(Uri.parse(url).host, 'b23.tv');

  @override
  Future<LinkResolution?> resolveUrl(String url, ShortLinkSession session) async {
    final uri = Uri.parse(url);
    final target = ShortLinkSession.redirectTarget(uri, await session.get(uri));
    return target == null ? null : LinkRedirect(target);
  }
}

/// Twitch-like: `twitch.tv/<name>`.
final class _Twitch extends LiveSite with LiveSiteLinks {
  @override
  String get id => 'twitch';

  @override
  String get name => 'Twitch';

  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.parse(url);
    return RoomPaths.hostIs(uri.host, 'twitch.tv') ? RoomPaths.firstSegment(uri, RegExp(r'^[a-zA-Z0-9_-]+$')) : null;
  }
}

/// Rooms in app deep links of share texts.
final class _DeepLink extends LiveSite with LiveSiteLinks {
  @override
  String get id => 'youtube';

  @override
  String get name => 'YouTube';

  @override
  Iterable<String> roomIdsInShareText(String text) sync* {
    for (final match in RegExp(r'appdiscover://live_audience\?room_id=(\d+)').allMatches(text)) {
      yield match.group(1)!;
    }
  }
}

/// A site without link abilities.
final class _Plain extends LiveSite {
  @override
  String get id => 'missevan';

  @override
  String get name => 'Missevan';
}

SiteRegistry _registry() =>
    SiteRegistry({'bilibili': _Bilibili.new, 'twitch': _Twitch.new, 'youtube': _DeepLink.new, 'missevan': _Plain.new});

void main() {
  test('issue246: literal Douyin room names keep terminal dots and signed spelling', () async {
    final http = _FakeHttp((_) => throw StateError('Direct room must not access network'));
    final parser = LinkParser(SiteRegistry({'douyin': () => DouyinSite(http)}), http);
    for (final id in ['aiyiwen.', 'name..', 'name.with.dot', 'name_', 'name-']) {
      final url = 'https://live.douyin.com/$id';
      expect(LinkParser.sharedHttpUrls(url).single, url);
      expect(await parser.parse(url), RoomLink('douyin', id));
      expect(await parser.parse('分享 $url。打开直播'), RoomLink('douyin', id));
    }
    const signed = 'https://LIVE.DOUYIN.COM/aiyiwen.?signature=a%2Fb%3D';
    expect(LinkParser.sharedHttpUrls(signed).single, signed);
    expect(LinkParser.sharedHttpUrls('https://live.bilibili.com/123.').single, 'https://live.bilibili.com/123');
    expect(http.requests, isEmpty);
  });

  group('SiteIds', () {
    test('the supported platforms in display order; retired ones are separate', () {
      expect(SiteIds.supported, ['bilibili', 'douyin', 'twitch', 'missevan', 'youtube']);
      expect(SiteIds.supported.toSet().intersection(SiteIds.retired), isEmpty);
      expect(SiteIds.isSupported(' Bilibili '), isTrue);
      expect(SiteIds.isSupported('huajiao'), isFalse);
      expect(SiteIds.isRetired('HUAJIAO'), isTrue);
      // An unknown stored platform id is neither supported nor retired.
      expect(SiteIds.isSupported('unknown-platform'), isFalse);
      expect(SiteIds.isRetired('unknown-platform'), isFalse);
      expect(SiteIds.isRetiredLink('https://unknown-platform.example/1'), isFalse);
    });

    test('retired links are recognised by host and subdomain', () {
      expect(SiteIds.isRetiredLink('看这个 https://rumble.com/xqc 好看'), isTrue);
      expect(SiteIds.isRetiredLink('https://example.com/xqc'), isFalse);
      expect(SiteIds.isRetiredLink('https://www.huajiao.com/l/1'), isTrue);
      expect(SiteIds.isRetiredLink('https://notrumble.com/x'), isFalse);
      expect(SiteIds.isRetiredLink('https://live.bilibili.com/1'), isFalse);
    });
  });

  group('SiteRegistry', () {
    test('one adapter per platform, created on first use and kept', () {
      var built = 0;
      final registry = SiteRegistry({
        'twitch': () {
          built++;
          return _Twitch();
        },
        'bilibili': _Bilibili.new,
      });
      expect(built, 0);
      final first = registry.of(' TWITCH ');
      expect(identical(first, registry.of('twitch')), isTrue);
      expect(built, 1);
      expect(registry.ids, ['bilibili', 'twitch'], reason: 'display order, not map order');
      expect(registry.maybeOf('unknown-platform'), isNull);
      expect(() => registry.of('unknown-platform'), throwsArgumentError);
    });

    test('the saved platform list keeps its order without duplicates or unknown ids', () {
      expect(_registry().availableIds(['twitch', ' Bilibili ', 'twitch', 'huajiao', 'unknown-platform', 'missevan']), [
        'twitch',
        'bilibili',
        'missevan',
      ]);
    });
  });

  group('issue #18 scheme-less links', () {
    test('the actual Douyin adapter accepts the reported manual room URL', () async {
      final http = _FakeHttp((_) => throw StateError('a direct Douyin link needs no network'));
      final parser = LinkParser(SiteRegistry({'douyin': () => DouyinSite(http)}), http);
      expect(await parser.parse('live.douyin.com/123456'), const RoomLink('douyin', '123456'));
      expect(parser.containsSupportedLink('live.douyin.com/123456'), isTrue);
      expect(http.requests, isEmpty);
    });

    test('a scheme-less short link keeps the shared redirect budget', () async {
      final http = _FakeHttp((request) async => _redirect(302, 'https://live.bilibili.com/123', request));
      final parser = LinkParser(_registry(), http);
      expect(await parser.parse('b23.tv/abc'), const RoomLink('bilibili', '123'));
      expect(http.requests.single.url.toString(), 'https://b23.tv/abc');
    });

    test('normalizes room hosts and keeps signed spelling and share punctuation', () {
      expect(LinkParser.sharedHttpUrls('live.douyin.com/123456').toList(), ['https://live.douyin.com/123456']);
      expect(
        LinkParser.sharedHttpUrls('看看 live.bilibili.com/123?sign=a%2Fb。来吧').single,
        'https://live.bilibili.com/123?sign=a%2Fb',
      );
      expect(LinkParser.sharedHttpUrls('twitch.tv/name').single, 'https://twitch.tv/name');
      expect(LinkParser.sharedHttpUrls('user@live.bilibili.com/123'), isEmpty);
      expect(LinkParser.sharedHttpUrls('ftp://live.bilibili.com/123'), isEmpty);
      expect(LinkParser.sharedHttpUrls('javascript:live.bilibili.com/123'), isEmpty);
    });

    test('manual parsing and supported-link detection agree without network', () async {
      final http = _FakeHttp((_) => throw StateError('direct room links must not make requests'));
      final parser = LinkParser(_registry(), http);
      expect(parser.containsSupportedLink('live.bilibili.com/123'), isTrue);
      expect(await parser.parse('live.bilibili.com/123'), const RoomLink('bilibili', '123'));
      expect(await parser.parse('twitch.tv/name'), const RoomLink('twitch', 'name'));
      expect(parser.containsSupportedLink('unsupported.example/123'), isFalse);
      expect(http.requests, isEmpty);
    });
  });

  group('shared links', () {
    test('trailing punctuation is dropped; signed spelling is kept', () {
      expect(LinkParser.sharedHttpUrls('打开 https://live.bilibili.com/123。快来！').toList(), [
        'https://live.bilibili.com/123',
      ]);
      expect(LinkParser.sharedHttpUrls('www.twitch.tv/abc,').toList(), ['https://www.twitch.tv/abc']);
      expect(LinkParser.sharedHttpUrls('https://cdn.test/a?sig=a%2Fb').toList(), ['https://cdn.test/a?sig=a%2Fb']);
    });

    test('shares lose the prose glued to the link', () {
      expect(LinkParser.sharedHttpUrls('https://example.com/a/Ab1复制本条信息，打开应用').toList(), [
        'https://example.com/a/Ab1复制本条信息',
      ]);
      expect(LinkParser.sharedHttpUrls('https://example.com/l/show/1022:23，快看...').toList(), [
        'https://example.com/l/show/1022:23',
      ]);
    });

    group('share texts (3.x cases)', () {
      const watch = 'https://example.com/l/show/1022:2321325000000000000000';
      test('prose is separated without cutting the id colon; escaped spelling is kept', () {
        expect(LinkParser.sharedHttpUrls('直播：$watch。打开应用观看').single, watch);
        const escaped = '$watch?token=abc123&next=%EF%BC%8C%3A#part';
        expect(LinkParser.sharedHttpUrls('分享 $escaped。打开应用观看').single, escaped);
        expect(LinkParser.sharedHttpUrls('https://example.com/m/abc123?q=%EF%BC%8C，复制').toList(), [
          'https://example.com/m/abc123?q=%EF%BC%8C',
        ]);
      });

      for (final url in [
        watch,
        watch.replaceFirst('https://example.com', 'HTTPS://WWW.EXAMPLE.COM'),
        watch.replaceFirst('https://example.com', 'http://example.com:80'),
        'https://example.com/l/show/1042152:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      ]) {
        test('trailing prose and punctuation leave the exact link: $url', () {
          for (final punctuation in ['。打开应用观看', '，复制本条信息', ')', '.']) {
            expect(LinkParser.sharedHttpUrls('分享 $url$punctuation').single, url, reason: punctuation);
          }
        });
      }
    });

    test('other schemes, user info and undecodable escapes are skipped', () {
      expect(
        LinkParser.sharedHttpUrls(
          'ftp://www.example.com/1 https://u:p@live.bilibili.com/1 https://x.test/%FF mailto:a@b.c',
        ).toList(),
        isEmpty,
      );
    });
  });

  group('parse', () {
    late _FakeHttp http;
    late LinkParser parser;

    void serve(Future<LiveResponse> Function(LiveRequest request) handler) {
      http = _FakeHttp(handler);
      parser = LinkParser(_registry(), http);
    }

    setUp(() => serve((_) async => throw StateError('unexpected request')));

    for (final status in [301, 302, 303, 307, 308]) {
      test('a short link resolves HTTP $status without fetching the final room', () async {
        serve((request) async => _redirect(status, 'https://live.bilibili.com/123', request));
        expect(await parser.parse('https://b23.tv/fixture'), const RoomLink('bilibili', '123'));
        expect(http.requests, hasLength(1));
        expect(http.requests.single.followRedirects, isFalse);
      });
    }

    test('a relative Location resolves against the current short link', () async {
      serve(
        (request) async => request.url.path == '/first'
            ? _redirect(302, '/second', request)
            : _redirect(302, 'https://live.bilibili.com/123', request),
      );
      expect(await parser.parse('https://b23.tv/first'), const RoomLink('bilibili', '123'));
      expect(http.requests.map((request) => request.url.path), ['/first', '/second']);
    });

    test('a self redirect stops before fetching the same URL twice; fragments do not reset it', () async {
      serve((request) async => _redirect(302, request.url.toString(), request));
      expect(await parser.parse('https://b23.tv/loop'), isNull);
      expect(http.requests, hasLength(1));
      var index = 0;
      serve((request) async => _redirect(302, 'https://b23.tv/fixture#${++index}', request));
      expect(await parser.parse('https://b23.tv/fixture'), isNull);
      expect(http.requests, hasLength(1));
    });

    test('different redirect URLs share a finite request budget', () async {
      var index = 0;
      serve((request) async => _redirect(302, 'https://b23.tv/next${++index}', request));
      expect(await parser.parse('https://b23.tv/first'), isNull);
      expect(http.requests.length, lessThanOrEqualTo(ShortLinkSession.maxRequests));
    });

    test('a failed short link does not hide a later direct room', () async {
      serve((_) async => throw const TransportFailure('links', TransportReason.connect));
      expect(
        await parser.parse('https://b23.tv/fail https://www.twitch.tv/fixture'),
        const RoomLink('twitch', 'fixture'),
      );
      serve((request) async => LiveResponse(status: 503, bytes: const [], url: request.url));
      expect(
        await parser.parse('https://b23.tv/fail https://www.twitch.tv/fixture'),
        const RoomLink('twitch', 'fixture'),
      );
    });

    test('direct links and deep links make no requests', () async {
      expect(await parser.parse('https://live.bilibili.com/123'), const RoomLink('bilibili', '123'));
      expect(
        await parser.parse('appdiscover://live_audience?room_id=77 https://live.bilibili.com/1'),
        const RoomLink('youtube', '77'),
        reason: 'deep links come first',
      );
      expect(http.requests, isEmpty);
    });

    for (final location in [
      'ftp://www.example.com/123',
      'https://user@live.bilibili.com/123',
      'https://example.org/123',
      'https://[broken',
      '',
    ]) {
      test('an invalid or unrelated Location leads nowhere: "$location"', () async {
        serve((request) async => _redirect(302, location, request));
        expect(await parser.parse('https://b23.tv/fixture'), isNull);
        expect(http.requests, hasLength(1));
      });
    }

    test('duplicate Location headers and non-redirect statuses are ignored', () async {
      serve(
        (request) async => LiveResponse(
          status: 302,
          bytes: const [],
          url: request.url,
          headers: const {
            'location': ['https://live.bilibili.com/123', 'https://live.bilibili.com/456'],
          },
        ),
      );
      expect(await parser.parse('https://b23.tv/fixture'), isNull);
      for (final status in [200, 204, 304]) {
        serve((request) async => _redirect(status, 'https://live.bilibili.com/123', request));
        expect(await parser.parse('https://b23.tv/fixture'), isNull, reason: '$status');
      }
    });

    test('a timed-out parse cancels its requests and starts no more', () async {
      final started = Completer<void>();
      serve((request) async {
        started.complete();
        await request.cancel!.whenCancelled;
        throw const TransportFailure('links', TransportReason.cancelled);
      });
      final result = parser.parse('https://b23.tv/slow', timeout: const Duration(milliseconds: 50));
      await started.future;
      expect(await result, isNull);
      expect(http.requests.single.cancel!.isCancelled, isTrue);
    });

    test('caller cancellation ends the parse; a cancelled caller makes no request', () async {
      final started = Completer<void>();
      serve((request) async {
        started.complete();
        await request.cancel!.whenCancelled;
        throw const TransportFailure('links', TransportReason.cancelled);
      });
      final cancel = CancelToken();
      final result = parser.parse('https://b23.tv/slow', cancel: cancel);
      await started.future;
      cancel.cancel();
      expect(await result, isNull);
      expect(http.requests.single.cancel!.isCancelled, isTrue);
      expect(await parser.parse('https://b23.tv/x', cancel: cancel), isNull);
      expect(http.requests, hasLength(1));
    });

    test('containsSupportedLink knows rooms and short links without requests', () {
      expect(parser.containsSupportedLink('看 https://live.bilibili.com/1'), isTrue);
      expect(parser.containsSupportedLink('https://b23.tv/x'), isTrue);
      expect(parser.containsSupportedLink('appdiscover://live_audience?room_id=1'), isTrue);
      expect(parser.containsSupportedLink('https://www.twitch.tv/search'), isFalse, reason: 'reserved page');
      expect(parser.containsSupportedLink('https://example.com/1'), isFalse, reason: 'no link ability');
      expect(http.requests, isEmpty);
    });
  });

  test('a short-link session reads bodies only when asked and stops after close', () async {
    final http = _FakeHttp(
      (request) async => LiveResponse(status: 200, bytes: utf8.encode('{"a":1}'), url: request.url),
    );
    final session = ShortLinkSession(http, timeout: const Duration(seconds: 1));
    expect((await session.get(Uri.parse('https://x.test/a')))!.bytes, isEmpty);
    expect((await session.get(Uri.parse('https://x.test/b'), readBody: true))!.json, {'a': 1});
    session.close();
    expect(await session.get(Uri.parse('https://x.test/c')), isNull);
    expect(http.requests, hasLength(2));
  });

  test('a short-link session sends a signed POST under its own rules and budget', () async {
    final http = _FakeHttp((request) async {
      final status = request.url.path == '/gone' ? 404 : 200;
      return LiveResponse(status: status, bytes: utf8.encode('{"a":1}'), url: request.url);
    });
    final session = ShortLinkSession(http, timeout: const Duration(seconds: 3));
    final own = CancelToken();
    final post = LiveRequest.form(
      site: 'youtube',
      url: Uri.parse('https://x.test/api#frag'),
      fields: const {'videoid': '1'},
      headers: const {'x-sign': 'abc'},
      cancel: own,
    );
    expect((await session.send(post))!.json, {'a': 1}, reason: 'the body is read');
    final sent = http.requests.single;
    expect((sent.method, sent.url.toString(), sent.site), ('POST', 'https://x.test/api', 'links'));
    expect((sent.followRedirects, sent.timeout), (false, const Duration(seconds: 3)));
    expect(sent.headers['x-sign'], 'abc');
    expect(utf8.decode(sent.body!), 'videoid=1');
    expect(identical(sent.cancel, own), isFalse, reason: "the session's cancellation");
    expect(await session.send(post), isNull, reason: 'the same method and URL once');
    expect(await session.get(Uri.parse('https://x.test/api')), isNotNull, reason: 'a GET of it is another request');
    expect(await session.send(LiveRequest(site: 'x', url: Uri.parse('https://x.test/gone'), method: 'POST')), isNull);
    expect(session.requestCount, 3);
    session.close();
    expect(await session.send(LiveRequest(site: 'x', url: Uri.parse('https://x.test/other'), method: 'POST')), isNull);
    expect(http.requests, hasLength(3));
  });
}
