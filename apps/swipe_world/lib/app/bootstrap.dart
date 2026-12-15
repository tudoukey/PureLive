import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/app/app_log.dart';
import 'package:swipe_world/app/data_root.dart';
import 'package:swipe_world/app/launch_args.dart';
import 'package:swipe_world/app/platforms.dart';
import 'package:swipe_world/app/protocol_notices.dart';
import 'package:swipe_world/app/recording.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/app/startup.dart';
import 'package:swipe_world/app/ui_mode.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/platform/native_http.dart';
import 'package:swipe_world/platform/overlay_window.dart';
import 'package:swipe_world/platform/recording_platform.dart';
import 'package:swipe_world/platform/secret_cipher.dart';
import 'package:swipe_world/platform/system_permissions.dart';
import 'package:swipe_world/platform/twitch_webview_http.dart';
import 'package:swipe_world/shared/permission_prompts.dart';

/// Keeps decoded covers and avatars bounded apart from the HTTP cache (3.x
/// `configureDecodedImageCache`), sized by [decodedImageBudget] for a device
/// with [totalMemoryBytes] of memory (null: unknown).
void configureDecodedImageCache({required bool desktop, int? totalMemoryBytes}) {
  final budget = decodedImageBudget(desktop: desktop, totalMemoryBytes: totalMemoryBytes);
  final cache = PaintingBinding.instance.imageCache
    ..maximumSize = budget.count
    ..maximumSizeBytes = budget.bytes;
  assert(cache.maximumSize > 0, 'image cache disabled');
}

/// Phones and tablets with more memory than this get the larger budget.
const int largeImageBudgetAbove = 4 * 1024 * 1024 * 1024;

/// How many decoded pictures and bytes the image cache keeps (P05, research
/// 2026-10-02 D2). A card's cover decodes at most 720 wide, about 1.1 MiB.
///
/// * Desktops: 3.x's 240 pictures and 72 MiB.
/// * Phones and tablets with 4 GiB or less, or unknown memory: 3.x's 160
///   pictures and 48 MiB, about 40 covers, so low-end devices use no more
///   than before.
/// * More memory: 320 pictures and 128 MiB, about 110 covers, so a hot list
///   scrolled back and forth decodes its covers again less often.
({int count, int bytes}) decodedImageBudget({required bool desktop, int? totalMemoryBytes}) {
  const mebibyte = 1024 * 1024;
  if (desktop) return (count: 240, bytes: 72 * mebibyte);
  if (totalMemoryBytes == null || totalMemoryBytes <= largeImageBudgetAbove) return (count: 160, bytes: 48 * mebibyte);
  return (count: 320, bytes: 128 * mebibyte);
}

/// The Android device's memory, read once at start (null: unknown, or not
/// Android).
int? deviceMemoryBytes;

/// Whether liquid glass blurs what is behind it (A01.5 c4): not on an
/// Android device with 4 GiB or less, or unknown, memory, where a blur
/// redrawn every frame of a scroll costs too much; the glass is a plain
/// tint there.
bool liquidGlassBlurs({required bool android, int? totalMemoryBytes}) =>
    !android || (totalMemoryBytes != null && totalMemoryBytes > largeImageBudgetAbove);

/// The device's memory from Linux's `MemTotal` in [path] (Android lets apps
/// read /proc/meminfo); null when it cannot be read. The figure is a little
/// under the advertised size (the kernel keeps some), so a "4 GB" phone reads
/// about 3.6 GiB.
int? readTotalMemoryBytes({String path = '/proc/meminfo'}) {
  try {
    for (final line in File(path).readAsLinesSync()) {
      final match = RegExp(r'^MemTotal:\s+(\d+)\s*kB', caseSensitive: false).firstMatch(line);
      if (match != null) return int.parse(match.group(1)!) * 1024;
    }
  } on Object {
    // Unreadable: the small budget.
  }
  return null;
}

/// The `meta` key of the last 3.x import's summary (J06.2, JSON):
/// [legacyImportHeader] puts it at the top of exported logs.
const String legacyLastImportKey = 'legacy.lastImport';

/// The app log's tag of the 3.x import.
const String legacyLogTag = 'legacy';

