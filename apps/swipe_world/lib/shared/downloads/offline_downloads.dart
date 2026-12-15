import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_download/live_download.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/routes/app_navigator.dart';

/// Offline downloads are Android-only this stage: the queue, its entry
/// points and the manager page all check this first.
bool get offlineDownloadsSupported => Platform.isAndroid;

/// The `downloads` table (schema 10) as the engine's store.
final class _DownloadsTableStore implements DownloadStore {
  new(this._db);

  final StoreDatabase _db;

  @override
  Future<List<DownloadTask>> loadAll() async {
    final rows = await _db.rows('SELECT * FROM downloads ORDER BY created_at ASC');
    return [
      for (final row in rows)
        DownloadTask.fromStored(
          id: row.read<String>('id'),
          source: row.read<String>('source'),
          kind: row.read<String>('kind'),
          title: row.read<String>('title'),
          payload: row.read<String>('payload'),
          status: row.read<String>('status'),
          downloadedBytes: row.read<int>('downloaded_bytes'),
          totalBytes: row.read<int>('total_bytes'),
          filePath: row.read<String>('file_path'),
          createdAt: row.read<int>('created_at'),
          updatedAt: row.read<int>('updated_at'),
        ),
    ];
  }

  @override
  Future<void> save(DownloadTask task) => _db.write({StoreTables.downloads}, () async {
    await _db.run(
      'INSERT INTO downloads (id, source, kind, title, payload, status, downloaded_bytes, total_bytes, '
      'file_path, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET source = excluded.source, kind = excluded.kind, title = excluded.title, '
      'payload = excluded.payload, status = excluded.status, downloaded_bytes = excluded.downloaded_bytes, '
      'total_bytes = excluded.total_bytes, file_path = excluded.file_path, updated_at = excluded.updated_at',
      [
        task.id,
        task.source,
        task.kind.name,
        task.title,
        task.payloadJson,
        task.status.name,
        task.downloadedBytes,
        task.totalBytes,
        task.filePath,
        task.createdAt,
        task.updatedAt,
      ],
    );
  });

  @override
  Future<void> delete(String id) => _db.write({StoreTables.downloads}, () async {
    await _db.run('DELETE FROM downloads WHERE id = ?', [id]);
  });
}

/// The one offline download engine of the app, writing under the data
/// folder so finished files survive cache clears and stay app-private.
final Provider<DownloadEngine> offlineDownloadsProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  final engine = DownloadEngine(
    http: services.http,
    store: _DownloadsTableStore(services.store.database),
    directory: Directory(p.join(services.dataRoot.path, 'offline_downloads')),
  );
  unawaited(engine.init());
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// Stable dedupe id for one downloadable item of one source.
String offlineDownloadId(String source, String itemKey) =>
    '$source-${crypto.sha256.convert(utf8.encode(itemKey)).toString().substring(0, 24)}';

/// The kind a stream URL downloads as, or null when it is not an
/// http(s) media URL at all (a proxy ticket, a spider id, ...).
DownloadKind? offlineKindForUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) return null;
  return uri.path.toLowerCase().endsWith('.m3u8') ? DownloadKind.hls : DownloadKind.file;
}

/// Queues [url] for offline download and tells the user what happened.
/// Returns false (with an honest toast) when the URL cannot be
/// downloaded offline at all.
Future<bool> enqueueOfflineStream(
  WidgetRef ref, {
  required String source,
  required String itemKey,
  required String title,
  required String url,
  Map<String, String> headers = const {},
}) async {
  final kind = offlineKindForUrl(url);
  if (kind == null) {
    AppNavigator.toast(i18n('downloads_unsupported_url'));
    return false;
  }
  final engine = ref.read(offlineDownloadsProvider);
  final task = await engine.enqueue(
    id: offlineDownloadId(source, itemKey),
    source: source,
    kind: kind,
    title: title,
    url: url,
    headers: headers,
  );
  AppNavigator.toast(
    i18n(switch (task.status) {
      DownloadStatus.done => 'downloads_already_done',
      DownloadStatus.queued || DownloadStatus.running => 'downloads_queued',
      DownloadStatus.paused => 'downloads_already_paused',
      DownloadStatus.failed => 'downloads_queued',
    }),
  );
  return true;
}

/// Queues already-fetched [text] (a novel chapter) as a local file.
Future<void> enqueueOfflineText(
  WidgetRef ref, {
  required String source,
  required String itemKey,
  required String title,
  required String text,
}) async {
  final engine = ref.read(offlineDownloadsProvider);
  final task = await engine.enqueue(
    id: offlineDownloadId(source, itemKey),
    source: source,
    kind: DownloadKind.text,
    title: title,
    text: text,
  );
  AppNavigator.toast(i18n(task.status == DownloadStatus.done ? 'downloads_already_done' : 'downloads_queued'));
}

/// Human byte size for the manager page.
String formatDownloadBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = units.first;
  for (final next in units.skip(1)) {
    if (value < 1024) break;
    value /= 1024;
    unit = next;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} $unit';
}

/// The user-facing words for a task's failure code.
String downloadErrorText(String code) => switch (code) {
  'encrypted_hls' => i18n('downloads_error_encrypted'),
  'live_hls' => i18n('downloads_error_live'),
  'not_http' => i18n('downloads_unsupported_url'),
  'disk' => i18n('downloads_error_disk'),
  _ when code.startsWith('http_') => i18n('downloads_error_http', args: {'code': code.substring(5)}),
  _ => i18n('downloads_error_network'),
};
