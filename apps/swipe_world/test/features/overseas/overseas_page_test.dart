import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/overseas_gateway.dart';
import 'package:swipe_world/features/tiktok/tiktok_page.dart';
import 'package:swipe_world/features/youtube/youtube_page.dart';
import 'package:swipe_world/shared/navigation/home_menu_button.dart';

final class _Http implements LiveHttp {
  @override
  Future<LiveResponse> send(LiveRequest r) async => LiveResponse(
    status: 200,
    url: r.url,
    bytes: utf8.encode(
      jsonEncode({
        'contents': [
          {
            'videoRenderer': {
              'videoId': 'abcdefghijk',
              'title': {
                'runs': [
                  {'text': 'Home Video'},
                ],
              },
              'ownerText': {
                'runs': [
                  {'text': 'Channel'},
                ],
              },
              'lengthText': {'simpleText': '1:30'},
              'viewCountText': {'simpleText': '2K views'},
            },
          },
        ],
      }),
    ),
  );
  @override
  Future<LiveStreamedResponse> open(LiveRequest r) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  testWidgets('youtube home shows anonymous feed videos', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [youtubeVodProvider.overrideWithValue(YouTubeVodClient(_Http()))],
        child: const MaterialApp(home: YouTubePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Home Video'), findsOneWidget);
    expect(find.text('Channel · 2K views'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('tiktok seeded feed shows author and caption', (tester) async {
    const video = TtVideo(
      id: '1234567890123456789',
      username: 'author',
      title: 'Clip caption',
      author: 'Author',
      likes: 1500,
      comments: 3,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tiktokVodProvider.overrideWithValue(
            TikTokVodClient(
              http: _Http(),
              guest: ({required site, required page, required capture, required script, cancel}) async => {
                'kind': 'ok',
                'items': const <Object?>[],
                'hasMore': false,
              },
            ),
          ),
        ],
        child: const MaterialApp(home: TikTokPage(initial: [video])),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('@author'), findsOneWidget);
    expect(find.text('Clip caption'), findsOneWidget);
    expect(find.text('1.5K'), findsOneWidget);
  });

  test('home actions hide tiktok/youtube off Android', () {
    expect(homeActions(multiView: false, android: true), containsAll([HomeAction.tiktok, HomeAction.youtube]));
    expect(homeActions(multiView: true, android: false), isNot(contains(HomeAction.tiktok)));
    expect(homeActions(multiView: true, android: false), isNot(contains(HomeAction.youtube)));
  });
}
