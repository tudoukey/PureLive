import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/hongguo_gateway.dart';
import 'package:swipe_world/features/hongguo/hongguo_page.dart';
import 'package:swipe_world/shared/navigation/home_menu_button.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

void main() {
  testWidgets('discover shows gateway series', (tester) async {
    final client = HongguoGatewayClient(
      endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
      transport: (method, uri, headers, body) async {
        expect(uri.path, '/api/hg/discover');
        return (
          status: 200,
          body: jsonEncode({
            'items': [
              {
                'id': 's1',
                'title': '测试短剧',
                'coverUrl': '',
                'score': '9.1',
                'displayStatus': '全80集',
                'episodeCount': 80,
              },
            ],
            'hasMore': false,
          }),
        );
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hongguoGatewayProvider.overrideWithValue(client)],
        child: const MaterialApp(home: HongguoPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('测试短剧'), findsOneWidget);
    expect(find.text('9.1 · 全80集'), findsOneWidget);
  });

  test('home actions hide the Android-only gateways off Android', () {
    expect(homeActions(multiView: true, android: true), HomeAction.values);
    expect(homeActions(multiView: false, android: true), [
      HomeAction.search,
      HomeAction.history,
      HomeAction.openLink,
      HomeAction.douyinFeed,
      HomeAction.hongguo,
      HomeAction.bilibili,
      HomeAction.tiktok,
      HomeAction.youtube,
      HomeAction.renren,
      HomeAction.tvbox,
      HomeAction.dongpian,
      HomeAction.fanqie,
    ]);
    expect(homeActions(multiView: true, android: false), [
      HomeAction.search,
      HomeAction.history,
      HomeAction.openLink,
      HomeAction.multiview,
    ]);
    expect(homeActions(multiView: false, android: false), [HomeAction.search, HomeAction.history, HomeAction.openLink]);
  });
}
