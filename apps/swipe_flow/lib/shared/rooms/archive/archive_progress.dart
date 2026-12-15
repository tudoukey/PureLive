import 'dart:convert';

/// Bounded local-only positions; media URLs and browser/session data never enter it.
final class ArchiveProgress {
  /// The application meta store is replaceable in tests.
  new({required this.read, required this.write, String idPattern = r'^[1-9][0-9]{0,18}$'})
    : _validId = RegExp(idPattern);

  /// Serialized local metadata.
  final Future<String?> Function() read;

  /// Persists local metadata.
  final Future<void> Function(String) write;
  Future<void> _queue = Future.value();
  final RegExp _validId;

  Future<Map<String, int>> _load() async {
    try {
      final text = await read();
      if (text == null || text.length > 65536) return {};
      final json = jsonDecode(text);
      if (json is! Map) return {};
      return {
        for (final entry in json.entries.take(200))
          if (entry.key is String &&
              _validId.hasMatch(entry.key as String) &&
              entry.value is int &&
              (entry.value as int) >= 0 &&
              (entry.value as int) <= 31536000000)
            entry.key as String: entry.value as int,
      };
    } on Object {
      return {};
    }
  }

  /// A previously stored position after preceding writes complete.
  Future<Duration> position(String id) async {
    await _queue;
    return Duration(milliseconds: (await _load())[id] ?? 0);
  }

  /// Most recently watched part in a platform-specific namespace.
  Future<({String id, Duration position})?> recent(String prefix) async {
    await _queue;
    final values = await _load();
    final entry = values.entries.where((e) => e.key.startsWith(prefix)).firstOrNull;
    return entry == null ? null : (id: entry.key, position: Duration(milliseconds: entry.value));
  }

  /// Completion resets to zero; writes are serialized and capped at 200 ids.
  Future<void> save(String id, Duration position) {
    if (!_validId.hasMatch(id) || position.isNegative || position.inMilliseconds > 31536000000) {
      return Future.value();
    }
    return _queue = _queue.catchError((Object _) {}).then((_) async {
      final values = await _load();
      final next = {id: position.inMilliseconds, ...values..remove(id)};
      await write(jsonEncode(Map.fromEntries(next.entries.take(200))));
    });
  }
}
