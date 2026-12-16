import 'dart:io';

import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('a pre-rename pure_live.db is not migrated; the store opens fresh beside it', () async {
    final temp = await Directory.systemTemp.createTemp('live_store_db_migration_');
    addTearDown(() => temp.delete(recursive: true));

    final first = await LiveStore.open(temp, cipher: const FakeCipher());
    await first.settings.set(Settings.localInteractionUserName, '旧名字');
    await first.close();

    // Simulate an install from before the rename: only the old name exists.
    final legacy = File(p.join(temp.path, 'pure_live.db'));
    await File(p.join(temp.path, LiveStore.fileName)).rename(legacy.path);

    final second = await LiveStore.open(temp, cipher: const FakeCipher());
    addTearDown(second.close);
    expect(second.settings.get(Settings.localInteractionUserName), isNot('旧名字'));
    expect(File(p.join(temp.path, LiveStore.fileName)).existsSync(), isTrue);
    expect(legacy.existsSync(), isTrue, reason: 'the old file is left untouched');
  });
}
