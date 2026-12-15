import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:vod_renren/src/flex.dart';
import 'package:vod_renren/src/models.dart';
import 'package:vod_renren/src/protocol.dart';

/// One HTTP exchange; injectable for tests. [headers] of the result are
/// response headers with lower-cased names; `set-cookie` joins cookies
/// with `\n` when several arrive.
typedef RenrenTransport = Future<({int status, Map<String, String> headers, String body, Uri finalUri})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// Why a Renren request failed.
enum RenrenErrorKind {
  /// Login required (API codes 1024/10032, or a login-gated quality).
  needLogin,

  /// VIP required for the requested quality.
  vipRequired,

  /// Playback restricted on web.
  playRestricted,

  /// Rate limited (HTTP 429 after one retry).
  rateLimited,

  /// QR login code expired (API code 2002).
  qrExpired,

  /// SMS login needs slider captcha verification first.
  captchaRequired,

  /// The captcha verification id was rejected.
  captchaInvalid,

  /// Any other API error envelope.
  api,

  /// Transport-level HTTP failure.
  http,
}

/// A Renren API failure.
final class RenrenException implements Exception {
  /// Creates the exception.
  const new(this.kind, this.message, {this.code = '', this.status = 0});

  /// Failure category.
  final RenrenErrorKind kind;

  /// Human-readable message (server wording when sent).
  final String message;

  /// API error code when the envelope carried one.
  final String code;

  /// HTTP status when relevant.
  final int status;

  @override
  String toString() => 'RenrenException($kind${code.isEmpty ? '' : ' $code'}): $message';
}

final class _Envelope {
  const new({required this.data, required this.recordsTotal});

  final Object? data;
  final int recordsTotal;
}

/// Pure Dart client for the Renren Video web_pc API.
///
/// Browsing, search, detail and comments work signed out (guests get the
/// five-minute preview where the API offers one); favorites, history and
/// full playback need a session from QR/SMS login or an injected token.
/// The client keeps the token and account in memory only — persist
/// [RenrenAccount.token] yourself and pass it back as `token` to restore.
final class RenrenClient {
  /// Creates a client; transport defaults to dart:io.
  new({
    RenrenTransport? transport,
    String apiBase = renrenDefaultApiBase,
    String? fallbackBase,
    String token = '',
    String deviceId = '',
    this.allowHevc = false,
    this.preferAliCdn = false,
    int Function()? nowMillis,
  }) : _transport = transport ?? _ioTransport,
       _apiBase = _trimBase(apiBase),
       _fallbackBase = fallbackBase != null
           ? _trimBase(fallbackBase)
           : (_trimBase(apiBase) == renrenDefaultApiBase ? renrenFallbackApiBase : ''),
       _token = token.trim(),
       _deviceId = deviceId.trim().isEmpty ? _newDeviceUuid() : deviceId.trim(),
       _nowMillis = nowMillis ?? (() => DateTime.now().millisecondsSinceEpoch);

  final RenrenTransport _transport;
  final String _apiBase;
  final String _fallbackBase;
  final int Function() _nowMillis;

  /// Whether to request HEVC streams.
  final bool allowHevc;

  /// Whether to request the direct Alibaba CDN (`retryFlag=3`) upfront.
  final bool preferAliCdn;

  String _token;
  RenrenAccount _account = const RenrenAccount();
  final String _deviceId;
  int _clockOffsetMs = 0;
  int _clockSyncedAtMs = 0;
  int _nextPlayAtMs = 0;

  static String _trimBase(String base) => base.trim().replaceAll(RegExp(r'/+$'), '');

  /// Whether a session token is held.
  bool get loggedIn => _token.isNotEmpty;

  /// Last known signed-in account.
  RenrenAccount get currentAccount => _account;

  /// Device id sent as aliId/deviceId/umid; persist it for a stable
  /// identity across runs.
  String get deviceId => _deviceId;

  /// Headers the media CDN requires for stream and image URLs.
  Map<String, String> get mediaHeaders => {'Referer': renrenWebReferer, 'User-Agent': renrenUserAgent};

  // ---------------------------------------------------------- discovery

  /// Top-level home navigation channels.
  Future<List<RenrenChannel>> categories() async {
    final env = await _doApi('GET', '/m-station/app/category');
    return [
      for (final raw in flexList(env.data))
        if (flexMap(raw) case final Map<String, Object?> map)
          if (flexStr(map['name']).isNotEmpty)
            RenrenChannel(
              id: flexStr(map['id']),
              name: flexStr(map['name']),
              position: firstNonEmpty([flexStr(map['target']), 'CHANNEL_INDEX']),
              target: flexStr(map['target']),
            ),
    ];
  }

