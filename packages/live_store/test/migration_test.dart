import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('identity migration moves per-broadcast follows to the streamer', () async {
    final store = await memoryStore();
    await store.follows.replaceAll([
      LiveRoom(platform: 'unknown-platform', roomId: '9', nick: 'U', notice: 'old'),
      LiveRoom(platform: 'douyin', roomId: '7400000000000000001', nick: 'D'),
      LiveRoom(platform: 'douyin', roomId: '123456', nick: 'already web_rid'),
      LiveRoom(platform: 'youtube', roomId: 'dQw4w9WgXcQ', nick: 'Y'),
    ]);
    final tag = await store.tags.add('x');
    await store.tags.setTagsOf(LiveRoom(platform: 'unknown-platform', roomId: '9'), [tag!.id]);
    final asked = <String>[];
    final moved = await IdentityMigration.run(store, (room) async {
      asked.add(room.identityKey);
      return switch (room.platform) {
        'douyin' => LiveRoom(platform: 'douyin', roomId: '123456'),
        'youtube' => LiveRoom(
          platform: 'youtube',
          roomId: 'UC1234567890123456789012',
          link: 'https://www.youtube.com/channel/UC1234567890123456789012',
        ),
        _ => null,
      };
    });
    expect(moved, 2);
    expect(asked, ['douyin:7400000000000000001', 'youtube:dQw4w9WgXcQ']);
    final follows = await store.follows.all();
    expect(
      [for (final r in follows) r.identityKey],
      ['unknown-platform:9', 'douyin:123456', 'youtube:UC1234567890123456789012'],
    );
    expect(follows.first.nick, 'U', reason: 'an unknown platform is kept as it is');
    expect(follows[1].nick, 'D', reason: 'the first of two joined follows keeps its place and data');
    expect(await store.tags.tagsOf(follows.first), [tag.id]);
    await store.close();
  });

  test('quality ids map once per platform (Missevan, others unchanged)', () {
    expect(LegacyRules.qualityId('missevan', 'hls'), MissevanApi.qualityIdFromLegacy('hls'));
    expect(LegacyRules.qualityId('unknown-platform', 'high'), 'high');
    expect(LegacyRules.qualityId('bilibili', '10000'), '10000');
  });
}
