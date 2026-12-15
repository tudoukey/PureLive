// F.5a item 5: full backups carry the multi-view's last arrangement besides
// the search words; 3.x's files leave it alone.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/multiview/logic/multiview_overlay.dart';
import 'package:swipe_world/features/multiview/logic/multiview_session.dart';
import 'package:swipe_world/shared/backup/backup_data.dart';
import 'package:swipe_world/shared/backup/sync_parts.dart';

import '../support.dart';

/// A file as it comes back from disk: through JSON text.
Map<String, Object?> _roundTrip(Map<String, Object?> json) => jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  setUpAll(loadStrings);

  late AppServices source;
  late AppServices target;
  setUp(() async {
    source = await testServices();
    target = await testServices();
  });
  tearDown(() async {
    await source.close();
    await target.close();
  });

  test(
    'room notes preview detects text changes on the same identity and selected restore preserves other parts',
    () async {
      final a = LiveRoom(platform: 'bilibili', roomId: 'a');
      final b = LiveRoom(platform: 'missevan', roomId: 'b');
      await source.store.roomTools.setNote(a, 'Remote');
      await target.store.roomTools.setNote(a, 'Local');
      await target.store.roomTools.associate(a, b);
      await target.store.roomTools.setUserMark(
        const MarkedChatUser(platform: 'bilibili', userId: '123', style: UserMarkStyle.warm),
      );
      final file = await BackupService(source.store).exportAll();
      final onlyNotes = pickSyncParts(file, {SyncPart.roomNotes});
      final preview = await previewRestore(target.store, onlyNotes, BackupScope.all);
      final part = preview.parts.singleWhere((p) => p.kind == RestorePartKind.roomNotes);
      expect(part.updated, 1);
      expect(part.unchangedIn(RestoreMode.merge), isTrue, reason: 'merge preserves existing user text');
      expect(part.unchangedIn(RestoreMode.replace), isFalse);
      await restoreBackup(
        BackupService(target.store),
        target.store,
        file,
        BackupScope.all,
        parts: {SyncPart.roomNotes},
        mode: RestoreMode.replace,
      );
      expect((await target.store.roomTools.notes()).single.text, 'Remote');
      expect(await target.store.roomTools.relatedTo(a), hasLength(1));
      expect((await target.store.roomTools.markedUsers()).single.style, UserMarkStyle.warm);
      await restoreBackup(
        BackupService(target.store),
        target.store,
        {
          'backupVersion': 3,
          'favorite': {'favoriteRooms': <Object?>[]},
        },
        BackupScope.all,
        mode: RestoreMode.replace,
      );
      expect((await target.store.roomTools.notes()).single.text, 'Remote');
      expect(await target.store.roomTools.relatedTo(a), hasLength(1));
    },
  );

  test('association preview detects linking existing identities and the merge preserves all members', () async {
    LiveRoom room(String id) => LiveRoom(platform: 'bilibili', roomId: id);
    await source.store.roomTools.associate(room('a'), room('c'));
    await target.store.roomTools.associate(room('a'), room('b'));
    await target.store.roomTools.associate(room('c'), room('d'));
    final file = pickSyncParts(await BackupService(source.store).exportAll(), {SyncPart.roomAssociations});
    final preview = await previewRestore(target.store, file, BackupScope.all);
    final part = preview.parts.singleWhere((p) => p.kind == RestorePartKind.roomAssociations);
    expect(part.added, 0);
    expect(part.updated, 2);
    expect(part.unchangedIn(RestoreMode.merge), isFalse);
    await restoreBackup(BackupService(target.store), target.store, file, BackupScope.all);
    expect((await target.store.roomTools.relatedTo(room('a'))).map((r) => r.roomId), unorderedEquals(['b', 'c', 'd']));
  });

  Future<void> fill(LiveStore store) async {
    await writeMultiviewSession(store.meta, {
      'layout': 'quad',
      'smallCellsLowQuality': true,
      'danmaku': false,
      'rooms': [
        LiveRoom(platform: 'douyin', roomId: '1', nick: 'a').toJson(),
        null,
        LiveRoom(platform: 'bilibili', roomId: '2', nick: 'b').toJson(),
      ],
    });
  }

  test('V02.101 malformed portable overlay rejects before replacing any existing data', () async {
    await fill(target.store);
    await target.store.follows.replaceAll([LiveRoom(platform: 'douyin', roomId: 'kept')]);
    await target.store.settings.set(Settings.themeMode, 'Dark');
    final beforeSession = await target.store.meta.get(multiviewSessionKey);
    final valid = MultiviewOverlayConfig(enabled: true).toJson();
    for (final invalid in <Map<String, Object?>>[
      {
        'overlay': {'v': 99},
      },
      {'overlay': valid, 'ownedCellCount': 0},
      {'overlay': valid, 'ownedCellCount': 10},
      {'overlay': valid, 'ownedCellCount': '4'},
    ]) {
      final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
      file[multiviewSection] = {
        'session': {'layout': 'quad', 'rooms': <Object?>[], ...invalid},
      };
      await expectLater(
        restoreBackup(BackupService(target.store), target.store, file, BackupScope.all, mode: RestoreMode.replace),
        throwsFormatException,
      );
      expect(target.store.settings.get(Settings.themeMode), 'Dark');
      expect((await target.store.follows.all()).map((room) => room.roomId), ['kept']);
      expect(await target.store.meta.get(multiviewSessionKey), beforeSession);
    }
  });

  test('V02.101 portable overlay round-trips while old rooms remain intact', () async {
    await fill(source.store);
    final stored = (await readMultiviewSession(source.store.meta))!;
    final overlay = MultiviewOverlayConfig(enabled: true).toJson();
    await writeMultiviewSession(source.store.meta, {...stored, 'overlay': overlay, 'ownedCellCount': 4});
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
    await restoreBackup(BackupService(target.store), target.store, file, BackupScope.all);
    final restored = (await readMultiviewSession(target.store.meta))!;
    expect(restored['overlay'], overlay);
    expect(restored['ownedCellCount'], 4);
    expect(restored['rooms'], stored['rooms']);
  });

  test('V02.101 corrupt local overlay drops only new fields and keeps legacy rooms', () async {
    await fill(target.store);
    final original = (await readMultiviewSession(target.store.meta))!;
    await target.store.meta.set(
      multiviewSessionKey,
      jsonEncode({
        ...original,
        'overlay': {'v': 99},
        'ownedCellCount': 10,
      }),
    );
    final recovered = (await readMultiviewSession(target.store.meta))!;
    expect(recovered['rooms'], original['rooms']);
    expect(recovered['layout'], 'quad');
    expect(recovered.containsKey('overlay'), isFalse);
    expect(recovered.containsKey('ownedCellCount'), isFalse);
  });

  test('data-only replacement applies extra data without resetting preferences', () async {
    await fill(source.store);
    await source.store.follows.replaceAll([LiveRoom(platform: 'douyin', roomId: '2')]);
    await target.store.follows.replaceAll([LiveRoom(platform: 'douyin', roomId: '1')]);
    await target.store.settings.setAll({Settings.themeMode: 'Dark', Settings.preferredVideoCodec: 'h265'});
    final file = _roundTrip(
      await exportBackup(BackupService(source.store), source.store, BackupScope.all, contents: BackupContents.data),
    );
    expect(file['settingsIncluded'], isFalse);
    final parts = syncPartsIn(file).toSet();
    expect(parts, contains(SyncPart.settings), reason: 'the arrangement data is selected');
    await restoreBackup(
      BackupService(target.store),
      target.store,
      onlySyncParts(file, parts),
      BackupScope.all,
      parts: parts,
      mode: RestoreMode.replace,
    );
    expect(target.store.settings.get(Settings.themeMode), 'Dark');
    expect(target.store.settings.get(Settings.preferredVideoCodec), 'h265');
    expect([for (final room in await target.store.follows.all()) room.roomId], ['2']);
  });

  test('settings replacement keeps choices that never travel in backups', () async {
    await source.store.settings.set(Settings.themeMode, 'Light');
    await target.store.settings.setAll({Settings.themeMode: 'Dark', Settings.backupContents: 'sensitive'});
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
    final parts = {SyncPart.settings};
    await restoreBackup(
      BackupService(target.store),
      target.store,
      onlySyncParts(file, parts),
      BackupScope.all,
      parts: parts,
      mode: RestoreMode.replace,
    );
    expect(target.store.settings.get(Settings.themeMode), 'Light');
    expect(target.store.settings.get(Settings.backupContents), 'sensitive');
  });

  test('c2: a full backup has the arrangement', () async {
    final store = source.store;
    await fill(store);
    final file = await exportBackup(BackupService(store), store, BackupScope.all);
    expect((file[multiviewSection]! as Map)['session'], containsPair('layout', 'quad'));
    // A follows-only file does not have it.
    final follows = await exportBackup(BackupService(store), store, BackupScope.follows);
    expect(follows.keys, isNot(contains(multiviewSection)));
  });

  test('c2: 合并 adds the arrangement too', () async {
    await fill(source.store);
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));

    final store = target.store;
    final preview = await previewRestore(store, file, BackupScope.all);
    final multiview = preview.parts.firstWhere((part) => part.kind == RestorePartKind.multiview);
    expect((multiview.current, multiview.incoming, multiview.added), (0, 2, 2));

    await restoreBackup(BackupService(store), store, file, BackupScope.all);
    final session = await readMultiviewSession(store.meta);
    expect(session!['layout'], 'quad');
    expect((session['rooms']! as List).whereType<Map<String, Object?>>(), hasLength(2));
  });

  test('a 3.x backup has no arrangement: the arrangement stays', () async {
    final store = target.store;
    await fill(store);
    final legacy = {
      'backupVersion': 3,
      'favorite': {'favoriteRooms': <Object?>[], 'favoriteAreas': <Object?>[]},
    };
    final preview = await previewRestore(store, legacy, BackupScope.all);
    expect(preview.kept, contains(RestorePartKind.multiview));
    await restoreBackup(BackupService(store), store, legacy, BackupScope.all);
    expect((await readMultiviewSession(store.meta))!['layout'], 'quad');
  });

  test('an arrangement that is not one is ignored', () {
    expect(
      multiviewSessionIn({
        multiviewSection: {
          'session': {'rooms': 'x'},
        },
      }),
      isNull,
    );
    expect(multiviewSessionOf({'layout': 'single', 'extra': 1}), {
      'layout': 'single',
      'smallCellsLowQuality': false,
      'danmaku': false,
      'rooms': <Object?>[],
    });
  });
}