  /// One page of banners and curated shelves for a channel [position].
  Future<RenrenHomePage> homePage({String position = 'CHANNEL_INDEX', int page = 1}) async {
    final pos = firstNonEmpty([position, 'CHANNEL_INDEX']);
    final pageNum = page < 1 ? 1 : page;
    final env = await _doApi(
      'GET',
      '/m-station/app/page',
      query: {'position': pos, 'pageNum': '$pageNum', 'personalRecommend': '0'},
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final banners = <RenrenBanner>[];
    for (final raw in flexList(payload['bannerTop'])) {
      final banner = flexMap(raw);
      if (banner == null) continue;
      final title = firstNonEmpty([flexStr(banner['name']), flexStr(banner['filmTitle']), flexStr(banner['title'])]);
      final cover = normalizeRenrenImageUrl(
        firstNonEmpty([
          flexStr(banner['webImgUrl']),
          flexStr(banner['imgUrl']),
          flexStr(banner['cover']),
          flexStr(banner['mobileImgUrl']),
        ]),
      );
      if (title.isEmpty && cover.isEmpty) continue;
      final rawTitle = flexStr(banner['title']);
      banners.add(
        RenrenBanner(
          id: flexStr(banner['id']),
          dramaId: _bannerDramaId(banner),
          title: title,
          subtitle: rawTitle.isNotEmpty && rawTitle != title ? rawTitle : flexStr(banner['filmSubtitle']),
          coverUrl: cover,
        ),
      );
    }
    RenrenInfoFlow? flow;
    final sections = <RenrenSection>[];
    for (final raw in flexList(payload['sections'])) {
      final section = flexMap(raw);
      if (section == null) continue;
      final sectionType = flexStr(section['sectionType']);
      if (sectionType == 'INFO_FLOW' || sectionType == 'PLAYLET_INFO_FLOW') {
        flow = RenrenInfoFlow(
          componentId: flexStr(section['id']),
          name: flexStr(section['name']),
          playlet: sectionType == 'PLAYLET_INFO_FLOW',
        );
        continue;
      }
      final items = <RenrenDrama>[];
      final seen = <String>{};
      void addDrama(RenrenDrama drama) {
        if (drama.id.isEmpty || drama.title.isEmpty || !seen.add(drama.id)) return;
        items.add(drama);
      }

      for (final rawItem in flexList(section['sectionContents'])) {
        final item = flexMap(rawItem);
        if (item == null) continue;
        final series = flexList(item['series']);
        if (series.isNotEmpty) {
          for (final entry in series) {
            if (flexMap(entry) case final Map<String, Object?> map) addDrama(RenrenDrama.fromJson(map));
          }
        } else {
          addDrama(RenrenDrama.fromJson(item));
        }
      }
      for (final key in ['content', 'dramaList']) {
        for (final entry in flexList(section[key])) {
          if (flexMap(entry) case final Map<String, Object?> map) addDrama(RenrenDrama.fromJson(map));
        }
      }
      if (items.isEmpty) continue;
      sections.add(RenrenSection(id: flexStr(section['id']), name: flexStr(section['name']), items: items));
    }
    return RenrenHomePage(
      banners: banners,
      sections: sections,
      flow: flow,
      page: pageNum,
      hasMore: !flexBool(payload['isEnd']) && sections.isNotEmpty,
    );
  }

  static String _bannerDramaId(Map<String, Object?> banner) {
    final dramaId = flexStr(banner['dramaId']);
    if (dramaId.isNotEmpty) return dramaId;
    final target = flexStr(banner['targetUrl']);
    if (target.isNotEmpty && RegExp(r'^\d+$').hasMatch(target)) return target;
    final redirect = flexStr(banner['redirectUrl']);
    if (redirect.isNotEmpty) {
      final uri = Uri.tryParse(redirect);
      final fromQuery = firstNonEmpty([uri?.queryParameters['seasonId'] ?? '', uri?.queryParameters['dramaId'] ?? '']);
      if (fromQuery.isNotEmpty) return fromQuery;
    }
    if (flexStr(banner['type']).toLowerCase() == 'season' && target.isNotEmpty) return target;
    return '';
  }

  /// One batch of a channel's 猜你喜欢 [flow] starting at [position].
  Future<RenrenFlowPage> recommendFlow(RenrenInfoFlow flow, {int position = 0}) async {
    const pageSize = 20;
    final start = position < 0 ? 0 : position;
    final env = await _doApi(
      'GET',
      '/m-station/group/recommend',
      query: {
        'position': '$start',
        'pageSize': '$pageSize',
        'componentId': flow.componentId,
        if (flow.playlet) 'componentType': 'PLAYLET_INFO_FLOW' else 'onlyDrama': 'true',
      },
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final content = flexList(payload['content']);
    final items = <RenrenDrama>[];
    for (final raw in content) {
      final item = flexMap(raw);
      if (item == null) continue;
      final type = flexStr(item['recommendType']);
      if (type.isNotEmpty && type != 'DRAMA') continue;
      final drama = flexMap(item['recommendContent']);
      if (drama == null) continue;
      final parsed = RenrenDrama.fromJson(drama);
      if (parsed.id.isNotEmpty && parsed.title.isNotEmpty) items.add(parsed);
    }
    final next = payload['nextPosition'] == null ? start + pageSize : flexInt(payload['nextPosition']);
    final hasMoreFlag = payload['hasMore'];
    return RenrenFlowPage(
      items: items,
      next: next,
      hasMore:
          content.isNotEmpty &&
          !flexBool(payload['end']) &&
          (hasMoreFlag == null || flexBool(hasMoreFlag)) &&
          next > start,
    );
  }

  /// Multi-dimensional filter options.
  Future<List<RenrenFilterRow>> filterPanel() async {
    final env = await _doApi('GET', '/m-station/drama/get_drama_filter');
    final rows = <RenrenFilterRow>[];
    for (final raw in flexList(env.data)) {
      final row = flexMap(raw);
      if (row == null) continue;
      final type = flexStr(row['filterType']);
      if (type.isEmpty) continue;
      rows.add(
        RenrenFilterRow(
          type: type,
          name: _filterTypeLabel(type),
          options: [
            for (final rawOption in flexList(row['dramaFilterItemList']))
              if (flexMap(rawOption) case final Map<String, Object?> option)
                if (flexStr(option['displayName']).isNotEmpty)
                  RenrenFilterOption(name: flexStr(option['displayName']), value: flexStr(option['value'])),
          ],
        ),
      );
    }
    return rows;
  }

  static String _filterTypeLabel(String type) => switch (type) {
    'dramaType' => '类型',
    'area' => '地区',
    'plotType' => '剧情',
    'year' => '年代',
    'sort' => '排序',
    'contentLabel' => '标签',
    _ => type,
  };

  /// Filtered drama search.
  Future<RenrenPage<RenrenDrama>> filterSearch(RenrenFilterQuery query) async {
    final page = query.page < 1 ? 1 : query.page;
    final rows = query.rows < 1 ? 30 : query.rows;
    final env = await _doApi(
      'POST',
      '/m-station/drama/drama_filter_search',
      body: {
        'area': query.area.trim(),
        'sort': firstNonEmpty([query.sort, 'hot']),
        'year': query.year.trim(),
        'dramaType': query.dramaType.trim(),
        'plotType': query.plotType.trim(),
        'contentLabel': query.contentLabel.trim(),
        'page': page,
        'rows': rows,
      },
    );
    final items = _dramaList(env.data);
    return RenrenPage(
      items: items,
      page: page,
      total: env.recordsTotal,
      hasMore: items.length >= rows && (env.recordsTotal == 0 || page * rows < env.recordsTotal),
    );
  }

  /// Leaderboard containers and their tabs.
  Future<List<RenrenRankContainer>> rankHome() async {
    final env = await _doApi('GET', '/m-station/top/home');
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    return [
      for (final raw in flexList(payload['containerList']))
        if (flexMap(raw) case final Map<String, Object?> container)
          RenrenRankContainer(
            id: flexInt(container['id']),
            name: flexStr(container['name']),
            boards: [
              for (final rawBoard in flexList(container['topList']))
                if (flexMap(rawBoard) case final Map<String, Object?> board)
                  RenrenRankBoard(
                    id: flexInt(board['id']),
                    name: flexStr(board['name']),
                    type: flexStr(board['type']),
                    rules: flexStr(board['showRules']),
                  ),
            ],
          ),
    ];
  }

  /// One page of a leaderboard [topId].
  Future<RenrenPage<RenrenDrama>> rankList(int topId, {int page = 1, int pageSize = 20}) async {
    final pageNum = page < 1 ? 1 : page;
    final size = pageSize < 1 ? 20 : pageSize;
    final env = await _doApi(
      'GET',
      '/m-station/top/drama/list',
      query: {'topId': '$topId', 'pageNum': '$pageNum', 'pageSize': '$size'},
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final items = _dramaList(payload['content']);
    return RenrenPage(
      items: items,
      page: pageNum,
      total: flexInt(payload['total']),
      hasMore: _hasMore(payload, items.length, size),
    );
  }

  /// Trending searches.
  Future<List<RenrenHotSearchItem>> hotSearch() async {
    final env = await _doApi('GET', '/m-station/top/hot/search');
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    return [
      for (final raw in flexList(payload['content']))
        if (flexMap(raw) case final Map<String, Object?> item)
          if (flexStr(item['dramaId']).isNotEmpty || flexStr(item['title']).isNotEmpty)
            RenrenHotSearchItem(
              dramaId: flexStr(item['dramaId']),
              title: stripHtml(flexStr(item['title'])),
              coverUrl: normalizeRenrenImageUrl(firstNonEmpty([flexStr(item['cover']), flexStr(item['coverUrl'])])),
              score: flexStr(item['score']),
              cornerMark: flexStr(item['cornerMark']),
              year: flexStr(item['year']),
              tags: cleanStrings(item['specialTagList']),
              heat: flexStr(item['sortValue']),
            ),
    ];
  }

  /// Keyword search with cursor pagination; pass the previous page's
  /// [RenrenPage.nextCursor] as [searchAfter].
  Future<RenrenPage<RenrenDrama>> search(String keyword, {String searchAfter = '', int size = 20}) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return const RenrenPage(items: []);
    final pageSize = size < 1 ? 20 : size;
    final env = await _doApi(
      'GET',
      '/m-station/search/drama',
      query: {
        'keywords': kw,
        'size': '$pageSize',
        'order': 'match',
        'isExecuteVipActivity': 'true',
        if (searchAfter.trim().isNotEmpty) 'search_after': searchAfter.trim(),
      },
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final items = <RenrenDrama>[];
    var nextCursor = '';
    for (final raw in flexList(payload['searchDramaList'])) {
      final item = flexMap(raw);
      if (item == null) continue;
      final id = firstNonEmpty([flexStr(item['id']), flexStr(item['dramaId'])]);
      if (id.isEmpty) continue;
      final cursor = flexStr(item['search_after']);
      if (cursor.isNotEmpty) nextCursor = cursor;
      final tags = [
        for (final rawTag in flexList(item['tag_special']))
          if (flexMap(rawTag) case final Map<String, Object?> tag)
            if (flexStr(tag['name']).isNotEmpty) flexStr(tag['name']),
      ];
      items.add(
        RenrenDrama(
          id: id,
          title: stripHtml(flexStr(item['title'])),
          subtitle: stripHtml(flexStr(item['subtitle'])),
          coverUrl: normalizeRenrenImageUrl(firstNonEmpty([flexStr(item['cover']), flexStr(item['cover3'])])),
          dramaType: firstNonEmpty([flexStr(item['dramaType']), _classifyToDramaType(flexStr(item['classify']))]),
          area: flexStr(item['area']),
          year: flexStr(item['year']),
          score: flexStr(item['score']),
          plotType: flexStr(item['cat']),
          feeMode: flexStr(item['feeMode']),
          cornerMark: flexStr(item['cornerMark']),
          brief: stripHtml(flexStr(item['brief'])),
          actors: flexStr(item['actor']),
          director: flexStr(item['director']),
          episodeTotal: flexInt(item['episodeTotal']),
          tags: tags,
        ),
      );
    }
    return RenrenPage(
      items: items,
      hasMore: items.length >= pageSize && nextCursor.isNotEmpty && nextCursor != searchAfter.trim(),
      nextCursor: nextCursor,
    );
  }

  static String _classifyToDramaType(String classify) => switch (classify.trim()) {
    '电视剧' => 'TV',
    '电影' => 'MOVIE',
    '短剧' => 'PLAYLET',
    '动漫' => 'COMIC',
    '综艺' => 'VARIETY',
    '纪录片' => 'DOCUMENTARY',
    _ => classify.trim(),
  };

  /// Autocomplete suggestions for a search [prefix].
  Future<List<String>> suggest(String prefix) async {
    final kw = prefix.trim();
    if (kw.isEmpty) return const [];
    final env = await _doApi('GET', '/m-station/search/lenovo', query: {'keywords': kw});
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final seen = <String>{};
    return [
      for (final raw in flexList(payload['searchTips']))
        if (flexMap(raw) case final Map<String, Object?> tip)
          if (stripHtml(flexStr(tip['title'])) case final String title)
            if (title.isNotEmpty && seen.add(title)) title,
    ];
  }

  // ------------------------------------------------------- detail & play

  /// Drama metadata, episode list, trailers and the initial stream.
  /// [quality] defaults to AI4K; [forceAliCdn] requests `retryFlag=3`.
  Future<RenrenDramaDetail> dramaPage(String dramaId, {String quality = '', bool forceAliCdn = false}) async {
    final id = dramaId.trim();
    if (id.isEmpty) throw ArgumentError.value(dramaId, 'dramaId', 'empty drama id');
    final env = await _doApi(
      'GET',
      '/m-station/drama/page',
      query: {
        'dramaId': id,
        'hsdrOpen': '0',
        'isAgeLimit': '0',
        'hevcOpen': allowHevc ? '1' : '0',
        'quality': firstNonEmpty([quality, 'AI4K']),
        'tria4k': '0',
        if (forceAliCdn || preferAliCdn) 'retryFlag': '3',
      },
      pacePlay: true,
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    var drama = RenrenDrama.fromJson(flexMap(payload['dramaInfo']) ?? const {});
    if (drama.id.isEmpty) {
      drama = RenrenDrama(id: id, title: drama.title, coverUrl: drama.coverUrl, dramaType: drama.dramaType);
    }
    final episodes = <RenrenEpisode>[];
    final rawEpisodes = flexList(payload['episodeList']);
    for (var i = 0; i < rawEpisodes.length; i++) {
      final ep = flexMap(rawEpisodes[i]);
      if (ep == null) continue;
      final sid = firstNonEmpty([flexStr(ep['sid']), flexStr(ep['id'])]);
      final episodeNo = flexInt(ep['episodeNo']);
      episodes.add(
        RenrenEpisode(
          id: firstNonEmpty([flexStr(ep['id']), sid]),
          sid: sid,
          episodeNo: episodeNo == 0 ? i + 1 : episodeNo,
          title: flexStr(ep['title']),
          text: flexStr(ep['text']),
          feeMode: flexStr(ep['feeMode']),
        ),
      );
    }
    final watchInfo = flexMap(payload['watchInfo']);
    final newSign = firstNonEmpty([flexStr(payload['newSign']), flexStr(watchInfo?['newSign'])]);
    final trailers = <RenrenTrailer>[];
    for (final raw in flexList(payload['trailerList'])) {
      final trailer = flexMap(raw);
      if (trailer == null) continue;
      var url = firstNonEmpty([
        flexStr(trailer['url']),
        flexStr(trailer['playUrl']),
        flexStr(trailer['videoPlayLink']),
      ]);
      if (url.isNotEmpty && !url.startsWith('http://') && !url.startsWith('https://') && newSign.isNotEmpty) {
        try {
          url = decryptRenrenPlayUrl(url, newSign);
        } on FormatException {
          // Keep the raw value; the caller sees what the API sent.
        }
      }
      trailers.add(
        RenrenTrailer(
          id: flexStr(trailer['id']),
          title: firstNonEmpty([flexStr(trailer['title']), flexStr(trailer['name'])]),
          url: url,
          coverUrl: normalizeRenrenImageUrl(
            firstNonEmpty([flexStr(trailer['coverUrl']), flexStr(trailer['cover']), flexStr(trailer['imgUrl'])]),
          ),
          duration: Duration(milliseconds: (flexDouble(trailer['duration']) * 1000).round()),
        ),
      );
    }
    final sortedItems = flexList(watchInfo?['sortedItems']).isNotEmpty
        ? flexList(watchInfo?['sortedItems'])
        : flexList(payload['sortedItems']);
    final qualities = _qualityOptions(sortedItems);
    final m3u8 = flexMap(watchInfo?['m3u8']) ?? const <String, Object?>{};
    var rawPlayUrl = flexStr(m3u8['url']);
    var currentQuality = flexStr(m3u8['currentQuality']);
    var startingLengthMs = flexInt(m3u8['startingLength']);
    var mainDurationSec = flexDouble(m3u8['mainDuration']);
    var fiveMinutePreview = false;
    final fiveMinute = flexMap(payload['fiveMinutePlayInfo']);
    if (!loggedIn &&
        drama.dramaType != 'PLAYLET' &&
        fiveMinute != null &&
        flexStr(fiveMinute['fiveMinutePlayUrl']).isNotEmpty) {
      // Guest sessions on non-PLAYLET dramas play the 5-minute preview.
      fiveMinutePreview = true;
      rawPlayUrl = flexStr(fiveMinute['fiveMinutePlayUrl']);
      if (flexStr(fiveMinute['currentQuality']).isNotEmpty) {
        currentQuality = flexStr(fiveMinute['currentQuality']);
      }
      if (flexInt(fiveMinute['startingLength']) > 0) startingLengthMs = flexInt(fiveMinute['startingLength']);
      if (flexDouble(fiveMinute['duration']) > 0) mainDurationSec = flexDouble(fiveMinute['duration']);
    }
    RenrenPlayback? initialPlay;
    if (rawPlayUrl.isNotEmpty) {
      final url = decryptRenrenPlayUrl(rawPlayUrl, newSign);
      initialPlay = RenrenPlayback(
        dramaId: drama.id,
        episodeSid: firstNonEmpty([flexStr(m3u8['episodeSid']), if (episodes.isNotEmpty) episodes.first.sid]),
        quality: currentQuality,
        qualityDesc: _qualityDesc(currentQuality, qualities),
        url: url,
        duration: Duration(milliseconds: (mainDurationSec * 1000).round()),
        startingLength: Duration(milliseconds: startingLengthMs),
        openingLength: Duration(milliseconds: flexInt(m3u8['openingLength'])),
        aspectRatio: flexDouble(m3u8['aspectRatio']),
        headers: mediaHeaders,
        qualities: qualities,
        fiveMinutePreview: fiveMinutePreview,
        playRestricted: flexInt(flexMap(payload['authorityInfo'])?['playRestricted']),
        rawMeat: flexBool(m3u8['isHaveRawMeat']),
        cookedMeat: flexBool(m3u8['isHaveCookedMeat']),
        expiresAt: _urlExpiry(url),
      );
    }
    final authority = flexMap(payload['authorityInfo']);
    return RenrenDramaDetail(
      drama: drama,
      episodes: episodes,
      trailers: trailers,
      initialPlay: initialPlay,
      authorityRestricted: flexInt(authority?['playRestricted']),
      commentRestricted: flexBool(authority?['commentRestricted']),
    );
  }

  /// Full synopsis text for a drama.
  Future<String> dramaIntro(String dramaId) async {
    final id = dramaId.trim();
    if (id.isEmpty) return '';
    final env = await _doApi('GET', '/m-station/drama/intro', query: {'dramaId': id});
    return flexStr(flexMap(env.data)?['intro']);
  }

  /// Sibling seasons, favorite state and like count for a drama.
  Future<({List<RenrenSeason> seasons, bool favorite, int likeCount})> dramaSecondary(String dramaId) async {
    final id = dramaId.trim();
    if (id.isEmpty) return (seasons: const <RenrenSeason>[], favorite: false, likeCount: 0);
    final env = await _doApi('GET', '/m-station/drama/secondary', query: {'dramaId': id});
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final seasons = <RenrenSeason>[
      for (final raw in flexList(payload['dramaSeriesList']))
        if (flexMap(raw) case final Map<String, Object?> season)
          if (flexStr(season['dramaId']).isNotEmpty)
            RenrenSeason(
              dramaId: flexStr(season['dramaId']),
              label: flexStr(season['seriesName']),
              title: flexStr(season['name']),
              coverUrl: normalizeRenrenImageUrl(firstNonEmpty([flexStr(season['cover']), flexStr(season['coverUrl'])])),
              dramaType: flexStr(season['dramaType']),
            ),
    ];
    final favStatus = flexStr(payload['favoriteStatus']);
    final favorite =
        flexBool(payload['favorite']) ||
        favStatus.toUpperCase() == 'FAVORITE' ||
        (favStatus.isNotEmpty && favStatus.toUpperCase() != 'NONE');
    return (seasons: seasons, favorite: favorite, likeCount: flexInt(payload['likeCount']));
  }

  /// Related drama recommendations.
  Future<List<RenrenDrama>> dramaRecommend(String dramaId) async {
    final id = dramaId.trim();
    if (id.isEmpty) return const [];
    final env = await _doApi('GET', '/m-station/drama/recommend', query: {'dramaId': id});
    return _dramaList(flexMap(env.data)?['content']);
  }

  /// Resolves the playable stream for one episode at [quality]
  /// (default AI4K). Throws [RenrenErrorKind.needLogin] /
  /// [RenrenErrorKind.vipRequired] / [RenrenErrorKind.playRestricted]
  /// when the tier does not play for this session.
  Future<RenrenPlayback> resolvePlay(
    String dramaId,
    String episodeSid, {
    String quality = '',
    bool retryAliCdn = false,
  }) async {
    final id = dramaId.trim();
    final sid = episodeSid.trim();
    if (id.isEmpty || sid.isEmpty) {
      throw ArgumentError('dramaId and episodeSid are required');
    }
    final qualityCode = firstNonEmpty([quality, 'AI4K']);
    final env = await _doApi(
      'GET',
      '/m-station/drama/play',
      query: {
        'dramaId': id,
        'episodeSid': sid,
        'quality': qualityCode,
        'hsdrOpen': '0',
        'hevcOpen': allowHevc ? '1' : '0',
        'tria4k': '0',
        if (retryAliCdn || preferAliCdn) 'retryFlag': '3',
      },
      pacePlay: true,
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final qualities = _qualityOptions(flexList(payload['sortedItems']));
    final m3u8 = flexMap(payload['m3u8']);
    if (m3u8 == null || flexStr(m3u8['url']).isEmpty) {
      throw _missingPlayError(qualityCode, qualities);
    }
    final url = decryptRenrenPlayUrl(flexStr(m3u8['url']), flexStr(payload['newSign']));
    final currentQuality = flexStr(m3u8['currentQuality']);
    return RenrenPlayback(
      dramaId: id,
      episodeSid: firstNonEmpty([flexStr(m3u8['episodeSid']), sid]),
      quality: currentQuality,
      qualityDesc: _qualityDesc(currentQuality, qualities),
      url: url,
      duration: Duration(milliseconds: (flexDouble(m3u8['mainDuration']) * 1000).round()),
      startingLength: Duration(milliseconds: flexInt(m3u8['startingLength'])),
      openingLength: Duration(milliseconds: flexInt(m3u8['openingLength'])),
      aspectRatio: flexDouble(m3u8['aspectRatio']),
      headers: mediaHeaders,
      qualities: qualities,
      rawMeat: flexBool(m3u8['isHaveRawMeat']),
      cookedMeat: flexBool(m3u8['isHaveCookedMeat']),
      expiresAt: _urlExpiry(url),
    );
  }

  static RenrenException _missingPlayError(String requested, List<RenrenQualityOption> options) {
    for (final option in options) {
      if (option.code.toUpperCase() == requested.toUpperCase() && !option.canPlay) {
        if (option.canShowVip) {
          return const RenrenException(RenrenErrorKind.vipRequired, 'vip required');
        }
        if (option.canShowLogin) {
          return const RenrenException(RenrenErrorKind.needLogin, 'login required');
        }
      }
    }
    return const RenrenException(RenrenErrorKind.playRestricted, 'playback restricted on web');
  }

  List<RenrenQualityOption> _qualityOptions(List<Object?> raw) => [
    for (final item in raw)
      if (flexMap(item) case final Map<String, Object?> map)
        if (flexStr(map['qualityCode']).isNotEmpty) RenrenQualityOption.fromJson(map),
  ];

  static String _qualityDesc(String code, List<RenrenQualityOption> options) {
    for (final option in options) {
      if (option.code.toUpperCase() == code.toUpperCase() && option.label.isNotEmpty) return option.label;
    }
    return switch (code.toUpperCase()) {
      'AI4K' || 'UHD4K' => 'AI 4K',
      'AI_OD' || 'OD' => '原画',
      'HD' => '高清',
      'SD' => '标清',
      _ => code,
    };
  }

  DateTime _urlExpiry(String url) {
    final authKey = Uri.tryParse(url)?.queryParameters['auth_key'] ?? '';
    if (authKey.isNotEmpty) {
      final first = authKey.split('-').first;
      final seconds = int.tryParse(first);
      if (seconds != null && seconds > 0) {
        return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(_nowMillis()).add(const Duration(hours: 3));
  }

  // ------------------------------------------------------------- comments

  /// Drama comments, paged from 1; [sort] defaults to likeCount.
  Future<RenrenPage<RenrenComment>> comments(String dramaId, {int page = 1, int rows = 20, String sort = ''}) async {
    final id = dramaId.trim();
    if (id.isEmpty) return const RenrenPage(items: []);
    final pageNum = page < 1 ? 1 : page;
    final rowCount = rows < 1 ? 20 : rows;
    final env = await _doApi(
      'GET',
      '/m-station/comment/list',
      query: {
        'type': 'DRAMA',
        'typeId': id,
        'page': '$pageNum',
        'rows': '$rowCount',
        'sort': firstNonEmpty([sort, 'likeCount']),
      },
    );
    return _commentPage(env.data, pageNum, rowCount);
  }

  /// Replies under one comment, paged from 1.
  Future<RenrenPage<RenrenComment>> commentReplies(String commentId, {int page = 1, int rows = 20}) async {
    final id = commentId.trim();
    if (id.isEmpty) return const RenrenPage(items: []);
    final pageNum = page < 1 ? 1 : page;
    final rowCount = rows < 1 ? 20 : rows;
    final env = await _doApi(
      'GET',
      '/m-station/comment/replies',
      query: {'id': id, 'page': '$pageNum', 'rows': '$rowCount'},
    );
    return _commentPage(env.data, pageNum, rowCount);
  }

  RenrenPage<RenrenComment> _commentPage(Object? data, int page, int rows) {
    final payload = flexMap(data);
    if (payload == null) return RenrenPage(items: const [], page: page);
    final items = <RenrenComment>[
      for (final raw in flexList(payload['content']))
        if (flexMap(raw) case final Map<String, Object?> map)
          if (RenrenComment.fromJson(map) case final RenrenComment comment)
            if (comment.id.isNotEmpty || comment.content.isNotEmpty) comment,
    ];
    return RenrenPage(
      items: items,
      page: page,
      total: flexInt(payload['total']),
      hasMore: _hasMore(payload, items.length, rows),
    );
  }

  bool _hasMore(Map<String, Object?> payload, int itemCount, int pageSize) {
    if (payload['isEnd'] != null) return !flexBool(payload['isEnd']) && itemCount > 0;
    if (payload['end'] != null) return !flexBool(payload['end']) && itemCount > 0;
    return itemCount >= pageSize;
  }

  List<RenrenDrama> _dramaList(Object? raw) => [
    for (final item in flexList(raw))
      if (flexMap(item) case final Map<String, Object?> map)
        if (RenrenDrama.fromJson(map) case final RenrenDrama drama)
          if (drama.id.isNotEmpty) drama,
  ];

  // ----------------------------------------------------------------- auth

  /// Starts QR login: render the returned content as a QR code, then poll.
  Future<RenrenQrSession> qrStart() async {
    final env = await _doApi('GET', '/m-station/user/scan/mark');
    final mark = flexStr(flexMap(env.data)?['mark']);
    if (mark.isEmpty) {
      throw const RenrenException(RenrenErrorKind.api, 'empty qr login mark');
    }
    return RenrenQrSession(mark: mark, content: mark);
  }

  /// Polls a QR login [mark]; on success the session is stored.
  Future<RenrenQrPoll> qrPoll(String mark) async {
    final key = mark.trim();
    if (key.isEmpty) throw ArgumentError.value(mark, 'mark', 'empty qr mark');
    final _Envelope env;
    try {
      env = await _doApi('GET', '/m-station/user/scan/status', query: {'mark': key});
    } on RenrenException catch (e) {
      if (e.kind == RenrenErrorKind.qrExpired) {
        return RenrenQrPoll(status: RenrenQrStatus.expired, message: e.message);
      }
      rethrow;
    }
    final parsed = _parseAuthPayload(env.data);
    if (parsed == null) return const RenrenQrPoll(status: RenrenQrStatus.waiting);
    _saveAuth(parsed.token, parsed.account);
    return RenrenQrPoll(status: RenrenQrStatus.success, account: parsed.account, message: '登录成功');
  }

  /// Requests an SMS login code. Throws [RenrenErrorKind.captchaRequired]
  /// when the server wants slider verification; obtain a verification id
  /// (`rid`) from that flow and retry with it.
  Future<void> sendSmsCode(String mobile, {String rid = ''}) async {
    final number = mobile.trim();
    if (!_isMainlandMobile(number)) {
      throw ArgumentError.value(mobile, 'mobile', '请输入正确的 11 位手机号');
    }
    final env = await _doApi(
      'POST',
      '/m-station/user/send/code',
      body: {'mobile': number, if (rid.trim().isNotEmpty) 'rid': rid.trim()},
    );
    final verificationCode = flexInt(flexMap(env.data)?['verificationCode']);
    if (verificationCode == 3001) {
      throw const RenrenException(RenrenErrorKind.captchaRequired, 'captcha verification required');
    }
    if (verificationCode == 3000 && rid.trim().isNotEmpty) {
      throw const RenrenException(RenrenErrorKind.captchaInvalid, 'captcha verification invalid');
    }
  }

  /// Completes phone + SMS code login and stores the session.
  Future<RenrenAccount> loginWithSms(String mobile, String code) async {
    final number = mobile.trim();
    final captcha = code.trim();
    if (!_isMainlandMobile(number)) {
      throw ArgumentError.value(mobile, 'mobile', '请输入正确的 11 位手机号');
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(captcha)) {
      throw ArgumentError.value(code, 'code', '请输入 4-6 位短信验证码');
    }
    final env = await _doApi('POST', '/m-station/user/login', body: {'mobile': number, 'captcha': captcha});
    final parsed = _parseAuthPayload(env.data);
    if (parsed == null) {
      throw const RenrenException(RenrenErrorKind.api, '登录未返回有效凭证，请重试');
    }
    var account = parsed.account;
    if (account.mobile.isEmpty) {
      account = RenrenAccount(
        id: account.id,
        nickname: account.nickname,
        avatar: account.avatar,
        mobile: number,
        level: account.level,
        isVip: account.isVip,
        vipEndAt: account.vipEndAt,
        token: account.token,
      );
    }
    _saveAuth(parsed.token, account);
    return account;
  }

  /// Validates an injected [token] against the profile endpoint and
  /// stores it on success; invalid tokens leave the session unchanged.
  Future<RenrenAccount> saveToken(String token) async {
    final value = token.trim();
    if (value.isEmpty) {
      throw const RenrenException(RenrenErrorKind.needLogin, 'login required');
    }
    final account = await _fetchProfile(value);
    if (account == null) {
      throw const RenrenException(RenrenErrorKind.needLogin, 'login required');
    }
    _saveAuth(value, account);
    return account;
  }

  /// Verifies the stored token and refreshes the account. Returns null
  /// signed out or when the token expired (the session is then cleared).
  Future<RenrenAccount?> profile() async {
    if (_token.isEmpty) return null;
    final account = await _fetchProfile(_token);
    if (account == null) {
      _clearAuth();
      return null;
    }
    _account = account;
    return account;
  }

  Future<RenrenAccount?> _fetchProfile(String token) async {
    final _Envelope env;
    try {
      env = await _doApi('GET', '/m-station/user/profile', tokenOverride: token);
    } on RenrenException catch (e) {
      if (e.kind == RenrenErrorKind.needLogin) return null;
      rethrow;
    }
    final payload = flexMap(env.data);
    if (payload == null) return null;
    final account = _buildAccount(payload, token);
    if (account.id.isEmpty && account.nickname.isEmpty) return null;
    return account;
  }

  /// Signs out (best-effort server call) and clears the session.
  Future<void> logout() async {
    if (loggedIn) {
      try {
        await _doApi('POST', '/m-station/user/logout');
      } on RenrenException {
        // Local sign-out proceeds regardless.
      }
    }
    _clearAuth();
  }

  void _saveAuth(String token, RenrenAccount account) {
    _token = token;
    _account = account;
  }

  void _clearAuth() {
    _token = '';
    _account = const RenrenAccount();
  }

  static bool _isMainlandMobile(String value) => RegExp(r'^1\d{10}$').hasMatch(value);

  ({RenrenAccount account, String token})? _parseAuthPayload(Object? data) {
    final payload = flexMap(data);
    if (payload == null) return null;
    final token = flexStr(payload['token']);
    if (token.isEmpty) return null;
    return (account: _buildAccount(payload, token), token: token);
  }

  RenrenAccount _buildAccount(Map<String, Object?> payload, String token) {
    final user = flexMap(payload['user']) ?? payload;
    final medal = flexMap(user['vipMedal']) ?? flexMap(payload['vipMedal']);
    return RenrenAccount(
      id: flexStr(user['id']),
      nickname: flexStr(user['nickName']),
      avatar: normalizeRenrenImageUrl(flexStr(user['headImgUrl'])),
      mobile: flexStr(user['mobile']),
      level: flexInt(user['level']),
      isVip: medal != null && !flexBool(medal['isExpired']),
      vipEndAt: medal == null ? null : _parseFlexTime(flexStr(medal['endTime'])),
      token: token,
    );
  }

  static DateTime? _parseFlexTime(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == '0') return null;
    final numeric = int.tryParse(trimmed);
    if (numeric != null && numeric > 0) {
      return DateTime.fromMillisecondsSinceEpoch(numeric >= 1000000000000 ? numeric : numeric * 1000);
    }
    return DateTime.tryParse(trimmed.replaceAll('/', '-').replaceFirst(' ', 'T'));
  }

  // ------------------------------------------------------ history & favorites

  /// Synced watch history; requires login.
  Future<RenrenPage<RenrenHistoryItem>> history({int page = 1, int pageSize = 20}) async {
    if (!loggedIn) {
      throw const RenrenException(RenrenErrorKind.needLogin, 'login required');
    }
    final pageNum = page < 1 ? 1 : page;
    final size = pageSize < 1 ? 20 : pageSize;
    final env = await _doApi('GET', '/user/history/list', query: {'pageNum': '$pageNum', 'pageSize': '$size'});
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final items = <RenrenHistoryItem>[
      for (final raw in flexList(payload['content']))
        if (flexMap(raw) case final Map<String, Object?> map)
          if (_historyItem(map) case final RenrenHistoryItem item)
            if (item.dramaId.isNotEmpty) item,
    ];
    return RenrenPage(
      items: items,
      page: pageNum,
      total: flexInt(payload['total']),
      hasMore: _hasMore(payload, items.length, size),
    );
  }

  RenrenHistoryItem _historyItem(Map<String, Object?> map) {
    final positionMs = flexInt(map['seekToPosition']);
    final totalRaw = flexInt(map['totalLen']);
    var duration = Duration.zero;
    if (totalRaw > 0) {
      // totalLen is sometimes seconds while seekToPosition is milliseconds.
      duration = positionMs > totalRaw ? Duration(seconds: totalRaw) : Duration(milliseconds: totalRaw);
    }
    final updatedMs = firstNonEmpty([
      if (flexInt(map['localTime']) != 0) '${flexInt(map['localTime'])}',
      if (flexInt(map['closeMovieTime']) != 0) '${flexInt(map['closeMovieTime'])}',
      if (flexInt(map['updateTime']) != 0) '${flexInt(map['updateTime'])}',
    ]);
    final updated = int.tryParse(updatedMs) ?? 0;
    final episodeNo = flexInt(map['episode']) != 0 ? flexInt(map['episode']) : flexInt(map['episodeNo']);
    return RenrenHistoryItem(
      dramaId: firstNonEmpty([flexStr(map['seasonId']), flexStr(map['dramaId']), flexStr(map['id'])]),
      episodeSid: firstNonEmpty([flexStr(map['episodeSid']), flexStr(map['episodeId'])]),
      episodeNo: episodeNo,
      title: flexStr(map['title']),
      coverUrl: normalizeRenrenImageUrl(firstNonEmpty([flexStr(map['verticalCoverUrl']), flexStr(map['coverUrl'])])),
      dramaType: flexStr(map['dramaType']),
      quality: flexStr(map['quality']),
      position: Duration(milliseconds: positionMs),
      duration: duration,
      finished: flexBool(map['finish']),
      updatedAt: updated <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(updated >= 1000000000000 ? updated : updated * 1000),
    );
  }

  /// Saves one watch-progress record; a no-op signed out.
  Future<void> saveHistory(RenrenHistoryItem item) async {
    if (!loggedIn || item.dramaId.trim().isEmpty) return;
    final nowMs = item.updatedAt?.millisecondsSinceEpoch ?? _nowMillis();
    final positionMs = item.position.inMilliseconds < 0 ? 0 : item.position.inMilliseconds;
    final totalMs = item.duration.inMilliseconds < 0 ? 0 : item.duration.inMilliseconds;
    final finished = item.finished || (totalMs > 0 && totalMs - positionMs < 30000);
    final episodeNo = item.episodeNo <= 0 ? 1 : item.episodeNo;
    await _doApi(
      'POST',
      '/user/history/save',
      body: [
        {
          'title': item.title.trim(),
          'seasonId': item.dramaId.trim(),
          'episodeId': item.episodeSid.trim(),
          'episode': episodeNo,
          'coverUrl': item.coverUrl.trim(),
          'totalLen': totalMs,
          'seekToPosition': positionMs,
          'closeMovieTime': nowMs,
          'quality': item.quality.trim(),
          'type': 1,
          'localTime': nowMs,
          'finish': finished,
          'realPlayTime': positionMs,
          'linkUrl': '/drama/${item.dramaId.trim()}?episodeNo=$episodeNo',
          if (item.dramaType.trim().isNotEmpty) 'dramaType': item.dramaType.trim(),
        },
      ],
    );
  }

  /// The signed-in user's collected dramas （追剧）; requires login.
  Future<RenrenPage<RenrenDrama>> favorites({int page = 1, int pageSize = 30}) async {
    if (!loggedIn) {
      throw const RenrenException(RenrenErrorKind.needLogin, 'login required');
    }
    final pageNum = page < 1 ? 1 : page;
    final size = pageSize < 1 ? 30 : pageSize;
    final env = await _doApi(
      'GET',
      '/m-station/user/behavior/page',
      query: {'order': 'DESC', 'page': '$pageNum', 'rows': '$size', 'sort': 'CreateTime'},
    );
    final payload = flexMap(env.data) ?? const <String, Object?>{};
    final results = flexList(payload['results']);
    final items = _dramaList(results.isNotEmpty ? results : payload['content']);
    final total = flexInt(payload['total']) != 0 ? flexInt(payload['total']) : env.recordsTotal;
    return RenrenPage(items: items, page: pageNum, total: total, hasMore: _hasMore(payload, items.length, size));
  }

  /// Adds or removes a drama from favorites; requires login.
  Future<void> setFavorite(String dramaId, {required bool favorite}) async {
    if (!loggedIn) {
      throw const RenrenException(RenrenErrorKind.needLogin, 'login required');
    }
    final id = dramaId.trim();
    if (id.isEmpty) throw ArgumentError.value(dramaId, 'dramaId', 'empty drama id');
    await _doApi(
      favorite ? 'POST' : 'DELETE',
      favorite ? '/m-station/behavior/add' : '/m-station/behavior/delete',
      query: {'seasonId': id},
    );
  }

  // -------------------------------------------------------------- transport

  bool get _isLoopbackBase {
    final host = Uri.tryParse(_apiBase)?.host.toLowerCase() ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  int _adjustedTimestampMs() {
    final now = _nowMillis();
    if (_clockSyncedAtMs != 0 && now - _clockSyncedAtMs < 5 * 60 * 1000) {
      return now + _clockOffsetMs;
    }
    return now;
  }

  void _recordServerTimestamp(Map<String, String> headers) {
    final serverMs = int.tryParse(headers['servertimestamp']?.trim() ?? '');
    if (serverMs == null || serverMs <= 0) return;
    final now = _nowMillis();
    _clockOffsetMs = serverMs - now;
    _clockSyncedAtMs = now;
  }

  Future<void> _waitPlaySlot() async {
    if (_isLoopbackBase) return;
    const gapMs = 900;
    final now = _nowMillis();
    var waitMs = 0;
    if (now < _nextPlayAtMs) {
      waitMs = _nextPlayAtMs - now;
      _nextPlayAtMs += gapMs;
    } else {
      _nextPlayAtMs = now + gapMs;
    }
    if (waitMs > 0) await Future<void>.delayed(Duration(milliseconds: waitMs));
  }

  Future<_Envelope> _doApi(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
    bool pacePlay = false,
    String tokenOverride = '',
  }) async {
    if (pacePlay) await _waitPlaySlot();
    final bases = [_apiBase, if (_fallbackBase.isNotEmpty && _fallbackBase != _apiBase) _fallbackBase];
    RenrenException? lastError;
    for (var i = 0; i < bases.length; i++) {
      final ({int status, Map<String, String> headers, String body, Uri finalUri}) result;
      try {
        var attempt = await _signedHttp(bases[i], method, path, query, body, tokenOverride);
        if (attempt.status == 429) {
          await Future<void>.delayed(Duration(milliseconds: _isLoopbackBase ? 20 : 1200));
          attempt = await _signedHttp(bases[i], method, path, query, body, tokenOverride);
          if (attempt.status == 429) {
            throw const RenrenException(RenrenErrorKind.rateLimited, 'rate limited', status: 429);
          }
        }
        result = attempt;
      } on RenrenException {
        rethrow;
      } on Object catch (error) {
        lastError = RenrenException(RenrenErrorKind.http, '$error');
        if (i + 1 < bases.length) continue;
        rethrow;
      }
      if (result.status >= 500 && result.status <= 599) {
        lastError = RenrenException(RenrenErrorKind.http, 'HTTP ${result.status}', status: result.status);
        if (i + 1 < bases.length) continue;
        throw lastError;
      }
      if (result.status < 200 || result.status >= 300) {
        throw RenrenException(RenrenErrorKind.http, 'HTTP ${result.status}', status: result.status);
      }
      final plain = decryptRenrenResponse(result.body);
      final decoded = plain.isEmpty ? null : jsonDecode(plain);
      final envelope = flexMap(decoded) ?? const <String, Object?>{};
      final code = flexStr(envelope['code']);
      if (code.isEmpty || code == '0000' || code == '00000') {
        return _Envelope(data: envelope['data'], recordsTotal: flexInt(envelope['recordsTotal']));
      }
      throw RenrenException(
        switch (code) {
          '1024' || '10032' => RenrenErrorKind.needLogin,
          '2002' => RenrenErrorKind.qrExpired,
          _ => RenrenErrorKind.api,
        },
        firstNonEmpty([flexStr(envelope['msg']), 'api error ($code)']),
        code: code,
        status: result.status,
      );
    }
    throw lastError ?? const RenrenException(RenrenErrorKind.http, 'request failed');
  }

  Future<({int status, Map<String, String> headers, String body, Uri finalUri})> _signedHttp(
    String base,
    String method,
    String path,
    Map<String, String> query,
    Object? body,
    String tokenOverride,
  ) async {
    final sortedQuery = encodeRenrenQuery(query);
    final uri = Uri.parse('$base$path${sortedQuery.isEmpty ? '' : '?$sortedQuery'}');
    final timestamp = '${_adjustedTimestampMs()}';
    final signature = signRenrenRequest(
      method: method,
      aliId: _deviceId,
      timestamp: timestamp,
      path: path,
      sortedQuery: sortedQuery,
    );
    final result = await _transport(method, uri, {
      'Accept': 'application/json, text/plain, */*',
      'User-Agent': renrenUserAgent,
      'Origin': renrenWebOrigin,
      'Referer': renrenWebReferer,
      'clientType': 'web_pc',
      'ct': 'web_pc',
      'clientVersion': '1.0.0',
      'cv': '1.0.0',
      'deviceId': _deviceId,
      'umid': _deviceId,
      'aliId': _deviceId,
      'uet': '9',
      'token': tokenOverride.isNotEmpty ? tokenOverride : _token,
      't': timestamp,
      'x-ca-sign': signature,
      if (body != null) 'Content-Type': 'application/json',
    }, body == null ? null : jsonEncode(body));
    _recordServerTimestamp(result.headers);
    return result;
  }

  static String _newDeviceUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) =>
        bytes.sublist(start, end).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  static Future<({int status, Map<String, String> headers, String body, Uri finalUri})> _ioTransport(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.openUrl(method, uri).timeout(const Duration(seconds: 20));
      headers.forEach(request.headers.set);
      if (body != null) request.write(body);
      final response = await request.close().timeout(const Duration(seconds: 30));
      final text = await response.transform(utf8.decoder).join();
      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        responseHeaders[name.toLowerCase()] = values.join(name.toLowerCase() == 'set-cookie' ? '\n' : ', ');
      });
      var finalUri = uri;
      for (final redirect in response.redirects) {
        finalUri = finalUri.resolve(redirect.location.toString());
      }
      return (status: response.statusCode, headers: responseHeaders, body: text, finalUri: finalUri);
    } finally {
      client.close(force: true);
    }
  }
}
