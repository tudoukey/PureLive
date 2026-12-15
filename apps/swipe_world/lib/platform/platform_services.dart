import 'dart:io';

import 'package:flutter/services.dart';
import 'package:swipe_world/platform/display_mode.dart';

/// Android's Wi-Fi multicast lock (`swipe_world/multicast_lock`): without it
/// many phones drop the SSDP announcements DLNA discovery listens for
/// (live_cast; 3.x found renderers through search replies only). Hold it
/// while a discovery runs.
final class MulticastLock {
  /// Creates the lock over [channel].
  new({this.channel = const MethodChannel('swipe_world/multicast_lock')});

  /// The native channel.
  final MethodChannel channel;

  /// Takes the lock; false where there is none (not Android, no Wi-Fi
  /// service, permission refused).
  Future<bool> acquire() async {
    if (!Platform.isAndroid) return false;
    try {
      return await channel.invokeMethod<bool>('acquire') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Gives the lock back.
  Future<void> release() async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod<void>('release');
    } on PlatformException {
      // Released with the engine anyway.
    }
  }

  /// Runs [action] while holding the lock.
  Future<T> hold<T>(Future<T> Function() action) async {
    await acquire();
    try {
      return await action();
    } finally {
      await release();
    }
  }
}

/// The refresh-rate hint of Android (`swipe_world/display_mode`), for
/// live_ui's `AdaptiveRefreshRateController`; the answer updates
/// [DisplayMode.info] (the settings page shows the rates).
Future<void> applyHighRefreshRate({required bool high}) => DisplayMode.applyHighRefreshRate(high: high);
