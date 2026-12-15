import 'package:flutter/widgets.dart';

/// The logos of the live platforms (3.x `Sites.logoForId`, artwork from
/// liuchuancong/swipe_world), stored in this package as
/// `assets/platforms/<platform id>.png`.
abstract final class PlatformLogos {
  /// The package that holds the images (for [Image.asset]'s `package`).
  static const String package = 'live_ui';

  /// Platforms with a logo of their own.
  static const Set<String> ids = {'bilibili', 'douyin', 'twitch', 'missevan', 'youtube'};

  /// The app logo, shown for any other id.
  static const String fallback = 'assets/platforms/app.png';

  /// Each platform's colour, ARGB: the one place the app takes a platform's
  /// colour from (the local interaction's platform packs, a precious gift's
  /// name in the chat list). It is the main colour of the logo above, so a
  /// logo and the tint around it agree (D08.6): the platform's own brand
  /// value where it has the logo's hue (Twitch's 9146FF, Douyin's FE2C55),
  /// the logo's sampled colour where 3.x's table had another hue (Bilibili's
  /// pink, not its blue). A logo without a colour of its own (Missevan)
  /// keeps 3.x's value.
  static const Map<String, int> colors = {
    'bilibili': 0xFFFB7299,
    'douyin': 0xFFFE2C55,
    'twitch': 0xFF9146FF,
    'missevan': 0xFFF38AAE,
    'youtube': 0xFFFF0000,
  };

  /// The colour of [platformId] (trimmed, any case), ARGB, or null for an
  /// id without a logo of its own.
  static int? colorOf(String platformId) => colors[platformId.trim().toLowerCase()];

  /// The asset of [platformId] (trimmed, any case) inside [package].
  ///
  /// 3.x threw for an id it did not know, so a saved follow of a platform
  /// removed later broke the card menu; here every other id gets the app logo
  /// (3.x already did that for retired platforms).
  static String assetFor(String platformId) {
    final id = platformId.trim().toLowerCase();
    return ids.contains(id) ? 'assets/platforms/$id.png' : fallback;
  }
}

/// A platform's logo.
class PlatformLogo extends StatelessWidget {
  /// The logo of [platformId] at [size] × [size].
  const new(this.platformId, {this.size = 28, super.key});

  /// Platform id (`bilibili`).
  final String platformId;

  /// Width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(PlatformLogos.assetFor(platformId), package: PlatformLogos.package, width: size, height: size);
  }
}
