import 'dart:convert';

import 'package:live_danmaku/live_danmaku.dart';
import 'package:test/test.dart';

// Entries in the shapes of 3.x's bundled lists (assets/emo/json).
const _bilibili = {
  '[dog]': {'emoji': '[dog]', 'url': 'http://i0.hdslb.com/bfs/live/dog.png', 'local_file': 'dog.png'},
  '[花]': {'emoji': '', 'url': 'http://i0.hdslb.com/bfs/live/flower.png', 'local_file': 'flower.png'},
};

const List<Map<String, Object>> _douyin = [
  {
    'display_name': '[微笑]',
    'emoji_url': {
      'url_list': ['https://p3.douyinpic.com/weixiao', 'https://p9.douyinpic.com/weixiao'],
    },
    'local_file': 'weixiao.png',
  },
  {'display_name': '[无图]', 'local_file': ''},
];

void main() {
  test('Bilibili: the emoji field, or the entry key when it is empty', () {
    final emojis = DanmakuEmoji.parseList(jsonEncode(_bilibili), 'bilibili');
    expect(emojis.map((emoji) => emoji.primaryKey), ['[dog]', '[花]']);
    expect(emojis.first.text, '[dog]');
    expect(emojis.first.url, 'http://i0.hdslb.com/bfs/live/dog.png');
    expect(emojis.first.localFile, 'dog.png');
    expect(emojis.first.secondaryKey, isNull);
  });

  test('Douyin: display name and the first image address', () {
    final emojis = DanmakuEmoji.parseList(jsonEncode(_douyin), 'douyin');
    expect(emojis.first.primaryKey, '[微笑]');
    expect(emojis.first.url, 'https://p3.douyinpic.com/weixiao');
    expect(emojis.last.url, '');
    expect(emojis.last.localFile, '');
  });

  test('an unknown platform gives empty emoticons, so nothing is registered', () {
    final emojis = DanmakuEmoji.parseList(jsonEncode(_bilibili), 'unknown-platform');
    expect(emojis, hasLength(2));
    expect(emojis.every((emoji) => emoji.keys.isEmpty && emoji.localFile.isEmpty), isTrue);
    expect(danmakuEmojiAssets('unknown-platform', emojis), isEmpty);
  });

  test('entries that are not objects are skipped; other JSON gives nothing', () {
    expect(
      DanmakuEmoji.parseList(
        '[1, "x", {"emoji": "[a]", "url": "https://example.com/a.png", "local_file": "a.png"}]',
        'bilibili',
      ),
      hasLength(1),
    );
    expect(DanmakuEmoji.parseList('{"a": 1}', 'bilibili'), isEmpty);
    expect(DanmakuEmoji.parseList('"text"', 'bilibili'), isEmpty);
    expect(() => DanmakuEmoji.parseList('{', 'bilibili'), throwsFormatException);
  });

  test('atlas entries: bundled images only, grouped by image in order of first use', () {
    const emojis = [
      DanmakuEmoji(primaryKey: '[a]', text: '[a]', url: '', localFile: 'x.png'),
      DanmakuEmoji(primaryKey: '[b]', text: '[b]', url: '', localFile: 'y.png'),
      DanmakuEmoji(primaryKey: '[c]', text: '[c]', url: '', localFile: 'x.png', secondaryKey: '/{c'),
      DanmakuEmoji(primaryKey: '[d]', text: '[d]', url: '', localFile: ''),
    ];
    final assets = danmakuEmojiAssets('bilibili', emojis);
    expect(assets.map((asset) => asset.keys), [
      ['[a]'],
      ['[c]', '/{c'],
      ['[b]'],
    ]);
    expect(assets.map((asset) => asset.id), ['x.png', 'x.png', 'y.png']);
    expect(assets.first.asset, 'assets/emo/images/bilibili/x.png');
    expect(danmakuEmojiListAsset('bilibili'), 'assets/emo/json/bilibili.json');
  });
}
