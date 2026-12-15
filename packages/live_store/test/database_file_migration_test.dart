import 'dart:io';

import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('a pre-rename pure_live.db is migrated to swipe_world.db on open, data kept', () async {
    final temp = await Directory.systemTemp.createTemp('live_store_db_migration_');
    addTearDown(() => temp.delete(recursive: true));

    final first = await LiveStore.open(temp, cipher: const FakeCipher());
    await first.settings.set(Settings.localInteractionUserName, '旧名字');
    await first.close();
    expect(File(p.join(temp.path, LiveStore.fileName)).existsSync(), isTrue);

    // Simulate an install from before the rename.
    await File(p.join(temp.path, LiveStore.fileName)).rename(p.join(temp.path, LiveStore.legacyFileName));

    final second = await LiveStore.open(temp, cipher: const FakeCipher());
    addTearDown(second.close);
    expect(second.settings.get(Settings.localInteractionUserName), '旧名字');
    expect(File(p.join(temp.path, LiveStore.fileName)).existsSync(), isTrue);
    expect(File(p.join(temp.path, LiveStore.legacyFileName)).existsSync(), isFalse);
  });
}