/// Imports 3.x's settings box into [store] (main window
/// only; read-only, recorded in ledgers).
///
/// What happened goes to [appLog] (tag [legacyLogTag]), so release builds
/// show it on the log page: a run that read a source writes its report
/// (counts, failed sources, names of unreadable values and of sign-ins that
/// could not be encrypted, never a value), a warning when something was
/// left behind, and its summary to `meta` [legacyLastImportKey]. An
/// ordinary start writes nothing. [importHive] is
/// [LegacyMigration.importHiveFiles] (tests replace it).
Future<void> importLegacyData(
  LiveStore store, {
  required Future<List<String>> Function() hiveFiles,
  Future<LegacyImportReport> Function(LiveStore store, List<String> files) importHive = LegacyMigration.importHiveFiles,
  AppLog? appLog,
  DateTime Function() now = DateTime.now,
}) async {
  final logs = appLog ?? AppLog.instance;
  var files = const <String>[];
  LegacyImportReport? report;
  try {
    files = await hiveFiles();
    report = await importHive(store, files);
    log('3.x import: $report', name: 'AppBootstrap');
    await LegacyReloginNotice.record(store.meta, report);
  } on Object catch (error, stack) {
    log('3.x import failed', name: 'AppBootstrap', error: error, stackTrace: stack);
    logs.warning(legacyLogTag, '3.x import failed', error);
  }
  final settingsRead = report != null && report.read;
  if (settingsRead) {
    logs.add(report.hasProblems ? LogLevel.warning : LogLevel.info, legacyLogTag, '3.x import: ${report.summary()}');
  }
  if (settingsRead) {
    try {
      await store.meta.set(
        legacyLastImportKey,
        jsonEncode({
          'time': now().toIso8601String(),
          if (settingsRead)
            'settings': {
              'sources': report.importedSources,
              'before': report.alreadyImported,
              'failed': report.failedSources.length,
              'follows': report.follows,
              'history': report.history,
              'unreadable': report.skipped.length,
              'signInsNotStored': report.skippedSecrets.length,
            },
        }),
      );
    } on Object catch (error) {
      logs.warning(legacyLogTag, '3.x import summary not stored', error);
    }
  }
}

/// The first line of an exported log from the stored [summary]
/// ([legacyLastImportKey]): `3.x import (<time>): …`; null without one.
String? legacyImportHeader(String? summary) {
  if (summary == null || summary.isEmpty) return null;
  try {
    final json = jsonDecode(summary);
    if (json is! Map) return null;
    final time = DateTime.tryParse('${json['time']}')?.toLocal();
    final stamp = time == null ? '?' : time.toIso8601String().substring(0, 16).replaceFirst('T', ' ');
    String counts(Object? part, List<(String, String)> names) {
      if (part is! Map) return '';
      return [for (final (key, label) in names) '$label ${part[key] ?? 0}'].join(', ');
    }

    final parts = [
      if (json['settings'] case final Map<Object?, Object?> settings)
        counts(settings, const [
          ('sources', 'sources'),
          ('follows', 'follows'),
          ('history', 'history'),
          ('unreadable', 'unreadable'),
          ('signInsNotStored', 'sign-ins not stored'),
          ('failed', 'failed'),
        ]),
    ];
    return '3.x import ($stamp): ${parts.join('; ')}';
  } on FormatException {
    return null;
  }
}

/// The start of the app (3.x `AppInitializer.initialize`), in order:
///
/// 1. the command line (extra desktop windows) and the data folder, which
///    every window shares (docs/A-界面设计/A16-桌面界面/A16.1-桌面窗口 c14);
/// 2. storage with the platform cipher, opened for sharing with the other
///    windows' processes;
/// 3. the 3.x import (main window only; read-only, recorded in a ledger):
///    the settings box (M9);
/// 4. the HTTP client, proxy rules, cookies, the platforms and the
///    danmaku connections;
/// 5. in the background, in the main window: the move of per-broadcast
///    follows ([AppServices.followsReady]).
///
/// Windows single-instance and the main-window mutex live in the runner
/// (`windows/runner/main.cpp`), before any Flutter engine starts.
abstract final class AppBootstrap {
  /// Starts the services for [args].
  static Future<AppServices> start(List<String> args) async {
    // R04.1: each step's time (StartupTiming, `startupSteps`).
    final timing = StartupTiming.current;
    WidgetsFlutterBinding.ensureInitialized();
    registerProtocolNotices();
    timing
      ?..step('binding')
      ..askProcess();
    deviceMemoryBytes = Platform.isAndroid ? readTotalMemoryBytes() : null;
    configureDecodedImageCache(desktop: Platform.isWindows, totalMemoryBytes: deviceMemoryBytes);
    timing?.step('imageCache');
    // Which interface `auto` picks (M14.1): asked before the first frame.
    await TvDevice.detect();
    timing?.step('tvDetect');
    final launch = LaunchArgs.parse(args);
    final dataRoot = await resolveDataRoot();
    final cipher = platformSecretCipher(dataRoot);
    timing?.step('dataRoot');
    // Shared: another desktop window's process may write at the same time
    // (a single process elsewhere, where it changes nothing).
    final store = await LiveStore.open(dataRoot, cipher: cipher, shared: true);
    timing?.step('store');
    // Every window's exported log starts with the last 3.x import (J06.2).
    AppLog.instance.header = () async => legacyImportHeader(await store.meta.get(legacyLastImportKey));
    if (launch.isPrimary) {
      await importLegacyData(store, hiveFiles: legacyHiveFiles);
    }
    timing?.step('legacy');
    // A07.25: who had "离开应用时自动画中画" on keeps the picture-in-picture.
    await keepPictureInPicture(store.settings);
    final services = wire(store: store, cipher: cipher, launch: launch, dataRoot: dataRoot);
    timing?.step('wire');
    return services;
  }

