import 'package:meta/meta.dart';

/// One downloadable piece of an HLS media playlist, in play order.
@immutable
final class HlsSegment {
  /// Creates a segment.
  const new({required this.url, this.byteRangeOffset, this.byteRangeLength});

  /// Absolute segment URL.
  final Uri url;

  /// Start offset for `#EXT-X-BYTERANGE`, null for a whole-file segment.
  final int? byteRangeOffset;

  /// Length for `#EXT-X-BYTERANGE`, null for a whole-file segment.
  final int? byteRangeLength;
}

/// A parsed HLS playlist: either a master (variant URLs) or a media
/// playlist (segments). Only what offline download needs is kept.
@immutable
final class HlsPlaylist {
  /// Creates a playlist.
  const new({
    required this.isMaster,
    this.variantUrl,
    this.segments = const [],
    this.encrypted = false,
    this.live = false,
  });

  /// Whether this was a master playlist; [variantUrl] is the picked
  /// (highest-bandwidth) variant to fetch next.
  final bool isMaster;

  /// The picked variant of a master playlist.
  final Uri? variantUrl;

  /// Segments of a media playlist, init segment (`#EXT-X-MAP`) first.
  final List<HlsSegment> segments;

  /// Whether segments are encrypted (`#EXT-X-KEY` with a real method);
  /// such streams cannot be merged offline and are refused.
  final bool encrypted;

  /// Whether the media playlist has no `#EXT-X-ENDLIST` (a live stream);
  /// refused, it never finishes.
  final bool live;
}

/// Parses [text] fetched from [base] (the final playlist URL, for
/// resolving relative segment/variant URLs). Throws [FormatException]
/// when the text is not an HLS playlist.
HlsPlaylist parseHlsPlaylist(String text, Uri base) {
  final lines = [for (final line in text.split('\n')) line.trim()];
  if (!lines.any((line) => line.startsWith('#EXTM3U'))) {
    throw const FormatException('not an HLS playlist');
  }
  Uri resolve(String value) => base.resolve(value.trim());

  // Master playlist: pick the highest BANDWIDTH variant.
  Uri? bestVariant;
  var bestBandwidth = -1;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
    final bandwidth = int.tryParse(RegExp(r'BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ?? '') ?? 0;
    final next = lines.skip(i + 1).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
    if (next.isNotEmpty && bandwidth >= bestBandwidth) {
      bestBandwidth = bandwidth;
      bestVariant = resolve(next);
    }
  }
  if (bestVariant != null) return HlsPlaylist(isMaster: true, variantUrl: bestVariant);

  var encrypted = false;
  var ended = false;
  final segments = <HlsSegment>[];
  int? rangeOffset;
  int? rangeLength;
  var nextRangeStart = 0;
  for (final line in lines) {
    if (line.startsWith('#EXT-X-KEY')) {
      final method = RegExp('METHOD=([^,]+)').firstMatch(line)?.group(1)?.trim().toUpperCase();
      if (method != null && method != 'NONE') encrypted = true;
    } else if (line.startsWith('#EXT-X-ENDLIST')) {
      ended = true;
    } else if (line.startsWith('#EXT-X-MAP')) {
      final uri = RegExp('URI="([^"]+)"').firstMatch(line)?.group(1);
      if (uri != null && uri.isNotEmpty) segments.add(HlsSegment(url: resolve(uri)));
    } else if (line.startsWith('#EXT-X-BYTERANGE')) {
      final value = line.substring(line.indexOf(':') + 1);
      final parts = value.split('@');
      rangeLength = int.tryParse(parts.first.trim());
      rangeOffset = parts.length > 1 ? int.tryParse(parts[1].trim()) : nextRangeStart;
    } else if (line.isNotEmpty && !line.startsWith('#')) {
      segments.add(HlsSegment(url: resolve(line), byteRangeOffset: rangeOffset, byteRangeLength: rangeLength));
      if (rangeOffset != null && rangeLength != null) nextRangeStart = rangeOffset + rangeLength;
      rangeOffset = null;
      rangeLength = null;
    }
  }
  return HlsPlaylist(isMaster: false, segments: segments, encrypted: encrypted, live: !ended);
}
