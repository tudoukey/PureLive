// Pictures named by the platforms for codes in chat texts (M13.16):
// Bilibili's stickers and `emots`. YouTube's channel emoji are in
// sites/youtube_test.dart (S07).
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:test/test.dart';

LiveMessage _bilibili(List<Object?> meta, String text) {
  final notice = {
    'cmd': 'DANMU_MSG',
    'info': [
      meta,
      text,
      [1, 'viewer'],
    ],
  };
  final items = BilibiliDanmakuProtocol.decode(
    BilibiliDanmakuProtocol.packet(BilibiliDanmakuProtocol.opNotice, jsonEncode(notice)),
  ).items;
  return items.whereType<BilibiliDanmakuMessage>().single.message;
}

void main() {
  test('Bilibili: a sticker is its whole text; inline codes from emots; http hdslb made https', () {
    final sticker = _bilibili([
      0, 1, 25, 16777215, 1790520023470, 1, 0, 'n1', 0, 0, 0, '', 1, //
      {
        'bulge_display': 1,
        'emoticon_unique': 'room_5050_123382',
        'url': 'http://i0.hdslb.com/bfs/live/f5c5e94344eaf7189621353701d4c8792b722bb7.png',
      },
    ], '流口水');
    expect(sticker.emotes, const [
      LiveEmote(code: '流口水', url: 'https://i0.hdslb.com/bfs/live/f5c5e94344eaf7189621353701d4c8792b722bb7.png'),
    ]);

    final inline = _bilibili([
      0, 1, 25, 16777215, 1790520023470, 2, 0, 'n2', 0, 0, 0, '', 0, '{}', '{}', //
      {
        'extra': jsonEncode({
          'emots': {
            '[dog]': {'url': 'http://i0.hdslb.com/bfs/live/dog.png'},
            '[妙]': {'url': 'https://i0.hdslb.com/bfs/live/miao.png'},
            '[absent]': {'url': 'https://i0.hdslb.com/bfs/live/x.png'},
          },
        }),
      },
    ], '[dog][dog] 好[妙]');
    expect(inline.emotes, const [
      LiveEmote(code: '[dog]', url: 'https://i0.hdslb.com/bfs/live/dog.png'),
      LiveEmote(code: '[妙]', url: 'https://i0.hdslb.com/bfs/live/miao.png'),
    ]);
    expect(_bilibili([0, 1, 25, 0, 1790520023470, 3], 'plain').emotes, isEmpty);
  });

  test('the runtime keeps the pictures when it cleans a text', () {
    const emote = LiveEmote(code: '[笑哭]', url: 'https://example.com/emotion/xk.png');
    final cleaned = cleanDanmakuText(
      const LiveMessage(
        type: LiveMessageType.chat,
        userName: 'a',
        message: '￼[笑哭]',
        color: LiveMessageColor.white,
        emotes: [emote],
      ),
    );
    expect((cleaned.message, cleaned.emotes), ('[笑哭]', const [emote]));
  });

  test('the runtime keeps the source room, name colour and badges when it cleans a text (B-14, B-16)', () {
    const badge = LiveBadge(url: 'https://example.com/b.png', id: 'vip');
    const medal = LiveFanBadgeColors(start: LiveMessageColor(1, 2, 3), end: LiveMessageColor(4, 5, 6));
    final cleaned = cleanDanmakuText(
      const LiveMessage(
        type: LiveMessageType.chat,
        userName: '￼a',
        message: 'hi',
        color: LiveMessageColor.white,
        sourceRoomId: '5138284',
        nameColor: LiveMessageColor(1, 2, 3),
        badges: [badge],
        fansColors: medal,
      ),
    );
    expect(cleaned.userName, 'a');
    expect((cleaned.sourceRoomId, cleaned.isFromOtherRoom), ('5138284', true));
    expect(cleaned.nameColor, const LiveMessageColor(1, 2, 3));
    expect(cleaned.badges, const [badge]);
    expect(cleaned.fansColors, same(medal));
  });
}
