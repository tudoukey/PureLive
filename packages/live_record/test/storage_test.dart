import 'dart:io';

import 'package:live_record/live_record.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('RecordStorage managed folder', () {
    late Directory parent;
    late Directory fallback;

    setUp(() async {
      parent = await Directory.systemTemp.createTemp('swipeflow_records_parent_');
      fallback = await Directory.systemTemp.createTemp('swipeflow_records_default_');
      addTearDown(() async {
        await parent.delete(recursive: true);
        await fallback.delete(recursive: true);
      });
    });

    RecordStorage storage(String configured) =>
        RecordStorage(defaultDirectory: () async => fallback.path, configuredPath: () => configured);

    test('a fresh chosen parent gets SwipeFlowRecords with the new marker', () async {
      final directory = await storage(parent.path).recordDirectory();
      expect(p.basename(directory.path), RecordStorage.managedFolderName);
      expect(File(p.join(directory.path, RecordStorage.ownershipMarkerName)).existsSync(), isTrue);
    });

    test('a pre-rename PureLiveRecords folder is left alone, not migrated', () async {
      // Legacy name/marker literals: the old folder is no longer recognised.
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, '.pure_live_recording_root')).writeAsString('legacy\n');
      await File(p.join(legacy.path, 'room.mp4')).writeAsString('video');

      final directory = await storage(parent.path).recordDirectory();
      expect(p.basename(directory.path), 'SwipeFlowRecords');
      expect(File(p.join(directory.path, 'room.mp4')).existsSync(), isFalse);
      expect(File(p.join(legacy.path, 'room.mp4')).readAsStringSync(), 'video');
      expect(File(p.join(directory.path, RecordStorage.ownershipMarkerName)).existsSync(), isTrue);
    });

    test('pointing at the legacy folder itself treats it as a plain parent', () async {
      final legacy = Directory(p.join(parent.path, 'PureLiveRecords'));
      await legacy.create(recursive: true);
      await File(p.join(legacy.path, '.pure_live_recording_root')).writeAsString('legacy\n');

      final directory = await storage(legacy.path).recordDirectory();
      expect(directory.path, p.join(legacy.path, 'SwipeFlowRecords'));
      expect(legacy.existsSync(), isTrue);
    });

    test('the legacy marker alone does not prove ownership of SwipeFlowRecords', () async {
      final current = Directory(p.join(parent.path, 'SwipeFlowRecords'));
      await current.create(recursive: true);
      await File(p.join(current.path, '.pure_live_recording_root')).writeAsString('legacy\n');

      final directory = await storage(current.path).recordDirectory();
      expect(directory.path, p.join(current.path, 'SwipeFlowRecords'));
    });
  });
}
