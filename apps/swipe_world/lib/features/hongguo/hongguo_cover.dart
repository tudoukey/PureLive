import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/hongguo_gateway.dart';

/// A Hongguo cover fetched through the bridge image proxy (the CDN wants
/// headers a plain network image cannot send).
class HongguoCover extends ConsumerStatefulWidget {
  /// Creates a cover for [url].
  const new({required this.url, super.key});

  /// Cover URL from the gateway.
  final String url;

  @override
  ConsumerState<HongguoCover> createState() => _HongguoCoverState();
}

class _HongguoCoverState extends ConsumerState<HongguoCover> {
  ({Uri uri, Map<String, String> headers})? _request;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  @override
  void didUpdateWidget(HongguoCover old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _request = null;
      unawaited(_resolve());
    }
  }

  Future<void> _resolve() async {
    if (widget.url.isEmpty) return;
    try {
      final request = await ref.read(hongguoGatewayProvider).imageRequest(widget.url);
      if (mounted) setState(() => _request = request);
    } on Object {
      // The placeholder stays; reopening retries.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_request case final request?) {
      return Image.network(
        request.uri.toString(),
        headers: request.headers,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const ColoredBox(color: OnVideoColors.scrim),
      );
    }
    return const ColoredBox(color: OnVideoColors.scrim);
  }
}
