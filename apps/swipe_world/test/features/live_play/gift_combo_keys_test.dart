// D07.6 stage 1 (docs/D-弹幕/D07-礼物和付费消息/D07.6-已有样本的平台补礼物): the platforms'
// combo keys (Missevan `combo`) through
// the real adapters and the recorded frames, as the app shows them: D07.1
// makes one line of a combo, and the A08.11 gift line shows its count and
// value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:swipe_world/features/live_play/danmaku/gift_line.dart';

import 'platform_gift_support.dart';

const String _fixtures = '../../fixtures';

List<Map<String, Object?>> _lines(String path) => [
  for (final line in File('$_fixtures/$path/frames.jsonl').readAsLinesSync())
    if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
];

/// Missevan S09-events: the gifts of the frames at [indexes].
List<LiveMessage> _missevan(List<int> indexes) {
  final frames = _lines('missevan/danmaku/S09-events');
  return [
    for (final index in indexes)
      ...MissevanDanmakuProtocol.decode(
        base64Decode(frames[index]['b64']! as String),
        roomId: frames[index]['room']! as String,
        uuid: 'u',
      ).messages,
  ];
}

void main() {
  useGiftLineTests();

  testWidgets("Missevan: the two sends of 幻彩礼炮's combo are one line ×2 with its picture", (tester) async {
    final gifts = _missevan([16, 17]);
    expect(gifts.map((gift) => gift.messageId), ['6abd2807a625be764d218212', ''], reason: 'the second has no oid');
    final lines = combinedGiftLines(gifts);
    final line = lines.single.message!;
    expect(line.gift!.comboKey, '6abd2807a625be764d218212');
    await pumpGiftLine(tester, line, room: const GiftLineRoom(platform: SiteIds.missevan));
    expect(giftLineCount(tester), '×2');
    expect(giftLinePicture(tester), 'https://static.maoercdn.com/live/gifts/icons/30087.png');
    expect(giftLineValue(tester), isNull, reason: 'price 0: free');
    // 书写星辰 (28 diamonds) is its own line with its value.
    await pumpGiftLine(tester, _missevan([18]).single);
    expect(giftLineValue(tester), '28 钻石');
  });
}
