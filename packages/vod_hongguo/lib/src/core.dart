import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:vod_hongguo/src/client.dart';

typedef _StartNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _StartDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _StopNative = Void Function();
typedef _StopDart = void Function();
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// Starts and stops the bundled hg-bridge gateway through its C ABI
/// (`hongguo_core_start`), Android arm64 only in stage 2 — the same
/// contract as the stage-1 rust-core.
abstract final class HongguoCore {
  static HongguoEndpoint? _endpoint;
  static DynamicLibrary? _library;

  /// Whether this platform ships the native bridge.
  static bool get isSupported => Platform.isAndroid;

  /// Starts the gateway (idempotent in the bridge) with [filesDir] holding
  /// the device profile and [cacheDir] for media cache.
  static Future<HongguoEndpoint> start({required String filesDir, required String cacheDir}) async {
    if (_endpoint case final endpoint?) return endpoint;
    if (!isSupported) throw UnsupportedError('Hongguo bridge ships on Android only');
    final library = _library ??= DynamicLibrary.open('libhongguo_bridge.so');
    final start = library.lookupFunction<_StartNative, _StartDart>('hongguo_core_start');
    final free = library.lookupFunction<_FreeNative, _FreeDart>('hongguo_core_free_string');
    final files = filesDir.toNativeUtf8();
    final cache = cacheDir.toNativeUtf8();
    try {
      final result = start(files, cache);
      if (result == nullptr) throw StateError('hongguo_core_start returned null');
      try {
        final json = jsonDecode(result.toDartString());
        if (json is! Map<String, Object?>) throw StateError('bridge start returned non-object JSON');
        final error = json['error'];
        if (error is String && error.isNotEmpty) throw StateError('hongguo_core_start failed: $error');
        final port = json['port'];
        final token = json['token'];
        if (port is! int || token is! String) throw StateError('bridge start missing port/token');
        return _endpoint = (base: Uri.parse('http://127.0.0.1:$port'), token: token);
      } finally {
        free(result);
      }
    } finally {
      calloc
        ..free(files)
        ..free(cache);
    }
  }

  /// Stops the gateway and forgets the endpoint.
  static void stop() {
    _endpoint = null;
    _library?.lookupFunction<_StopNative, _StopDart>('hongguo_core_stop')();
  }
}
