import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:swipe_flow/platform/screen_orientation.dart';
import 'package:swipe_flow/platform/system_ui.dart';

/// Immersive fullscreen for the vertical feeds (Douyin, Hongguo).
///
/// Entering turns the screen to the video's own orientation (landscape
/// video sideways, portrait video upright; the picture keeps its original
/// ratio, never stretched or cropped) and hides the status and navigation
/// bars with immersive-sticky: an edge swipe shows them briefly and they
/// hide again on their own. The feed chrome (tabs, back, title, action
/// column, captions) is hidden by the pages while [active]; a tap toggles
/// the small control layer ([controlsVisible]: exit fullscreen and
/// pause/play), which hides itself after a few idle seconds.
///
/// Leaving — the exit button, the system back key, or disposing the page —
/// always forces portrait and restores the system bars.
class FeedFullscreen extends ChangeNotifier {
  bool _active = false;
  bool _controlsVisible = false;
  bool _landscape = false;
  bool _locked = false;
  bool _stopRequested = false;
  bool _pauseRequested = false;
  Timer? _hideTimer;

  /// Whether immersive fullscreen is on.
  bool get active => _active;

  /// Whether the tap-to-show control layer is up.
  bool get controlsVisible => _active && _controlsVisible && !_locked;

  /// Whether the controls are locked: every control layer is hidden and
  /// taps and swipes are swallowed, leaving only the small unlock button.
  /// Works the same in immersive fullscreen and in the plain feed.
  bool get locked => _locked;

  /// Whether the page is leaving: every item must stop and release its
  /// player at once, never keep playing behind the page returned to.
  bool get stopRequested => _stopRequested;

  /// Whether items must hold paused (a page was pushed over the feed,
  /// e.g. the full series from a clip): pause now, resume on return to
  /// the same feed position instead of stopping for good.
  bool get pauseRequested => _pauseRequested;

  /// Locks the controls.
  void lock() {
    if (_locked) return;
    _locked = true;
    _controlsVisible = false;
    _hideTimer?.cancel();
    notifyListeners();
  }

  /// Unlocks the controls.
  void unlock() {
    if (!_locked) return;
    _locked = false;
    notifyListeners();
  }

  /// The page is leaving (back button, system back, dispose): tell every
  /// item to stop now instead of relying on asynchronous disposal, which
  /// let audio keep playing behind the episode list / previous page.
  void stopAll() {
    if (_stopRequested) return;
    _stopRequested = true;
    notifyListeners();
  }

  /// Holds every item paused while another page covers the feed.
  void pauseAll() {
    if (_pauseRequested) return;
    _pauseRequested = true;
    notifyListeners();
  }

  /// Resumes the feed where it left off.
  void resumeAll() {
    if (!_pauseRequested) return;
    _pauseRequested = false;
    notifyListeners();
  }

  /// Enters immersive fullscreen turned for a [landscape] (or portrait)
  /// video.
  Future<void> enter({required bool landscape}) async {
    _active = true;
    _landscape = landscape;
    _controlsVisible = false;
    _hideTimer?.cancel();
    notifyListeners();
    await (landscape ? ScreenOrientation.landscape() : ScreenOrientation.portrait());
    await SystemUiVisibility.fullscreen();
  }

  /// The current video's orientation changed while fullscreen (swiped to
  /// the next one): turn the screen to match, staying immersive.
  Future<void> retarget({required bool landscape}) async {
    if (!_active || landscape == _landscape) return;
    _landscape = landscape;
    await (landscape ? ScreenOrientation.landscape() : ScreenOrientation.portrait());
    await SystemUiVisibility.fullscreen();
  }

  /// Leaves fullscreen: system bars back, screen forced upright.
  Future<void> exit() async {
    if (!_active) return;
    _active = false;
    _controlsVisible = false;
    _hideTimer?.cancel();
    notifyListeners();
    await SystemUiVisibility.restore();
    await ScreenOrientation.restore(upright: true);
  }

  /// A tap on the picture while fullscreen: show or hide the controls.
  void toggleControls() {
    if (!_active || _locked) return;
    _controlsVisible = !_controlsVisible;
    _armHideTimer();
    notifyListeners();
  }

  /// Keeps the controls up a few more seconds (a control was used).
  void pokeControls() {
    if (!_active || !_controlsVisible) return;
    _armHideTimer();
  }

  void _armHideTimer() {
    _hideTimer?.cancel();
    if (!_controlsVisible) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      _controlsVisible = false;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    if (_active) {
      _active = false;
      unawaited(SystemUiVisibility.restore());
      unawaited(ScreenOrientation.restore(upright: true));
    }
    super.dispose();
  }
}
