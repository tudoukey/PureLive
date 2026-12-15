import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/dongpian/dongpian_page.dart';
import 'package:swipe_world/features/renren/renren_page.dart';
import 'package:swipe_world/features/tvbox/tvbox_page.dart';
import 'package:swipe_world/shared/navigation/home_menu_button.dart';
import 'package:vod_dongpian/vod_dongpian.dart';
import 'package:vod_renren/vod_renren.dart' hide RenrenPage;
import 'package:vod_tvbox/vod_tvbox.dart';

import '../../support.dart';

typedef _Result = ({int status, Map<String, String> headers, String body, Uri finalUri});

_Result _ok(Object? json, Uri uri) =>
    (status: 200, headers: const {}, body: json is String ? json : jsonEncode(json), finalUri: uri);

void main() {
  late LiveStore store;
  setUp(() async => store = await LiveStore.memory(cipher: FakeCipher()));
  tearDown(() => store.close());

  testWidgets('renren discover shows home section dramas', (tester) async {
    final client = RenrenClient(
      apiBase: 'http://127.0.0.1:9',
      deviceId: 'DEVICE-1',
      transport: (method, uri, headers, body) async {
        if (uri.path == '/m-station/app/category') {
          return _ok({
            'code': '0000',
            'data': [
              {'id': 1, 'name': '首页', 'target': 'CHANNEL_INDEX'},
            ],
          }, uri);
        }
        expect(uri.path, '/m-station/app/page');
        return _ok({
          'code': '0000',
          'data': {
            'isEnd': true,
            'sections': [
              {
                'id': 's1',
                'name': '热门推荐',
                'sectionContents': [
                  {'dramaId': 'd1', 'title': '测试人人剧', 'score': '9.0', 'playStatus': '更新至3集'},
                ],
              },
            ],
          },
        }, uri);
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storeProvider.overrideWithValue(store), renrenClientProvider.overrideWithValue(client)],
        child: const MaterialApp(home: RenrenPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('热门推荐'), findsOneWidget);
    expect(find.text('测试人人剧'), findsOneWidget);
    expect(find.text('9.0 · 更新至3集'), findsOneWidget);
  });

  testWidgets('dongpian discover shows home feed cards', (tester) async {
    final client = DongpianClient(
      transport: (method, uri, headers, body) async {
        expect(uri.path, '/v1/feed/home');
        return _ok({
          'sections': [
            {
              'id': 's1',
              'title': '热门推荐',
              'cards': [
                {'variant_id': 'v1', 'title': '测试懂片', 'year': 2026, 'score': 8.25, 'remarks': '更新至2集'},
              ],
            },
          ],
          'has_more': false,
        }, uri);
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storeProvider.overrideWithValue(store), dongpianClientProvider.overrideWithValue(client)],
        child: const MaterialApp(home: DongpianPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('热门推荐'), findsOneWidget);
    expect(find.text('测试懂片'), findsOneWidget);
  });

  testWidgets('tvbox pasted config loads sites, marks type3 unavailable, browses home', (tester) async {
    final client = TvBoxClient(
      transport: (method, uri, headers, body) async {
        expect(uri.host, 'cms.example.com');
        return _ok({
          'code': 1,
          'page': '1',
          'pagecount': 1,
          'total': 1,
          'class': [
            {'type_id': 1, 'type_name': '电影'},
          ],
          'list': [
            {'vod_id': 42, 'vod_name': '测试TVBox剧', 'vod_pic': '', 'vod_remarks': 'HD', 'vod_year': 2026},
          ],
        }, uri);
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storeProvider.overrideWithValue(store), tvboxClientProvider.overrideWithValue(client)],
        child: const MaterialApp(home: TvBoxPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // No config yet: the empty state offers the config page (i18n keys
    // show untranslated in tests).
    expect(find.text('tvbox_no_config'), findsOneWidget);
    await tester.tap(find.text('tvbox_config').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final configJson = jsonEncode({
      'sites': [
        {'key': 'cms', 'name': 'CMS站', 'type': 1, 'api': 'https://cms.example.com/api'},
        {'key': 'jar', 'name': '爬虫站', 'type': 3, 'api': 'csp_Test', 'jar': 'https://example.com/spider.jar'},
      ],
    });
    await tester.enterText(find.byType(TextField).last, configJson);
    await tester.tap(find.text('tvbox_load').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('测试TVBox剧'), findsOneWidget);
    // Site picker lists the type-3 site as unavailable.
    await tester.tap(find.text('CMS站'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('爬虫站'), findsOneWidget);
    expect(find.textContaining('tvbox_site_unsupported'), findsOneWidget);
  });

  test('home actions hide renren/tvbox/dongpian off Android', () {
    expect(
      homeActions(multiView: false, android: true),
      containsAll([HomeAction.renren, HomeAction.tvbox, HomeAction.dongpian]),
    );
    final offAndroid = homeActions(multiView: true, android: false);
    expect(offAndroid, isNot(contains(HomeAction.renren)));
    expect(offAndroid, isNot(contains(HomeAction.tvbox)));
    expect(offAndroid, isNot(contains(HomeAction.dongpian)));
  });
}
