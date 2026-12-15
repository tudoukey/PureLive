import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:vod_douyin/src/client.dart';

typedef _StartNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Int32, Pointer<Utf8>);
typedef _StartDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, int, Pointer<Utf8>);
typedef _StopNative = Void Function();
typedef _StopDart = void Function();
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// Starts and stops the bundled rust-core gateway through its C ABI
/// (`swipeworld_core_start`), Android arm64 only in stage 1.
/// The exported symbol names keep the pre-rename `swipeworld_` prefix:
/// they are the shipped binary's ABI and only change on a Rust rebuild.
abstract final class DouyinCore {
  static DouyinEndpoint? _endpoint;
  static DynamicLibrary? _library;

  /// Whether this platform ships the native core.
  static bool get isSupported => Platform.isAndroid;

  /// Starts the gateway (idempotent in the core) with [filesDir] holding
  /// cookies/history and [cacheDir] for media cache. Hongguo bridge
  /// parameters stay empty until that stage lands.
  static Future<DouyinEndpoint> start({required String filesDir, required String cacheDir}) async {
    if (_endpoint case final endpoint?) return endpoint;
    if (!isSupported) throw UnsupportedError('Douyin core ships on Android only');
    final library = _library ??= DynamicLibrary.open('libswipeflow_core.so');
    final start = library.lookupFunction<_StartNative, _StartDart>('swipeworld_core_start');
    final free = library.lookupFunction<_FreeNative, _FreeDart>('swipeworld_core_free_string');
    final files = filesDir.toNativeUtf8();
    final cache = cacheDir.toNativeUtf8();
    final empty = ''.toNativeUtf8();
    try {
      final result = start(files, cache, 0, empty);
      if (result == nullptr) throw StateError('swipeflow_core_start returned null');
      try {
        final json = jsonDecode(result.toDartString());
        if (json is! Map<String, Object?>) throw StateError('core start returned non-object JSON');
        final port = json['port'];
        final token = json['token'];
        if (port is! int || token is! String) throw StateError('core start missing port/token');
        return _endpoint = (base: Uri.parse('http://127.0.0.1:$port'), token: token);
      } finally {
        free(result);
      }
    } finally {
      calloc
        ..free(files)
        ..free(cache)
        ..free(empty);
    }
  }

  /// Stops the gateway and forgets the endpoint.
  static void stop() {
    _endpoint = null;
    _library?.lookupFunction<_StopNative, _StopDart>('swipeworld_core_stop')();
  }
}
