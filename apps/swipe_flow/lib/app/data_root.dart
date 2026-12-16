import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where the app keeps its data (database and files).
///
/// - Windows: `UserData` beside the exe, so a portable copy carries its
///   data; the per-user application support folder when that cannot be
///   written (Program Files, read-only media).
/// - Android: the application support folder (`files`).
///
/// Every desktop window uses this folder: an extra window shares the main
/// window's data (docs/A-界面设计/A16-桌面界面/A16.1-桌面窗口 c14; 3.x gave it a copy under
/// `instances\<id>`, which was lost when it closed). Only its log goes to
/// [instanceFolder].
/// Design borrowed from the archived v4 (`apps/swipe_flow/lib/core/data_root.dart`).
Future<Directory> resolveDataRoot({String? executable}) async {
  if (Platform.isWindows) {
    final root = Directory(portableDataDir(executable ?? Platform.resolvedExecutable));
    if (await isWritableDirectory(root)) return root;
  }
  return await getApplicationSupportDirectory();
}

/// An extra window's own folder (its log) under [root]: `instances\<id>`,
/// as 3.x named it.
Directory instanceFolder(Directory root, String instanceId) => Directory(p.join(root.path, 'instances', instanceId));

/// `UserData` beside [executable].
String portableDataDir(String executable) => p.join(p.dirname(executable), 'UserData');

/// Whether [directory] exists or can be made, and takes a file.
Future<bool> isWritableDirectory(Directory directory) async {
  try {
    await directory.create(recursive: true);
    final probe = File(p.join(directory.path, '.write-test'));
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return true;
  } on FileSystemException {
    return false;
  }
}
