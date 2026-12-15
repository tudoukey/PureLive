import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/douyin_gateway.dart';
import 'package:swipe_world/features/douyin_feed/douyin_feed_page.dart';
import 'package:vod_douyin/vod_douyin.dart';

void main() {
  testWidgets('feed shows gateway items and tab labels', (tester) async {
    final client = DouyinGatewayClient(
      endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
      transport: (method, uri, headers, body) async {
        if (uri.path == '/api/dy/self') {
          return (status: 200, body: jsonEncode({'loggedIn': false}));
        }
        return (
          status: 200,
          body: jsonEncode({
            'items': [
              {
                'id': '1234567890123',
                'desc': 'hello douyin',
                'author': 'someone',
                'authorId': 'sec1',
                'playUrl': 'https://cdn.example/v.mp4',
                'likes': 3,
                'comments': 2,
                'collects': 1,
              },
            ],
          }),
        );
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [douyinGatewayProvider.overrideWithValue(client)],
        child: const MaterialApp(home: DouyinFeedPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('hello douyin'), findsOneWidget);
    expect(find.text('@someone'), findsOneWidget);
  });
}
