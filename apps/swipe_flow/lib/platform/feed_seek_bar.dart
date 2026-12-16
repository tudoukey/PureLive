import 'dart:async';

import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/shared/rooms/archive/archive_time.dart';

/// Draggable progress bar for the vertical feeds (Douyin, Hongguo):
/// played and buffered tracks along the bottom edge, tap or horizontal
/// drag to seek, the target time shown while dragging and applied on
/// release. The horizontal drag recognizer wins over the vertical page
/// swipe for sideways movement and never claims a vertical one, and the
/// opaque hit area keeps taps off the pause / double-tap-like layer
/// underneath. Hidden entirely while the controls are locked (the pages
/// simply do not build it then).
class FeedSeekBar extends StatefulWidget {
  /// Creates the bar for [session]; [fallbackDuration] (the feed item's
  /// declared length) shows the bar before the engine reports its own.
  /// [showTimes] keeps the current/total labels up (fullscreen controls);
  /// otherwise they appear only while dragging. [onInteract] keeps the
  /// fullscreen control layer awake while scrubbing.
  const new({
    required this.session,
    this.fallbackDuration = Duration.zero,
    this.showTimes = false,
    this.onInteract,
    super.key,
  });

  /// The playback session to show and seek.
  final PlaybackSession session;

  /// Declared duration used until the engine reports one.
  final Duration fallbackDuration;

  /// Whether the time labels stay visible without dragging.
  final bool showTimes;

  /// Called on every scrub interaction.
  final VoidCallback? onInteract;

  @override
  State<FeedSeekBar> createState() => _FeedSeekBarState();
}

class _FeedSeekBarState extends State<FeedSeekBar> {
  /// Drag target as a fraction of the duration, null when not dragging.
  double? _dragFraction;

  double _fractionAt(double dx, double width) => width <= 0 ? 0 : (dx / width).clamp(0, 1).toDouble();

  void _seekTo(double fraction, Duration duration) {
    final target = Duration(milliseconds: (duration.inMilliseconds * fraction).round());
    unawaited(widget.session.seek(target));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: widget.session.states,
      initialData: widget.session.state,
      builder: (context, snapshot) {
        final state = snapshot.data ?? widget.session.state;
        final duration = state.duration > Duration.zero ? state.duration : widget.fallbackDuration;
        if (duration <= Duration.zero) return const SizedBox.shrink();
        final totalMs = duration.inMilliseconds;
        final played = (state.position.inMilliseconds / totalMs).clamp(0, 1).toDouble();
        final buffered = (state.buffered.inMilliseconds / totalMs).clamp(0, 1).toDouble();
        final dragging = _dragFraction != null;
        final shown = _dragFraction ?? played;
        final shownTime = Duration(milliseconds: (totalMs * shown).round());
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                widget.onInteract?.call();
                _seekTo(_fractionAt(details.localPosition.dx, width), duration);
              },
              onHorizontalDragStart: (details) {
                widget.onInteract?.call();
                setState(() => _dragFraction = _fractionAt(details.localPosition.dx, width));
              },
              onHorizontalDragUpdate: (details) {
                widget.onInteract?.call();
                setState(() => _dragFraction = _fractionAt(details.localPosition.dx, width));
              },
              onHorizontalDragEnd: (_) {
                final fraction = _dragFraction;
                setState(() => _dragFraction = null);
                if (fraction != null) _seekTo(fraction, duration);
              },
              onHorizontalDragCancel: () => setState(() => _dragFraction = null),
              child: SizedBox(
                height: 36,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (dragging || widget.showTimes)
                      Positioned(
                        left: 12,
                        right: 12,
                        top: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              vodTime(shownTime),
                              style: TextStyle(
                                color: OnVideoColors.foreground,
                                fontSize: dragging ? 15 : 12,
                                fontWeight: dragging ? FontWeight.w600 : FontWeight.normal,
                                shadows: const [Shadow(color: OnVideoColors.ground, blurRadius: 4)],
                              ),
                            ),
                            Text(
                              vodTime(duration),
                              style: const TextStyle(
                                color: OnVideoColors.secondary,
                                fontSize: 12,
                                shadows: [Shadow(color: OnVideoColors.ground, blurRadius: 4)],
                              ),
                            ),
                          ],
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 6,
                      child: SizedBox(
                        height: dragging ? 5 : 3,
                        child: Stack(
                          children: [
                            const Positioned.fill(child: ColoredBox(color: OnVideoColors.track)),
                            Positioned.fill(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: buffered,
                                child: const ColoredBox(color: OnVideoColors.disabled),
                              ),
                            ),
                            Positioned.fill(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: shown,
                                child: const ColoredBox(color: OnVideoColors.active),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: (width * shown - (dragging ? 7 : 5)).clamp(0, width - (dragging ? 14 : 10)),
                      bottom: dragging ? 1.5 : 3.5,
                      child: Container(
                        width: dragging ? 14 : 10,
                        height: dragging ? 14 : 10,
                        decoration: const BoxDecoration(
                          color: OnVideoColors.active,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