  /// Builds the services over an open [store] and starts the background
  /// work (tests pass their own [http]).
  static AppServices wire({
    required LiveStore store,
    required SecretCipher cipher,
    required LaunchArgs launch,
    required Directory dataRoot,
    LiveHttp? http,
    bool background = true,
  }) {
    final proxy = SettingsProxyPolicy(store.settings);
    // Failed requests go to the app log as structure-only summaries (no
    // query strings, cookies or bodies; M12.4).
    final client =
        http ?? LoggingHttp(IoLiveHttp(proxy: proxy), onFailure: (summary) => AppLog.instance.warning('http', summary));
    final cookies = StoreCookieVault(store.secrets);
    final settings = store.settings;
    // Android's system TLS: Twitch's GraphQL fallback.
    final native = AndroidNativeHttp.isAvailable ? AndroidNativeHttp(proxy: proxy) : null;
    final deps = PlatformDeps(
      http: client,
      proxy: proxy,
      cookies: cookies,
      store: store,
      // Twitch GraphQL: Android's system TLS, then the headless WebView (3.x).
      twitchFallbacks: [
        ?native,
        if (TwitchWebViewHttp.isAvailable) TwitchWebViewHttp(proxy: proxy),
      ],
    );
    final sites = buildSiteRegistry(deps);
    final danmaku = buildDanmakuRegistry(deps, sites);
    // The once-only upkeep of the shared data is the main window's (U.13 c14).
    final followsReady = background && launch.isPrimary ? _moveFollows(store, sites) : Future<void>.value();
    // Recording (M13.15): FFmpeg, the foreground service and storage access
    // only in the running app; tests get the settings and the directory.
    // An extra window keeps its own task list beside the main window's in
    // the shared data (both lists are written whole).
    final tasksKey = recorderTasksKeyFor(launch.instanceId);
    // The notification permission once, all-files access explained first
    // (docs/A-界面设计/A14-系统界面/A14.1-系统界面 c14).
    final prompts = RecordingPermissionPrompts(permissions: const SystemPermissions(), meta: store.meta);
    final recording = background
        ? platformAppRecording(
            store: store,
            sites: sites,
            proxy: proxy,
            dataRoot: dataRoot,
            words: i18n,
            danmaku: danmaku,
            tasksKey: tasksKey,
            // Given there and then, the notification Android refused is
            // posted again (it would wait for the words to change).
            onServiceStart: (repost) => unawaited(
              prompts.notificationsOnce().then((granted) async {
                if (granted) await repost();
              }),
            ),
            explainStorage: prompts.explainStorage,
          )
        : buildAppRecording(store: store, sites: sites, proxy: proxy, dataRoot: dataRoot, tasksKey: tasksKey);
    if (background) {
      unawaited(
        recording.start().catchError((Object error, StackTrace stack) {
          log('Recording start failed', name: 'AppBootstrap', error: error, stackTrace: stack);
        }),
      );
    }
    return AppServices(
      store: store,
      cipher: cipher,
      http: client,
      proxy: proxy,
      cookies: cookies,
      sites: sites,
      danmaku: danmaku,
      launch: launch,
      dataRoot: dataRoot,
      followsReady: followsReady,
      // The live room's streams take the playback proxy (3.x, F.0a).
      mediaOpener: MediaOpener(
        proxy: PlaybackProxyPolicy(settings),
        engine: mpvEngineProfile(),
        recipes: recipeOpeners(sites),
      ),
      recording: recording,
    );
  }

  static Future<void> _moveFollows(LiveStore store, SiteRegistry sites) async {
    try {
      final moved = await IdentityMigration.run(store, identityResolver(sites));
      if (moved > 0) log('Moved $moved follows to their streamer', name: 'AppBootstrap');
    } on Object catch (error, stack) {
      log('Identity migration failed', name: 'AppBootstrap', error: error, stackTrace: stack);
    }
  }
}
