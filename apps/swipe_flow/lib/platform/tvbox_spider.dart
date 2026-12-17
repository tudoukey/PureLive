import 'dart:io';

import 'package:flutter/services.dart';
import 'package:vod_tvbox/vod_tvbox.dart';

const _channel = MethodChannel('swipe_flow/tvbox_spider');

/// Android type 3 spider host: JAR spiders via DexClassLoader,
/// JS (drpy/catvod) spiders via QuickJS and PY spiders via
/// Chaquopy CPython, the TVBoxOSC/FongMi
/// approach; null off Android so type 3 sites stay unsupported.
TvBoxSpiderHost? get tvBoxSpiderHost => Platform.isAndroid ? _callSpider : null;

Future<String> _callSpider(TvBoxSite site, String action, Map<String, String> args) async {
  try {
    final result = await _channel.invokeMethod<String>('call', {
      'api': site.api,
      'jar': site.jar,
      'ext': site.ext,
      'siteKey': site.key,
      'action': action,
      'args': args,
    });
    return result ?? '';
  } on PlatformException catch (e) {
    throw TvBoxException(TvBoxErrorKind.invalidResponse, e.message ?? '爬虫运行失败');
  }
}

/// Tail of the on-device spider crash/error log (Android only).
Future<String> tvBoxSpiderLog() async {
  if (!Platform.isAndroid) return '';
  try {
    return await _channel.invokeMethod<String>('log') ?? '';
  } on PlatformException {
    return '';
  }
}
