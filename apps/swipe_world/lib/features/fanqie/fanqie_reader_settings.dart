import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';

/// The reader's paper themes. [follow] takes the app theme's surface and
/// text colors; the rest are fixed paper/ink pairs.
enum FanqiePaper {
  /// Follow the app theme.
  follow,

  /// Plain white paper.
  plain,

  /// Warm parchment.
  parchment,

  /// Soft green eye-care paper.
  eyeCare,

  /// Dark night paper.
  night;

  /// Paper color in [context], from the theme's colour roles (UI.md
  /// §5.2): plain is the lightest surface, parchment and eye-care take
  /// the warm/cool container tones, night inverts the surface.
  Color background(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (this) {
      FanqiePaper.follow => scheme.surface,
      FanqiePaper.plain => scheme.surfaceContainerLowest,
      FanqiePaper.parchment => scheme.tertiaryContainer,
      FanqiePaper.eyeCare => scheme.secondaryContainer,
      FanqiePaper.night => scheme.inverseSurface,
    };
  }

  /// Ink color in [context], paired with [background].
  Color foreground(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (this) {
      FanqiePaper.follow || FanqiePaper.plain => scheme.onSurface,
      FanqiePaper.parchment => scheme.onTertiaryContainer,
      FanqiePaper.eyeCare => scheme.onSecondaryContainer,
      FanqiePaper.night => scheme.onInverseSurface,
    };
  }

  /// Whether the paper is dark (chrome follows it).
  bool get isDark => this == FanqiePaper.night;
}

/// Reader typography choices, persisted as one local JSON setting.
class FanqieReaderSettings {
  /// Creates settings; values are clamped to their usable ranges.
  new({double fontSize = 18, double lineHeight = 1.7, this.paper = FanqiePaper.parchment, this.indent = true})
    : fontSize = fontSize.clamp(minFontSize, maxFontSize),
      lineHeight = lineHeight.clamp(minLineHeight, maxLineHeight);

  /// Settings from stored JSON; anything unusable falls back per field.
  factory fromJson(Map<String, Object?> json) => FanqieReaderSettings(
    fontSize: (json['fontSize'] as num?)?.toDouble() ?? 18,
    lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.7,
    paper: FanqiePaper.values.where((paper) => paper.name == json['paper']).firstOrNull ?? FanqiePaper.parchment,
    indent: json['indent'] != false,
  );

  /// Smallest font size offered.
  static const double minFontSize = 14;

  /// Largest font size offered.
  static const double maxFontSize = 28;

  /// Tightest line height offered (multiple of the font size).
  static const double minLineHeight = 1.3;

  /// Loosest line height offered (multiple of the font size).
  static const double maxLineHeight = 2.2;

  /// Body font size in logical pixels.
  final double fontSize;

  /// Line height as a multiple of [fontSize].
  final double lineHeight;

  /// Paper theme.
  final FanqiePaper paper;

  /// Whether paragraphs start with a two-character first-line indent.
  final bool indent;

  /// A copy with the given fields replaced.
  FanqieReaderSettings copyWith({double? fontSize, double? lineHeight, FanqiePaper? paper, bool? indent}) =>
      FanqieReaderSettings(
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
        paper: paper ?? this.paper,
        indent: indent ?? this.indent,
      );

  /// The stored JSON form.
  Map<String, Object?> toJson() => {
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'paper': paper.name,
    'indent': indent,
  };
}

/// The persisted reader settings (device-local; backups do not carry it).
const JsonSetting fanqieReaderSetting = JsonSetting(
  'fanqieReaderSettings',
  section: 'read',
  defaultValue: {},
  scope: SettingScope.local,
);

/// Loads the persisted reader settings.
FanqieReaderSettings loadFanqieReaderSettings(WidgetRef ref) =>
    FanqieReaderSettings.fromJson(ref.read(storeProvider).settings.get(fanqieReaderSetting));

/// Persists [settings] as the reader settings.
Future<void> saveFanqieReaderSettings(WidgetRef ref, FanqieReaderSettings settings) =>
    ref.read(storeProvider).settings.set(fanqieReaderSetting, settings.toJson());
