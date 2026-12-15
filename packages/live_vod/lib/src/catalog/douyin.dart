import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:vod_douyin/vod_douyin.dart';

/// Douyin ordinary-video catalog backed by the local rust-core gateway.
///
/// Replaces the former hidden-WebView snapshot scraper: categories and
/// pages come from the gateway's signed Web API client (`vod_douyin`),
/// with real continuation instead of a single 40-card snapshot. Account
/// cookies live inside the core; this adapter never sees them.
final class DouyinVideoCatalog implements VideoCatalogSource, PublicVideoSource {
  /// Creates the catalog over a gateway client provider, so the app can
  /// start the native core lazily on first use.
  new({required this._client});

  final DouyinGatewayClient Function() _client;
  List<VideoCatalogCategory>? _categories;

  static final RegExp _idPattern = RegExp(r'^[0-9]{10,20}$');

  @override
  String get site => SiteIds.douyin;

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    if (_categories case final cached?) return cached;
    final picks = await _guard(() => _client().picks(reset: true));
    return _categories = [
      VideoCatalogCategory(site: site, id: 'feed', name: '推荐'),
      for (final tab in picks.tabs) VideoCatalogCategory(site: site, id: 'picks:${tab.id}', name: tab.name),
    ];
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.id == 'feed') {
      final items = await _guard(() => _client().feed());
      return VideoCatalogPage([for (final v in items) _catalogVideo(v)], hasMore: true);
    }
    final tab = int.tryParse(category.id.replaceFirst('picks:', '')) ?? 0;
    final picks = await _guard(() => _client().picks(tab: tab, page: page, reset: page <= 1));
    return VideoCatalogPage(
      [for (final v in picks.items) _catalogVideo(v)],
      // The gateway pages picks by index; an empty page ends the list.
      hasMore: picks.items.isNotEmpty,
      nextCursor: '${page + 1}',
    );
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    if (!_idPattern.hasMatch(video.id)) throw NotFound(site, 'invalid aweme id');
    final resolved = await _guard(() => _client().video(video.id));
    if (resolved.id != video.id) throw ApiChanged(site, 'detail id mismatch');
    final renditions = resolved.qualities.isNotEmpty
        ? resolved.qualities
        : [DyQuality(name: '默认', playUrl: resolved.playUrl)];
    final qualities = <PublicVideoQuality>[];
    for (final rendition in renditions) {
      if (!_isHttps(rendition.playUrl)) continue;
      final proxy = await _guard(() => _client().playProxyUrl(rendition.playUrl));
      qualities.add(PublicVideoQuality(id: rendition.name, label: rendition.name, url: proxy));
    }
    if (qualities.isEmpty) throw StreamUnavailable(site, 'no playable rendition');
    return [
      PublicVideoPart(
        id: '${video.id}:1',
        title: resolved.desc.isEmpty ? video.title : resolved.desc,
        duration: Duration(milliseconds: resolved.durationMs),
        qualities: qualities,
      ),
    ];
  }

  CatalogVideo _catalogVideo(DyVideo v) => CatalogVideo(
    site: site,
    id: v.id,
    title: v.desc,
    video: PublicWebVideo(
      site: site,
      id: v.id,
      title: v.desc,
      cover: v.cover,
      authorId: v.authorId,
      author: v.author,
      duration: Duration(milliseconds: v.durationMs),
      publishedAt: v.createdAtMs > 0 ? DateTime.fromMillisecondsSinceEpoch(v.createdAtMs) : null,
    ),
    cover: v.cover,
    author: v.author,
    duration: Duration(milliseconds: v.durationMs),
    publishedAt: v.createdAtMs > 0 ? DateTime.fromMillisecondsSinceEpoch(v.createdAtMs) : null,
  );

  bool _isHttps(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.userInfo.isEmpty && uri.host.isNotEmpty;
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DouyinGatewayException catch (e) {
      throw switch (e.status) {
        401 => NeedsLogin(site, e.message),
        403 || 429 => RiskControl(site, detail: e.message),
        404 => NotFound(site, e.message),
        _ => ApiChanged(site, e.message),
      };
    }
  }
}
