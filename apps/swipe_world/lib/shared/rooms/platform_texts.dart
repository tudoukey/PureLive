import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// A platform-specific public fallback notice without guessing login expiry.
String cookieRecoveryMessage(String site) => i18n('twitch_cookie_expired');

// Words the adapters write for users in Chinese (notices, explanations, the
// areas and qualities they name themselves, chat notices), shown in the
// interface language (Z05.2). 3.x's adapters called `i18n`; `live_core` and
// `live_danmaku` have no translations, so they keep writing Chinese (what
// follows, backups and recordings store) and the app swaps each known text
// for its key's text when it shows it. The Chinese text of every key equals
// the adapter's constant (test/shared/platform_texts_test.dart), so the
// Chinese interface is unchanged.

/// Notice and chat lines the adapters write, by their Chinese text. A text
/// with `{value}` stands for the line built with a value there.
final Map<String, String> platformLineKeys = {
  // Room notices: restrictions and what the figures mean.
  YouTubeApi.chatNotice: 'youtube_chat_notice',
  // Chat notices the danmaku connections write themselves.
  BilibiliDanmakuProtocol.cutOffNotice: 'bilibili_cut_off_notice',
  BilibiliDanmakuProtocol.warningNotice: 'bilibili_warning_notice',
  MissevanDanmakuProtocol.globalPkLines['finish']!: 'missevan_global_pk_finish',
  MissevanDanmakuProtocol.globalPkLines['match_fail']!: 'missevan_global_pk_match_fail',
  MissevanDanmakuProtocol.globalPkLines['match_ready']!: 'missevan_global_pk_match_ready',
  MissevanDanmakuProtocol.globalPkLines['match_skip']!: 'missevan_global_pk_match_skip',
  MissevanDanmakuProtocol.globalPkLines['match_start']!: 'missevan_global_pk_match_start',
  MissevanDanmakuProtocol.globalPkLines['match_success']!: 'missevan_global_pk_match_success',
  MissevanDanmakuProtocol.globalPkResults[0]!: 'missevan_global_pk_lost',
  MissevanDanmakuProtocol.globalPkResults[1]!: 'missevan_global_pk_won',
  MissevanDanmakuProtocol.globalPkResults[2]!: 'missevan_global_pk_drawn',
  MissevanDanmakuProtocol.pkLines['invite_refuse']!: 'missevan_pk_invite_declined',
  MissevanDanmakuProtocol.pkLines['match_start']!: 'missevan_pk_match_start',
  MissevanDanmakuProtocol.pkLines['match_success']!: 'missevan_pk_match_success',
  MissevanDanmakuProtocol.pkResults[0]!: 'missevan_pk_lost',
  MissevanDanmakuProtocol.pkResults[1]!: 'missevan_pk_won',
  MissevanDanmakuProtocol.pkResults[2]!: 'missevan_pk_drawn',
  TwitchDanmakuProtocol.cookieExpiredNotice.message: 'twitch_cookie_expired_notice',
};

/// Area and category names the adapters give themselves (translated from
/// the platform's codes or language), by platform. Names the platforms give
/// in Chinese (the domestic platforms' areas) are theirs and stay.
final Map<String, Map<String, String>> platformAreaKeys = {};

/// Quality names the adapters give (`LiveQualityLabel`'s shared names and
/// the adapters' own), by their Chinese text. A name such as `原画 · FLV`
/// is shown part by part.
final Map<String, String> qualityNameKeys = {
  '1080P 高清': 'quality_name_1080p',
  '2K 超清': 'quality_name_2k',
  '360P 极速': 'quality_name_360p',
  '480P 流畅': 'quality_name_480p',
  '720P 清晰': 'quality_name_720p',
  YouTubeApi.dashAutoLabel: 'youtube_quality_dash_auto',
  YouTubeApi.hlsAutoLabel: 'youtube_quality_hls_auto',
  '低清': 'quality_name_low',
  '原画': 'quality_name_original',
  '杜比': 'quality_name_dolby',
  '标准': 'quality_name_standard',
  '标清': 'quality_name_sd',
  '流畅': 'quality_name_smooth',
  '蓝光': 'quality_name_bluray',
  '自动': 'quality_name_auto',
  '超清': 'quality_name_super_hd',
  '高清': 'quality_name_hd',
  '高码率': 'quality_name_high_bitrate',
  '默认': 'quality_name_default',
};

/// The lines with a value: a pattern of the line and the key.
final List<(RegExp, String)> _templates = [
  for (final MapEntry(key: text, value: key) in platformLineKeys.entries)
    if (text.contains('{value}'))
      (RegExp('^${RegExp.escape(text).replaceAll(RegExp.escape('{value}'), '(.+)')}\$'), key),
];

/// [text] (a room's notice, a chat notice) in the interface language: each
/// line an adapter wrote is shown in its translation, the platform's own
/// lines as they are.
String platformNotice(String text) => text.split('\n').map(_line).join('\n');

String _line(String line) {
  if (platformLineKeys[line] case final key?) return i18n(key);
  for (final (pattern, key) in _templates) {
    if (pattern.firstMatch(line) case final match?) return i18n(key, args: {'value': match.group(1)!});
  }
  return line;
}

/// The area of a room of [platform] worth showing next to the platform's
/// name: trimmed (A07.21).
String roomAreaShown(String platform, String? area) => area?.trim() ?? '';

/// The area or category [name] of [platform] in the interface language,
/// when the adapter named it; else as it is.
String platformAreaName(String platform, String name) {
  final key = platformAreaKeys[platform.trim().toLowerCase()]?[name.trim()];
  return key == null ? name : i18n(key);
}

/// The label of a quality entry in a menu: its name in the interface
/// language, the gateway hint when only the signed-out gateway can serve it,
/// and `?` while the platform did not confirm it.
String platformQualityLabel(LivePlayQuality quality) =>
    '${platformQualityName(quality.quality)}'
    '${quality.gateway ? ' · ${i18n('quality_gateway')}' : ''}'
    '${quality.isPlaybackUnconfirmed ? '?' : ''}';

/// The quality [name] in the interface language: a shared name or one an
/// adapter gave, part by part (`原画 · FLV`); others as they are.
String platformQualityName(String name) {
  if (qualityNameKeys[name] case final key?) return i18n(key);
  if (!name.contains(' · ')) return name;
  return name
      .split(' · ')
      .map((part) => qualityNameKeys[part] == null ? part : i18n(qualityNameKeys[part]!))
      .join(' · ');
}
