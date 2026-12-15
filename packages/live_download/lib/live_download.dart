/// Offline downloads for SwipeWorld (stage 7): a persistent queue over
/// the app transport — direct files resumed with HTTP Range, unencrypted
/// VOD HLS merged segment by segment, and plain text (novel chapters)
/// written to a local file. Encrypted or live HLS is refused honestly
/// instead of producing a fake download.
library;

export 'src/download_engine.dart';
export 'src/hls_playlist.dart';
