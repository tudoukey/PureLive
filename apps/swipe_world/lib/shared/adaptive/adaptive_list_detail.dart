import 'package:flutter/foundation.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// Width breakpoints for the Android tablet layouts (stage 7).
abstract final class AdaptiveBreakpoints {
  /// From this width (dp) a list and its detail sit side by side; below
  /// it the detail opens as its own page, as on a phone. 840 is Material
  /// 3's expanded window class, where a 400 list still leaves a usable
  /// detail pane.
  static const double twoPane = 840;

  /// The list pane's width in the two-pane layout.
  static const double listWidth = 400;

  /// A vertical feed is capped at this width and centred on a wide
  /// screen instead of stretching the video edge to edge.
  static const double feedMaxWidth = 560;

  /// Whether [width] is wide enough for two panes.
  static bool isTwoPane(double width) => width >= twoPane;
}

/// Two-pane layouts are an Android tablet feature; other platforms keep
/// their existing behaviour untouched.
bool get adaptivePlatformEnabled => defaultTargetPlatform == TargetPlatform.android;

/// Whether a tap should select into the detail pane instead of pushing
/// the detail page: Android and at least [AdaptiveBreakpoints.twoPane]
/// wide. List pages ask this in their open handler; the route stays
/// available on phones and everywhere else.
bool adaptiveTwoPaneActive(BuildContext context) =>
    adaptivePlatformEnabled && AdaptiveBreakpoints.isTwoPane(MediaQuery.sizeOf(context).width);

/// Marks a detail page as embedded in a pane rather than pushed as a
/// route, so its app bar can offer [onClose] instead of popping a route
/// that is not there.
class AdaptiveDetailScope extends InheritedWidget {
  /// Creates the scope.
  const new({required this.onClose, required super.child, super.key});

  /// Clears the selection, returning to the list (or the empty pane).
  final VoidCallback onClose;

  /// The scope above [context], or null when the page is a real route.
  static AdaptiveDetailScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdaptiveDetailScope>();

  @override
  bool updateShouldNotify(AdaptiveDetailScope oldWidget) => onClose != oldWidget.onClose;
}

/// The app bar leading button for a detail page: null on a pushed route
/// (the implicit back button), a back button that clears the selection
/// when embedded in a pane.
Widget? adaptiveDetailLeading(BuildContext context) {
  final scope = AdaptiveDetailScope.maybeOf(context);
  if (scope == null) return null;
  return IconButton(
    key: const ValueKey('adaptive-detail-close'),
    icon: const Icon(AppIcons.back),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: scope.onClose,
  );
}

/// A list with its detail: side by side from
/// [AdaptiveBreakpoints.twoPane] on Android, otherwise the list alone
/// (the detail is pushed as a route by the caller). If a selection
/// exists and the window narrows below the breakpoint, the detail takes
/// the whole body and back clears the selection, so rotating a tablet
/// never loses the open item.
class AdaptiveListDetail extends StatelessWidget {
  /// Creates the layout.
  const new({
    required this.list,
    required this.detail,
    required this.onCloseDetail,
    this.placeholder,
    this.listWidth = AdaptiveBreakpoints.listWidth,
    this.enabled,
    super.key,
  });

  /// The list pane (always built in the two-pane layout).
  final Widget list;

  /// The selected detail, reusing the same page widget the route
  /// pushes, or null when nothing is selected.
  final Widget? detail;

  /// Clears the selection.
  final VoidCallback onCloseDetail;

  /// Shown in the detail pane before anything is selected; defaults to
  /// a centred hint.
  final Widget? placeholder;

  /// The list pane's width when wide.
  final double listWidth;

  /// Overrides the Android-only gate (tests).
  final bool? enabled;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    // The pane already sits below the list page's app bar, so the
    // embedded detail must not reserve the status-bar inset again.
    final embedded = detail == null
        ? null
        : MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: AdaptiveDetailScope(onClose: onCloseDetail, child: detail),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = (enabled ?? adaptivePlatformEnabled) && AdaptiveBreakpoints.isTwoPane(constraints.maxWidth);
        if (!wide) {
          if (embedded == null) return list;
          return PopScope<Object?>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) onCloseDetail();
            },
            child: embedded,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(key: const ValueKey('adaptive-list-pane'), width: listWidth, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              key: const ValueKey('adaptive-detail-pane'),
              child: embedded ?? placeholder ?? const _AdaptivePlaceholder(),
            ),
          ],
        );
      },
    );
  }
}

class _AdaptivePlaceholder extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.vodCatalog, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(i18n('adaptive_select_item'), style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Caps a vertical feed at [AdaptiveBreakpoints.feedMaxWidth] and
/// centres it on a wide Android screen; a plain pass-through on phones
/// and other platforms.
class AdaptiveFeedFrame extends StatelessWidget {
  /// Creates the frame.
  const new({required this.child, this.enabled, super.key});

  /// The feed.
  final Widget child;

  /// Overrides the Android-only gate (tests).
  final bool? enabled;

  @override
  Widget build(BuildContext context) {
    if (!(enabled ?? adaptivePlatformEnabled)) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!AdaptiveBreakpoints.isTwoPane(constraints.maxWidth)) return child;
        return Center(
          child: SizedBox(
            key: const ValueKey('adaptive-feed-frame'),
            width: AdaptiveBreakpoints.feedMaxWidth,
            child: child,
          ),
        );
      },
    );
  }
}
