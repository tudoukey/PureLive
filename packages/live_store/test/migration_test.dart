import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

/// Writes `app_settings.hive` in [dir] the way 3.x did: hive_ce `Box.put`
/// of strings, numbers, booleans, `List<String>` and maps.
Future<String> writeV3Box(Directory dir, Map<String, Object?> values, {List<String> deleted = const []}) async {
  Hive.init(dir.path);
  final box = await Hive.openBox<dynamic>('app_settings');
  for (final entry in values.entries) {
    await box.put(entry.key, entry.value);
  }
  for (final key in deleted) {
    await box.delete(key);
  }
  await box.close();
  await Hive.close();
  return p.join(dir.path, 'app_settings.hive');
}

/// A platform cipher that opens nothing and cannot seal (an AndroidKeyStore
/// that fails on this device).
final class _BrokenSealCipher implements SecretCipher {
  const new();

  @override
  Future<Uint8List> seal(String ref, String plain) async => throw StateError('KeyStore unavailable');

  @override
  Future<String> open(String ref, Uint8List sealed) async => throw StateError('KeyStore unavailable');
}

void main() {
  late Directory temp;
  setUp(() async => temp = await Directory.systemTemp.createTemp('live_store_migration_'));
  tearDown(() => temp.delete(recursive: true));

  test('HiveBoxReader reads every 3.x value type, last write wins, deletions apply', () async {
    final path = await writeV3Box(
      temp,
      {
        'danmakuSpeed': 150.5,
        'danmakuFontWeight': 600,
        'hideDanmaku': true,
        'shieldList': ['广告', 'spam'],
        'room_to_tags_mapping_v1': {
          'bilibili:1': ['t1'],
        },
        'user_custom_tags_v5': [
          {'id': 't1', 'name': 'Games', 'description': '', 'order': 0},
        ],
        'gone': 'x',
        'themeMode': 'Light',
      },
      deleted: ['gone'],
    );
    final raw = HiveBoxReader.read(File(path).readAsBytesSync());
    expect(raw['danmakuSpeed'], 150.5);
    expect(raw['danmakuFontWeight'], 600);
    expect(raw['hideDanmaku'], isTrue);
    expect(raw['shieldList'], ['广告', 'spam']);
    expect((raw['room_to_tags_mapping_v1']! as Map)['bilibili:1'], ['t1']);
    expect(((raw['user_custom_tags_v5']! as List).single as Map)['name'], 'Games');
    expect(raw.containsKey('gone'), isFalse);
    expect(raw['themeMode'], 'Light');
  });

  test('a damaged tail keeps the frames before it (as Hive recovers)', () async {
    final path = await writeV3Box(temp, {'a': 'one', 'b': 'two'});
    final bytes = File(path).readAsBytesSync();
    final cut = bytes.sublist(0, bytes.length - 3);
    expect(HiveBoxReader.read(cut), {'a': 'one'});
  });

  group('3.x box import', () {
    late String box;
    setUp(() async {
      box = await writeV3Box(Directory(p.join(temp.path, 'HIVE_DB'))..createSync(), {
        // 2.1+ layout: a JSON string with `list`.
        'favoriteRooms': jsonEncode({
          'list': [
            v3Room('bilibili', '1', nick: 'A'),
            v3Room('twitch', 'Shroud', nick: 'shroud'),
            v3Room('twitch', 'shroud', title: 'later spelling'),
            v3Room('unknown-platform', '9', nick: 'F', notice: '远端聊天尚待接入。'),
            v3Room('bilibili', '0'),
            v3Room('huajiao', 'retired-but-kept'),
          ],
        }),
        // 2.0 layout: a list of JSON strings.
        'historyRooms': [jsonEncode(v3Room('youtube', '7', lastWatchedAt: 5)), jsonEncode(v3Room('youtube', '8'))],
        'favoriteAreas': jsonEncode({
          'list': [
            {'platform': 'bilibili', 'areaType': '1', 'typeName': '直播分类', 'areaId': '1001', 'areaName': 'X'},
          ],
        }),
        'user_custom_tags_v5': [
          {'id': 't1', 'name': 'Games', 'description': '', 'order': 1},
          {'id': 't0', 'name': 'Top', 'description': '', 'order': 0},
        ],
        'room_to_tags_mapping_v1': {
          'twitch:Shroud': ['t1'],
          '7': ['t0'],
        },
        'shieldList': [' 广告 ', '广告', 'AD', 'ad'],
        'blockedDanmakuUsers': ['bot'],
        'bilibiliCookie': 'SESSDATA=abc\n',
        'taobaoCookie': 'drop me',
        'webDavConfigs': jsonEncode({
          'list': [
            {'name': 'nas', 'address': 'https://nas/dav', 'username': 'u', 'password': 'pw'},
          ],
        }),
        'currentWebDavConfig': jsonEncode({
          'name': 'nas',
          'address': 'https://nas/dav',
          'username': 'u',
          'password': 'pw',
        }),
        'pipDanmaNoEmojiMode': true,
        'danmakuSpeed': 150.0,
        'autoRefreshInterval': 9999,
        'enableHighRefreshRate': true,
        'hotAreasList': ['Bilibili', 'unknown-platform', 'huajiao', 'bilibili'],
        'siteCatalogMigration': 19,
        'preferPlatform': 'UNKNOWN-PLATFORM',
        'audienceMetricMigration': 0,
        'realOnlinePlatforms': ['douyin'],
        'historyLimit': 0,
        'recorder_tasks': jsonEncode([
          {'platform': 'missevan', 'roomId': '1', 'selectedQualityId': 'flv'},
          {'platform': 'bilibili', 'roomId': '2', 'selectedQualityId': '10000'},
        ]),
        'localInteraction.coins': 900,
        'settingsUpgradeSchema': 4,
        'downloadDirectoryPath': '/storage/emulated/0/Download/SwipeWorld',
      });
    });

    test('reads follows, history, groups, blocks, accounts and settings, repaired', () async {
      final before = File(box).readAsBytesSync();
      final store = await memoryStore();
      final report = await LegacyMigration.importHiveFiles(store, [box]);
      expect(report.importedSources, 1);

      final follows = await store.follows.all();
      expect(
        [for (final r in follows) r.identityKey],
        ['bilibili:1', 'twitch:shroud', 'unknown-platform:9', 'huajiao:retired-but-kept'],
      );
      expect(follows[1].roomId, 'Shroud');
      expect(follows[1].title, 'later spelling');
      expect(follows[2].notice, '');
      expect([for (final r in await store.history.all()) r.roomId], ['7', '8']);
      expect((await store.followAreas.all()).single.areaId, '1001');

      expect([for (final t in await store.tags.all()) t.name], ['Top', 'Games']);
      expect(await store.tags.tagsOf(LiveRoom(platform: 'twitch', roomId: 'SHROUD')), ['t1']);
      expect(await store.tags.tagsOf(LiveRoom(platform: 'youtube', roomId: '7')), ['t0']);

      expect(await store.blockLists.list(BlockKind.keyword), ['广告', 'AD']);
      expect(await store.blockLists.list(BlockKind.user), ['bot']);
      expect(store.secrets.cookieFor('bilibili'), 'SESSDATA=abc');
      expect(store.secrets.cookieFor('taobao'), isNull);
      expect((await store.webdav.current())?.password, 'pw');

      final s = store.settings;
      expect(s.get(Settings.pipDanmakuNoEmojiMode), isTrue);
      expect(s.get(Settings.danmakuSpeed), 150);
      expect(s.get(Settings.autoRefreshInterval), 360);
      expect(s.get(Settings.refreshRateMode), 'balanced');
      expect(s.get(Settings.hotAreasList), ['bilibili', 'youtube']);
      expect(s.get(Settings.preferPlatform), 'bilibili');
      expect(s.get(Settings.realOnlinePlatforms), ['douyin', 'twitch']);
      expect(s.get(Settings.enableDanmakuTapInteraction), isTrue);
      expect(s.get(Settings.historyLimit), 0);
      expect(s.get(Settings.downloadDirectoryPath), '/storage/emulated/0/Download/SwipeWorld');
      expect(await store.meta.legacyKeys(), isNot(contains('downloadDirectoryPath')));

      final tasks = jsonDecode((await store.meta.legacyValue('recorder_tasks'))! as String) as List;
      expect(
        [for (final t in tasks) (t as Map)['selectedQualityId']],
        [MissevanApi.qualityIdFromLegacy('flv'), '10000'],
      );
      expect(MissevanApi.qualityIdFromLegacy('flv'), isNot('flv'));
      // U.2k registered the local interaction's keys: read like any setting.
      expect(s.get(Settings.localInteractionCoins), 900);
      expect(await store.meta.legacyKeys(), isNot(contains('localInteraction.coins')));
      expect(await store.meta.legacyKeys(), isNot(contains('settingsUpgradeSchema')));

      expect(File(box).readAsBytesSync(), before, reason: 'the 3.x file is only read');
      expect(File('${p.withoutExtension(box)}.lock').existsSync(), isFalse);
      await store.close();
    });

    test('a keystore that cannot encrypt: everything else is imported, the sign-ins are skipped once', () async {
      // Some Android devices' AndroidKeyStore fails (release fixes, item 2).
      final store = await LiveStore.memory(cipher: const _BrokenSealCipher());
      final report = await LegacyMigration.importHiveFiles(store, [box]);
      expect(report.importedSources, 1);
      expect(report.skippedSecrets, ['cookie/bilibili', 'webdav/nas']);
      expect(await store.follows.count(), 4);
      expect([for (final r in await store.history.all()) r.roomId], ['7', '8']);
      expect((await store.followAreas.all()).single.areaId, '1001');
      expect([for (final t in await store.tags.all()) t.name], ['Top', 'Games']);
      expect(await store.blockLists.list(BlockKind.user), ['bot']);
      expect(store.settings.get(Settings.danmakuSpeed), 150);
      final nas = await store.webdav.current();
      expect((nas?.address, nas?.username, nas?.password), ('https://nas/dav', 'u', ''));
      expect(store.secrets.cookieFor('bilibili'), isNull);
      expect(await store.meta.legacyValue('recorder_tasks'), isNotNull);
      final again = await LegacyMigration.importHiveFiles(store, [box]);
      expect((again.importedSources, again.alreadyImported), (0, 1), reason: 'recorded in the ledger');
      expect(again.skippedSecrets, isEmpty);
      await store.close();
    });

    test('a second run imports nothing twice; data already in the store wins', () async {
      final store = await memoryStore();
      await store.settings.set(Settings.danmakuSpeed, 99);
      await store.follows.add(LiveRoom(platform: 'bilibili', roomId: '1', nick: 'mine'));
      await LegacyMigration.importHiveFiles(store, [box]);
      final second = await LegacyMigration.importHiveFiles(store, [box]);
      expect(second.importedSources, 0);
      expect(second.alreadyImported, 1);
      expect(await store.follows.count(), 4);
      expect((await store.follows.all()).first.nick, 'mine');
      expect(store.settings.get(Settings.danmakuSpeed), 99);
      await store.close();
    });

    test('Windows locations follow the relocation ledger', () async {
      final exe = Directory(p.join(temp.path, 'Program', 'SwipeWorld'))..createSync(recursive: true);
      final old = Directory(p.join(temp.path, 'Old', 'SwipeWorld'));
      Directory(p.join(old.path, 'AppData', 'HIVE_DB')).createSync(recursive: true);
      File(box).copySync(p.join(old.path, 'AppData', 'HIVE_DB', 'app_settings.hive'));
      Directory(p.join(exe.path, 'AppData')).createSync();
      File(p.join(exe.path, 'AppData', 'previous_install_locations.txt')).writeAsStringSync('${old.path}\n');
      final files = await LegacyLocations.windows(
        executableDirectory: exe.path,
        supportDirectory: p.join(temp.path, 'support'),
        documentsDirectory: p.join(temp.path, 'docs'),
      );
      expect(files, [p.join(old.path, 'AppData', 'HIVE_DB', 'app_settings.hive')]);
      expect(LegacyLocations.documents(documentsDirectory: '/data/app_flutter'), [
        '/data/app_flutter/PURE_LIVE/HIVE_DB/app_settings.hive',
      ]);
    });
  });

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

  test('the import report sums up without values', () {
    final report = LegacyImportReport()
      ..importedSources = 1
      ..follows = 12
      ..history = 30
      ..failedSources.add('/data/old/app_settings.hive')
      ..skipped.addAll(['currentWebDavConfig', 'favoriteRooms[3]'])
      ..skippedSecrets.add(SecretRefs.cookie('bilibili'));
    expect(report.read, isTrue);
    expect(report.hasProblems, isTrue);
    expect(
      report.summary(),
      'sources 1, before 0, failed 1 (/data/old/app_settings.hive), follows 12, history 30, '
      'unreadable 2 (currentWebDavConfig, favoriteRooms[3]), sign-ins not stored 1 (cookie/bilibili)',
    );
    final quiet = LegacyImportReport()..alreadyImported = 1;
    expect(quiet.read, isFalse);
    expect(quiet.hasProblems, isFalse);
  });

  test('quality ids map once per platform (Missevan, others unchanged)', () {
    expect(LegacyRules.qualityId('missevan', 'hls'), MissevanApi.qualityIdFromLegacy('hls'));
    expect(LegacyRules.qualityId('unknown-platform', 'high'), 'high');
    expect(LegacyRules.qualityId('bilibili', '10000'), '10000');
  });
}
