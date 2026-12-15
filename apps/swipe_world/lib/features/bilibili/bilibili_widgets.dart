import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/bilibili_gateway.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

/// A Bilibili cover/avatar fetched through the core image proxy (the CDN
/// wants headers a plain network image cannot send).
class BilibiliImage extends ConsumerStatefulWidget {
  /// Creates an image for [url].
  const new({required this.url, super.key});

  /// Image URL from the gateway.
  final String url;

  @override
  ConsumerState<BilibiliImage> createState() => _BilibiliImageState();
}

class _BilibiliImageState extends ConsumerState<BilibiliImage> {
  ({Uri uri, Map<String, String> headers})? _request;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  @override
  void didUpdateWidget(BilibiliImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _request = null;
      unawaited(_resolve());
    }
  }

  Future<void> _resolve() async {
    if (widget.url.isEmpty) return;
    try {
      final request = await ref.read(bilibiliGatewayProvider).imageRequest(widget.url);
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

/// A count as Bilibili words it (1.2万 / 3.4亿).
String biliCount(int count) {
  if (count >= 100000000) return '${(count / 100000000).toStringAsFixed(1)}亿';
  if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}万';
  return '$count';
}

/// A duration as `mm:ss` (or `h:mm:ss`).
String biliDuration(int durationMs) {
  final seconds = durationMs ~/ 1000;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
  return seconds >= 3600 ? '${seconds ~/ 3600}:${rest.padLeft(5, '0')}' : rest;
}

/// One video card: cover with duration, title, UP and play count.
class BilibiliVideoCard extends StatelessWidget {
  /// Creates a card.
  const new({required this.video, required this.onTap, super.key});

  /// The video.
  final BiliVideo video;

  /// Opens the video.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 10,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BilibiliImage(url: video.cover),
                  if (video.durationMs > 0)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: OnVideoColors.scrim, borderRadius: BorderRadius.circular(4)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          child: Text(
                            biliDuration(video.durationMs),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: OnVideoColors.foreground),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            [if (video.author.isNotEmpty) video.author, if (video.view > 0) biliCount(video.view)].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// A two-column video grid with an optional load-more row.
class BilibiliVideoGrid extends StatelessWidget {
  /// Creates a grid.
  const new({required this.videos, required this.onTap, this.hasMore = false, this.onMore, super.key});

  /// The videos.
  final List<BiliVideo> videos;

  /// Opens a video.
  final void Function(BiliVideo video) onTap;

  /// Whether more pages exist.
  final bool hasMore;

  /// Loads the next page; null disables the button while loading.
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 1.05,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: videos.length,
            itemBuilder: (context, index) => BilibiliVideoCard(video: videos[index], onTap: () => onTap(videos[index])),
          ),
        ),
        if (hasMore)
          SliverToBoxAdapter(
            child: TextButton(onPressed: onMore, child: Text(i18n('load_more'))),
          ),
      ],
    );
  }
}

/// A centred error with a retry button.
class BilibiliErrorView extends StatelessWidget {
  /// Creates the view.
  const new({required this.message, required this.onRetry, super.key});

  /// Error text from the gateway.
  final String message;

  /// Retries the load.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: Text(i18n('retry'))),
          ],
        ),
      ),
    );
  }
}

/// The gateway error text of [error].
String biliErrorText(Object error) => error is BilibiliGatewayException ? error.message : '$error';
