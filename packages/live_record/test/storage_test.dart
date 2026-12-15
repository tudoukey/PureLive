import 'dart:io';

import 'package:live_record/live_record.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('RecordStorage managed folder', () {
    late Directory parent;
    late Directory fallback;

    setUp(() async {
      parent = await Directory.systemTemp.createTemp('swipeworld_records_parent_');
      fallback = await Directory.systemTemp.createTemp('swipeworld_records_default_');
      addTearDown(() async {
        await parent.delete(recursive: true);
        await fallback.delete(recursive: true);
      });
    });

    RecordStorage storage(String configured) =>
        RecordStorage(defaultDirectory: () async => fallback.path, configuredPath: () => configured);

    test('a fresh chosen parent gets SwipeWorldRecords with the new marker', () async {
      final directory = await storage(parent.path).recordDirectory();
      expect(p.basename(directory.path), RecordStorage.managedFolderName);
      expect(File(p.join(directory.path, RecordStorage.ownershipMarkerName)).existsSync(), isTrue);
    });

    test('a pre-rename PureLiveRecords folder is migrated, recordings kept', () async {
      // Legacy name/marker literals: existing users' folders on disk.
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, '.pure_live_recording_root')).writeAsString('legacy\n');
      await File(p.join(legacy.path, 'room.mp4')).writeAsString('video');

      final directory = await storage(parent.path).recordDirectory();
      expect(p.basename(directory.path), 'SwipeWorldRecords');
      expect(File(p.join(directory.path, 'room.mp4')).readAsStringSync(), 'video');
      expect(legacy.existsSync(), isFalse);
      expect(File(p.join(directory.path, RecordStorage.ownershipMarkerName)).existsSync(), isTrue);
    });

    test('pointing at the legacy folder itself migrates it too', () async {
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, '.pure_live_recording_root')).writeAsString('legacy\n');

      final directory = await storage(legacy.path).recordDirectory();
      expect(p.basename(directory.path), 'SwipeWorldRecords');
      expect(legacy.existsSync(), isFalse);
    });

    test('when both folders exist the new one wins and legacy is left alone', () async {
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, '.pure_live_recording_root')).writeAsString('legacy\n');
      await File(p.join(legacy.path, 'old.mp4')).writeAsString('old');
      final current = Directory(p.join(parent.path, 'SwipeWorldRecords'));
      await current.create(recursive: true);

      final directory = await storage(parent.path).recordDirectory();
      expect(directory.path, current.path);
      expect(File(p.join(legacy.path, 'old.mp4')).existsSync(), isTrue);
    });

    test('an unmarked legacy-named folder is not adopted or moved', () async {
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, 'someone-elses.mp4')).writeAsString('keep');

      final directory = await storage(parent.path).recordDirectory();
      expect(p.basename(directory.path), 'SwipeWorldRecords');
      expect(File(p.join(legacy.path, 'someone-elses.mp4')).existsSync(), isTrue);
    });
  });
}
