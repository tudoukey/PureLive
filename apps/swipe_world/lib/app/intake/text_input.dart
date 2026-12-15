import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/routes/app_navigator.dart';
import 'package:swipe_world/shared/links/input_intake.dart';

/// Creates feature-neutral text actions over application services.
typedef TextInputFactory = TextInputIntake Function({
  required BuildContext context,
  required Future<void> Function(LiveRoom room) openRoom,
  required ValueChanged<String> notify,
  Future<bool> Function(Uri uri)? openExternal,
});

/// Shared composition used by explicit phone, desktop and TV search.
final textInputFactoryProvider = Provider<TextInputFactory>((ref) {
  final services = ref.watch(appServicesProvider);
  final sites = ref.watch(sitesProvider);
  return ({required context, required openRoom, required notify, openExternal}) => createTextInputIntake(
    services: services,
    sites: sites,
    context: context,
    openRoom: openRoom,
    notify: notify,
    openExternal: openExternal,
  );
});

/// Creates the same intake for system composition without a widget ref.
TextInputIntake createTextInputIntake({
  required AppServices services,
  required BuildContext context,
  required Future<void> Function(LiveRoom room) openRoom,
  required ValueChanged<String> notify,
  SiteRegistry? sites,
  Future<bool> Function(Uri uri)? openExternal,
}) => TextInputIntake(
  links: LinkParser(sites ?? services.sites, services.http),
  openRoom: openRoom,
  notify: notify,
  resource: (intent, cancel) => _resource(context, intent, cancel, openExternal ?? AppNavigator.openExternal),
);

/// Offers a recognized clipboard location without making a platform request.
Future<bool> offerClipboardLink(BuildContext context) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        key: const ValueKey('clipboard-link-prompt'),
        title: i18n('input_link_title'),
        message: i18n('clipboard_link_detected'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.of(context).pop(false)),
          DialogActionButton(
            key: const ValueKey('clipboard-link-open'),
            label: i18n('input_link_open'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

enum _Action { browser, keyword }

Future<TextResourceResult> _resource(
  BuildContext context,
  TextInputIntent intent,
  CancelToken cancel,
  Future<bool> Function(Uri uri) external,
) async {
  final location = intent.location!;
  final action = await _choose(context, _Action.values, cancel);
  if (!context.mounted || cancel.isCancelled || action == null) return TextResourceResult.cancelled;
  return switch (action) {
    _Action.keyword => TextResourceResult.keyword,
    _Action.browser => await external(Uri.parse(location)) ? TextResourceResult.opened : TextResourceResult.failed,
  };
}

Future<_Action?> _choose(BuildContext context, List<_Action> actions, CancelToken cancel) async {
  if (!context.mounted || cancel.isCancelled) return null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<_Action>(
    context: context,
    builder: (context) => AppDialog(
      key: const ValueKey('text-input-actions'),
      title: i18n('input_link_title'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final action in actions)
            ListTile(
              key: ValueKey('text-input-action-${action.name}'),
              title: Text(
                i18n(switch (action) {
                  _Action.browser => 'input_link_browser',
                  _Action.keyword => 'input_link_search',
                }),
              ),
              onTap: () => Navigator.of(context).pop(action),
            ),
        ],
      ),
      actions: [DialogCancelButton(onPressed: () => Navigator.of(context).pop())],
    ),
  );
  unawaited(
    cancel.whenCancelled.then((_) {
      if (navigator.mounted && route.isActive) navigator.removeRoute(route);
    }),
  );
  return await navigator.push(route);
}
