import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swipe_flow/platform/tvbox_spider.dart';
import 'package:vod_tvbox/vod_tvbox.dart';

/// Whether the TVBox film pages ship on this platform
/// (Android only; other platforms hide the entries).
bool get filmVodSupported => Platform.isAndroid;

/// TVBox client; the subscription source itself is a local mark.
final Provider<TvBoxClient> tvboxClientProvider = Provider((ref) => TvBoxClient(spiderHost: tvBoxSpiderHost));
