import 'package:material_ui/material_ui.dart';
import 'package:swipe_flow/shared/film_marks.dart';
import 'package:vod_tvbox/vod_tvbox.dart';

/// Local-mark item id of a vod (site-scoped).
String tvboxItemId(TvBoxVod vod) => '${vod.siteKey}:${vod.id}';

/// Local-mark payload of a vod. The site's api/ext ride along so a
/// followed item still opens after the subscription changes; headers
/// (possible credentials) never do.
Map<String, Object?> tvboxVodPayload(TvBoxSite site, TvBoxVod vod) => {
  'siteKey': site.key,
  'siteName': site.name,
  'siteType': site.type.value,
  'siteApi': site.api,
  'siteExt': site.ext,
  'sitePlayUrl': site.playUrl,
  'id': vod.id,
  'title': vod.title,
  'coverUrl': vod.coverUrl,
  'remarks': vod.remarks,
  'year': vod.year,
};

/// The site and vod rebuilt from a local-mark payload.
({TvBoxSite site, TvBoxVod vod}) tvboxFromPayload(Map<String, Object?> json) {
  final site = TvBoxSite(
    key: '${json['siteKey'] ?? ''}',
    name: '${json['siteName'] ?? ''}',
    type: TvBoxSiteType.fromValue((json['siteType'] as num?)?.toInt() ?? -1),
    api: '${json['siteApi'] ?? ''}',
    ext: '${json['siteExt'] ?? ''}',
    playUrl: '${json['sitePlayUrl'] ?? ''}',
  );
  final vod = TvBoxVod(
    siteKey: site.key,
    siteName: site.name,
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    coverUrl: '${json['coverUrl'] ?? ''}',
    remarks: '${json['remarks'] ?? ''}',
    year: '${json['year'] ?? ''}',
  );
  return (site: site, vod: vod);
}

/// One vod poster card.
class TvBoxVodCard extends StatelessWidget {
  /// Creates a card.
  const new({required this.vod, required this.onTap, super.key});

  /// The vod.
  final TvBoxVod vod;

  /// Opens the vod.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilmCard(
      title: vod.title,
      subtitle: [
        if (vod.score.isNotEmpty) vod.score,
        if (vod.remarks.isNotEmpty) vod.remarks,
        if (vod.year.isNotEmpty) vod.year,
      ].join(' · '),
      coverUrl: vod.coverUrl,
      coverHeaders: vod.coverHeaders,
      onTap: onTap,
    );
  }
}
