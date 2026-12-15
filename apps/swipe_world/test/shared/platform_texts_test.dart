// Z05.2: the words the adapters write in Chinese, in the interface language.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/rooms/platform_texts.dart';

import '../support.dart';

Map<String, Object?> _read(String code) =>
    jsonDecode(File('assets/translations/$code.json').readAsStringSync()) as Map<String, Object?>;

final _cjk = RegExp('[\u3400-\u9fff\uff01-\uff5e]');

/// Every table as (where, Chinese text, key).
List<(String, String, String)> get _entries => [
  for (final MapEntry(:key, :value) in platformLineKeys.entries) ('line', key, value),
  for (final MapEntry(key: platform, value: table) in platformAreaKeys.entries)
    for (final MapEntry(:key, :value) in table.entries) ('area of $platform', key, value),
  for (final MapEntry(:key, :value) in qualityNameKeys.entries) ('quality', key, value),
];

void main() {
  test("every key is in both files, its Chinese text is the adapter's and its English is English", () {
    final zh = _read('zh');
    final en = _read('en');
    for (final (where, text, key) in _entries) {
      expect(zh[key], text, reason: '$where: zh $key');
      expect(en[key], isA<String>(), reason: '$where: en $key');
      expect(_cjk.hasMatch('${en[key]}'), isFalse, reason: '$where: en $key is not English');
    }
    // One key per text, one text per key.
    final keys = [for (final (_, _, key) in _entries) key];
    expect(keys.toSet(), hasLength(keys.length));
  });

  test("the tables cover the adapters' tables of words", () {
    final lines = platformLineKeys.keys.toSet();
    final qualities = qualityNameKeys.keys.toSet();
    Iterable<String> chinese(Iterable<String?> texts) => texts.whereType<String>().where(_cjk.hasMatch);
    expect(lines, containsAll(MissevanDanmakuProtocol.pkLines.values.toSet()));
    expect(lines, containsAll(MissevanDanmakuProtocol.pkResults.values));
    expect(lines, containsAll(chinese(MissevanDanmakuProtocol.globalPkLines.values)));
    expect(lines, containsAll(MissevanDanmakuProtocol.globalPkResults.values));
    expect(platformAreaKeys, isEmpty);
    expect(qualities, containsAll(chinese([YouTubeApi.dashAutoLabel, YouTubeApi.hlsAutoLabel])));
  });

  test('English shows what the adapters wrote in English, the rest as it is; Chinese is unchanged', () async {
    const own = '主播公告：今晚八点开播';
    const notice = '${YouTubeApi.chatNotice}\n$own';
    await loadStrings(AppLanguage.en);
    final en = _read('en');
    expect(platformNotice(notice), '${en['youtube_chat_notice']}\n$own');
    expect(platformNotice(own), own);
    expect(platformAreaName(SiteIds.douyin, '舞蹈'), '舞蹈');
    expect(platformQualityName('原画'), en['quality_name_original']);
    expect(roomAreaShown(SiteIds.douyin, ' 舞蹈 '), '舞蹈');
    expect(roomAreaShown(SiteIds.douyin, null), '');
    expect(platformQualityName('原画 · FLV'), '${en['quality_name_original']} · FLV');
    expect(platformQualityName('蓝光4M'), '蓝光4M');

    await loadStrings();
    expect(platformNotice(notice), notice);
    const unconfirmed = LivePlayQuality(quality: '原画', gateway: true, isPlaybackUnconfirmed: true);
    expect(platformQualityLabel(unconfirmed), '原画 · 尝试免登录?', reason: 'the mark is added once, by this label');
    for (final (where, text, _) in _entries) {
      final shown = switch (where) {
        'line' => platformNotice(text),
        'quality' => platformQualityName(text),
        _ => platformAreaName(where.substring('area of '.length), text),
      };
      expect(shown, text, reason: where);
    }
  });
}
