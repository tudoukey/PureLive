import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:vod_dongpian/src/flex.dart';
import 'package:vod_dongpian/src/models.dart';
import 'package:vod_dongpian/src/protocol.dart';

/// One HTTP exchange; injectable for tests. Result [headers] are
/// response headers with lower-cased names; `set-cookie` joins cookies
/// with `\n` when several arrive.
typedef DongpianTransport = Future<({int status, Map<String, String> headers, String body, Uri finalUri})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// A Dongpian API failure.
final class DongpianException implements Exception {
  /// Creates the exception.
  const new(this.status, this.message, {this.code = ''});

  /// HTTP status.
  final int status;

  /// Human-readable message (server wording when sent).
  final String message;

  /// API error code when sent.
  final String code;

  @override
  String toString() => 'DongpianException(HTTP $status${code.isEmpty ? '' : ' $code'}): $message';
}

/// Pure Dart client for the Dongpian （懂片帝） web API.
///
/// Requests carry HMAC-SHA256 signature headers; when the server
/// rejects the signature the client re-extracts the rotated secret
/// from the web bundle and retries once. Playback line resolution
/// auto-creates a guest session when the server requires one; an
/// imported account cookie (see [importCookie]) takes precedence.
/// Session and secret state live in memory only — persist
/// [hmacSecret]/[guestToken] yourself to restore them.
final class DongpianClient {
  /// Creates a client; transport defaults to dart:io.
  new({
    DongpianTransport? transport,
    String baseUrl = dongpianDefaultBaseUrl,
    String secret = '',
    String cookie = '',
    String guestToken = '',
    int Function()? nowMillis,
    String Function()? nonceProvider,
    this.gatewayRetryDelay = const Duration(milliseconds: 250),
  }) : _transport = transport ?? _ioTransport,
       _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
       _secret = secret.trim().isEmpty ? dongpianDefaultHmacSecret : secret.trim(),
       _guestToken = guestToken.trim(),
       _nowMillis = nowMillis ?? (() => DateTime.now().millisecondsSinceEpoch),
       _nonceProvider = nonceProvider ?? (() => _randomHex(16)) {
    if (cookie.trim().isNotEmpty) importCookie(cookie);
  }

  final DongpianTransport _transport;
  final String _baseUrl;
  final int Function() _nowMillis;
  final String Function() _nonceProvider;

  /// Delay before the single 502/503/504 retry.
  final Duration gatewayRetryDelay;

  String _secret;
  final Map<String, String> _cookies = {};
  bool _importedAuth = false;
  String _guestToken;
  String _guestUserId = '';
  String _guestNickname = '';
  String _anonymousId = '';
  final Map<String, int> _deadProviders = {};

  /// Current HMAC secret (changes after a rotation refresh).
  String get hmacSecret => _secret;

  /// Current guest session token, empty when none.
  String get guestToken => _guestToken;

  /// Whether any session cookie (imported, server-set or guest) exists.
  bool get hasSession => (_cookies[dongpianSessionCookieName]?.isNotEmpty ?? false) || _guestToken.isNotEmpty;

  static String _randomHex(int bytes) {
    final random = Random.secure();
    return List<int>.generate(bytes, (_) => random.nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  // -------------------------------------------------------------- catalog

  /// Home recommendation feed; pass the previous [DongpianHomeFeed]
  /// cursor to continue.
  Future<DongpianHomeFeed> homeFeed({String cursor = ''}) async {
    final raw = await _signedJson(
      'GET',
      '/v1/feed/home',
      query: {
        'scope': 'public',
        'mode': 'preview',
        'sections': '6',
        'cards': '12',
        if (cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final sections = <DongpianFeedSection>[];
    for (final rawSection in flexList(payload['sections'])) {
      final section = flexMap(rawSection);
      if (section == null) continue;
      sections.add(
        DongpianFeedSection(
          id: flexStr(section['id']),
          type: flexStr(section['type']),
          title: flexStr(section['title']),
          subtitle: flexStr(section['subtitle']),
          cards: _cards(section['cards']),
        ),
      );
    }
    final next = firstNonEmpty([flexStr(payload['next_cursor']), flexStr(flexMap(payload['meta'])?['next_cursor'])]);
    return DongpianHomeFeed(
      sections: sections,
      nextCursor: next,
      hasMore: payload['has_more'] is bool ? flexBool(payload['has_more']) : next.isNotEmpty,
    );
  }

  /// Catalog browse and keyword search. [query] switches to fast
  /// search; `all` filter values mean unset. [sort] `trending` adds
  /// the weekly window.
  Future<DongpianBrowsePage> browseCatalog({
    String query = '',
    String kind = '',
    String genre = '',
    String area = '',
    String year = '',
    String sort = '',
    int page = 1,
    int limit = 24,
    Map<String, String> filters = const {},
  }) async {
    final pageNum = page < 1 ? 1 : page;
    final pageLimit = limit < 1 ? 24 : limit;
    String norm(String value) => value.trim() == 'all' ? '' : value.trim();
    final kindValue = norm(firstNonEmpty([kind, filters['kind'] ?? '']));
    final genreValue = norm(firstNonEmpty([genre, filters['genre'] ?? '']));
    final areaValue = norm(firstNonEmpty([area, filters['area'] ?? '']));
    final yearValue = norm(firstNonEmpty([year, filters['year'] ?? '']));
    final sortValue = norm(firstNonEmpty([sort, filters['sort'] ?? '']));
    final raw = await _signedJson(
      'GET',
      '/v1/browse/catalog',
      query: {
        'page': '$pageNum',
        'limit': '$pageLimit',
        if (query.trim().isNotEmpty) ...{'q': query.trim(), 'query_mode': 'fast_v3', 'search_fields': 'all'},
        if (kindValue.isNotEmpty) 'kind': kindValue,
        if (genreValue.isNotEmpty) 'genre': genreValue,
        if (areaValue.isNotEmpty) 'area': areaValue,
        if (yearValue.isNotEmpty) 'year': yearValue,
        if (sortValue.isNotEmpty) 'sort': sortValue,
        if (sortValue == 'trending') 'window': 'week',
      },
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final pagination = flexMap(payload['pagination']);
    var outPage = pageNum;
    if (flexInt(pagination?['page']) > 0) {
      outPage = flexInt(pagination?['page']);
    } else if (flexInt(payload['page']) > 0) {
      outPage = flexInt(payload['page']);
    }
    return DongpianBrowsePage(
      cards: _cards(payload['cards']),
      page: outPage,
      hasMore: _boolOrNull(pagination?['has_more']) ?? _boolOrNull(payload['has_more']) ?? false,
    );
  }

  /// Keyword search over the catalog.
  Future<DongpianBrowsePage> searchCatalog(String query, {int page = 1, int limit = 24}) =>
      browseCatalog(query: query, page: page, limit: limit);

  /// Search suggestions for a [prefix].
  Future<List<DongpianSuggestion>> suggest(String prefix) async {
    final raw = await _signedJson('GET', '/v1/suggest', query: {'q': prefix.trim(), 'mode': 'home', 'scope': 'public'});
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final suggestions = <DongpianSuggestion>[];
    for (final rawSuggestion in flexList(payload['suggestions'])) {
      final suggestion = flexMap(rawSuggestion);
      if (suggestion == null) continue;
      final target = flexMap(suggestion['target']);
      final label = firstNonEmpty([
        flexStr(suggestion['label']),
        flexStr(target?['title']),
        flexStr(suggestion['prompt']),
      ]);
      if (label.isEmpty) continue;
      suggestions.add(
        DongpianSuggestion(
          label: label,
          subtitle: flexStr(suggestion['subtitle']),
          variantId: firstNonEmpty([flexStr(suggestion['variant_id']), flexStr(target?['variant_id'])]),
          playable:
              flexBool(suggestion['playable']) ||
              flexBool(target?['direct_playable']) ||
              flexBool(flexMap(suggestion['plan'])?['playable']),
        ),
      );
    }
    return suggestions;
  }

  /// Short-drama feed.
  Future<DongpianShortDramaFeed> shortDramaFeed({String sort = 'latest', String cursor = '', int limit = 12}) async {
    final raw = await _signedJson(
      'GET',
      '/v1/short-drama/feed',
      query: {
        'sort': firstNonEmpty([sort, 'latest']),
        'limit': '${limit < 1 ? 12 : limit}',
        if (cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final items = <DongpianShortDramaItem>[];
    for (final rawItem in flexList(payload['items'])) {
      final item = flexMap(rawItem);
      if (item == null) continue;
      final cardMap = flexMap(item['card']);
      final card =
          cardMap != null &&
              (flexStr(cardMap['id']).isNotEmpty ||
                  flexStr(cardMap['variant_id']).isNotEmpty ||
                  flexStr(cardMap['title']).isNotEmpty)
          ? DongpianCard.fromJson(cardMap)
          : DongpianCard.fromJson(item);
      final entry = flexMap(item['playback_entry']) ?? const <String, Object?>{};
      items.add(
        DongpianShortDramaItem(
          card: card,
          playbackEntry: DongpianPlaybackEntry(
            episodeId: flexStr(entry['episode_id']),
            token: flexStr(entry['token']),
            displayName: flexStr(entry['display_name']),
            episodeNumber: flexInt(entry['episode_number']),
            providerId: flexStr(entry['provider_id']),
            playFrom: flexStr(entry['play_from']),
            resolveRequired: flexBool(entry['resolve_required']),
          ),
        ),
      );
    }
    final next = flexStr(payload['next_cursor']);
    return DongpianShortDramaFeed(
      items: items,
      nextCursor: next,
      hasMore: payload['has_more'] is bool ? flexBool(payload['has_more']) : next.isNotEmpty,
    );
  }

  /// Watch calendar, optionally filtered by content [kind].
  Future<List<DongpianCalendarDay>> watchCalendar({String kind = ''}) async {
    final cleanKind = kind.trim();
    final raw = await _signedJson(
      'GET',
      '/v1/watch-calendar',
      query: {if (cleanKind.isNotEmpty && cleanKind != 'all') 'kind': cleanKind},
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    const groupOrder = ['series', 'anime', 'variety', 'movie', 'short_drama'];
    final days = <DongpianCalendarDay>[];
    for (final rawDay in flexList(payload['days'])) {
      final day = flexMap(rawDay);
      if (day == null) continue;
      final weekdayLabel = flexStr(day['weekday_label']);
      final date = flexStr(day['date']);
      final dayKey = firstNonEmpty([weekdayLabel, flexStr(day['day']), date]);
      var label = flexStr(day['label']);
      if (label.isEmpty) {
        label = weekdayLabel.isNotEmpty && date.isNotEmpty ? '$weekdayLabel · $date' : dayKey;
      }
      final cards = <DongpianCard>[];
      final seen = <String>{};
      void appendWire(Object? list) {
        for (final card in _cards(list)) {
          if (cleanKind.isNotEmpty &&
              cleanKind != 'all' &&
              card.contentKind.isNotEmpty &&
              card.contentKind != cleanKind) {
            continue;
          }
          if (!seen.add(firstNonEmpty([card.id, card.title]))) continue;
          cards.add(card);
        }
      }

      appendWire(day['cards']);
      appendWire(day['items']);
      final groups = flexMap(day['groups']);
      if (cards.isEmpty && groups != null) {
        final keys = [
          for (final key in groupOrder)
            if (groups.containsKey(key)) key,
          ...groups.keys.where((key) => !groupOrder.contains(key)).toList()..sort(),
        ];
        for (final key in keys) {
          if (cleanKind.isNotEmpty && cleanKind != 'all' && key != cleanKind) continue;
          final group = flexMap(groups[key]);
          appendWire(group?['preview']);
          appendWire(group?['cards']);
        }
      }
      days.add(DongpianCalendarDay(day: dayKey, label: label, cards: cards));
    }
    return days;
  }

  List<DongpianCard> _cards(Object? raw) => [
    for (final item in flexList(raw))
      if (flexMap(item) case final Map<String, Object?> map)
        if (DongpianCard.fromJson(map) case final DongpianCard card)
          if (card.id.isNotEmpty || card.title.isNotEmpty) card,
  ];

  bool? _boolOrNull(Object? value) => value is bool ? value : null;

  // -------------------------------------------------------- detail & play

  /// Work detail for a variant id.
  Future<DongpianWorkDetail> detail(String variantId) async {
    final id = variantId.trim();
    if (id.isEmpty) throw ArgumentError.value(variantId, 'variantId', 'empty variant id');
    final raw = await _signedJson('GET', '/v1/catalog/${Uri.encodeComponent(id)}/detail');
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final cardMap = flexMap(payload['card']);
    var card =
        cardMap != null &&
            (flexStr(cardMap['id']).isNotEmpty ||
                flexStr(cardMap['variant_id']).isNotEmpty ||
                flexStr(cardMap['title']).isNotEmpty)
        ? DongpianCard.fromJson(cardMap)
        : DongpianCard.fromJson(payload);
    final description = firstNonEmpty([flexStr(payload['description']), card.description]);
    card = DongpianCard(
      id: card.id.isEmpty ? id : card.id,
      workId: card.workId,
      title: card.title,
      contentKind: card.contentKind,
      year: card.year,
      area: card.area,
      language: card.language,
      genres: card.genres,
      actors: card.actors,
      directors: card.directors,
      posterUrl: card.posterUrl,
      backdropUrl: card.backdropUrl,
      remarks: card.remarks,
      description: description,
      heatValue: card.heatValue,
      score: card.score,
      playable: card.playable,
    );
    final srcVariants = flexList(payload['variants']).isNotEmpty
        ? flexList(payload['variants'])
        : flexList(payload['seasons']);
    final variants = <DongpianSeasonVariant>[];
    final seen = <String>{};
    for (final rawVariant in srcVariants) {
      final variant = flexMap(rawVariant);
      if (variant == null) continue;
      final variantIdValue = firstNonEmpty([flexStr(variant['variant_id']), flexStr(variant['id'])]);
      if (variantIdValue.isEmpty || !seen.add(variantIdValue)) continue;
      var remarks = flexStr(variant['remarks']);
      if (remarks.isEmpty) {
        final available = flexInt(variant['available_episode_count']);
        final total = flexInt(variant['episode_count']);
        final year = flexInt(variant['year']);
        remarks = available > 0 && total > 0 && available < total
            ? '更新至$available集 / 共$total集'
            : available > 0
            ? '共$available集'
            : year > 0
            ? '$year'
            : '';
      }
      variants.add(
        DongpianSeasonVariant(
          id: variantIdValue,
          title: flexStr(variant['title']),
          season: firstNonEmpty([
            flexStr(variant['season']),
            flexStr(variant['season_label']),
            flexStr(variant['title']),
          ]),
          remarks: remarks,
        ),
      );
    }
    return DongpianWorkDetail(
      card: card,
      description: description,
      currentEpisodeCount: flexInt(payload['current_episode_count']) != 0
          ? flexInt(payload['current_episode_count'])
          : flexInt(payload['available_episode_count']),
      totalEpisodeCount: flexInt(payload['total_episode_count']) != 0
          ? flexInt(payload['total_episode_count'])
          : flexInt(payload['episode_count']),
      episodeProgressText: firstNonEmpty([
        flexStr(payload['episode_progress_text']),
        flexStr(payload['remarks']),
        card.remarks,
      ]),
      variants: variants,
    );
  }

  /// One batch of episodes for a variant.
  Future<DongpianEpisodePage> episodes(String variantId, {int offset = 0, int limit = 48}) async {
    final id = variantId.trim();
    if (id.isEmpty) throw ArgumentError.value(variantId, 'variantId', 'empty variant id');
    final cleanOffset = offset < 0 ? 0 : offset;
    final cleanLimit = limit < 1 ? 48 : limit;
    final raw = await _signedJson(
      'GET',
      '/v1/catalog/${Uri.encodeComponent(id)}/episodes',
      query: {'limit': '$cleanLimit', 'offset': '$cleanOffset', 'fallback': 'default'},
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final episodes = <DongpianEpisode>[
      for (final rawEpisode in flexList(payload['episodes']))
        if (flexMap(rawEpisode) case final Map<String, Object?> episode)
          DongpianEpisode(
            id: flexStr(episode['id']),
            number: flexInt(episode['number']),
            track: firstNonEmpty([flexStr(episode['track']), flexStr(episode['episode_track'])]),
            key: flexStr(episode['key']),
            title: flexStr(episode['title']),
            token: flexStr(episode['token']),
            playbackCount: flexInt(episode['playback_count']),
          ),
    ];
    final pagination = flexMap(payload['episode_pagination']) ?? const <String, Object?>{};
    var total = flexInt(pagination['total_count']);
    if (total == 0) {
      final available = flexInt(payload['available_episode_count']);
      total = available > episodes.length ? available : episodes.length;
    }
    return DongpianEpisodePage(
      episodes: episodes,
      offset: flexInt(pagination['offset']) > 0 ? flexInt(pagination['offset']) : cleanOffset,
      limit: flexInt(pagination['limit']) > 0 ? flexInt(pagination['limit']) : cleanLimit,
      totalCount: total,
      hasMore: _boolOrNull(pagination['has_more']) ?? false,
    );
  }

  /// All episodes of a variant (capped at 2000), fetched in parallel
  /// batches of 48 after the first.
  Future<List<DongpianEpisode>> allEpisodes(String variantId) async {
    const batchLimit = 48;
    const maxEpisodes = 2000;
    final all = <DongpianEpisode>[];
    final seen = <String>{};
    int appendUnique(List<DongpianEpisode> list) {
      var added = 0;
      for (final episode in list) {
        final key = firstNonEmpty([episode.id, episode.token, episode.key]);
        if (key.isNotEmpty && !seen.add(key)) continue;
        all.add(episode);
        added++;
        if (all.length >= maxEpisodes) break;
      }
      return added;
    }

    final first = await episodes(variantId);
    if (first.episodes.isEmpty) return all;
    final firstAdded = appendUnique(first.episodes);
    var offset = first.episodes.length;
    if (!first.hasMore || firstAdded == 0 || all.length >= maxEpisodes) return all;
    final targetTotal = first.totalCount < maxEpisodes ? first.totalCount : maxEpisodes;
    if (targetTotal > offset) {
      final offsets = [for (var off = offset; off < targetTotal; off += batchLimit) off];
      final pages = List<DongpianEpisodePage?>.filled(offsets.length, null);
      var nextIndex = 0;
      Future<void> worker() async {
        while (nextIndex < offsets.length) {
          final index = nextIndex++;
          pages[index] = await episodes(variantId, offset: offsets[index]);
        }
      }

      await Future.wait([for (var i = 0; i < 4 && i < offsets.length; i++) worker()]);
      for (final page in pages) {
        if (page != null) appendUnique(page.episodes);
        if (all.length >= maxEpisodes) break;
      }
      return all;
    }
    while (all.length < maxEpisodes) {
      final page = await episodes(variantId, offset: offset);
      if (page.episodes.isEmpty) break;
      final added = appendUnique(page.episodes);
      offset += page.episodes.length;
      if (!page.hasMore || added == 0 || (page.totalCount > 0 && offset >= page.totalCount)) break;
    }
    return all;
  }

  /// Line options for one episode token, best first.
  Future<DongpianEpisodeResolve> resolveEpisode(String episodeToken) async {
    final token = episodeToken.trim();
    if (token.isEmpty) throw ArgumentError.value(episodeToken, 'episodeToken', 'empty episode token');
    final raw = await _signedJson(
      'GET',
      '/v1/playback/resolve/${Uri.encodeComponent(token)}',
      query: {'view': 'compact'},
    );
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final srcLines = flexList(payload['line_options']).isNotEmpty
        ? flexList(payload['line_options'])
        : flexList(payload['lines']);
    final lines = <DongpianLineOption>[
      for (final rawLine in srcLines)
        if (flexMap(rawLine) case final Map<String, Object?> line)
          if (DongpianLineOption.fromJson(line) case final DongpianLineOption option)
            if (option.url.isNotEmpty) option,
    ]..sort((a, b) => _lineSortWeight(b).compareTo(_lineSortWeight(a)));
    final current = flexMap(payload['current_episode']) ?? const <String, Object?>{};
    return DongpianEpisodeResolve(
      episodeId: firstNonEmpty([flexStr(current['id']), flexStr(current['episode_id'])]),
      episodeToken: firstNonEmpty([flexStr(current['token']), flexStr(payload['token']), token]),
      displayName: firstNonEmpty([flexStr(current['display_name']), flexStr(current['title'])]),
      episodeNumber: flexInt(current['episode_number']),
      prevEpisodeToken: firstNonEmpty([
        flexStr(current['previous_episode_token']),
        flexStr(current['source_previous_episode_token']),
      ]),
      nextEpisodeToken: firstNonEmpty([
        flexStr(current['next_episode_token']),
        flexStr(current['source_next_episode_token']),
      ]),
      lines: lines,
    );
  }

  int _lineSortWeight(DongpianLineOption line) {
    // Ad-spliced direct lines from this provider sort last.
    if (!line.resolveRequired && line.providerId.trim().toLowerCase() == 'yyzy1080') {
      final capped = line.preferenceWeight < 1 ? line.preferenceWeight : 1;
      return capped - 500;
    }
    return line.preferenceWeight;
  }

  /// Resolves one `resolve://` ticket to a direct stream line.
  /// Auto-creates a guest session when the server requires one.
  Future<DongpianLineOption> resolveLine(String ticket) async {
    var clean = ticket.trim();
    if (clean.startsWith('resolve://')) clean = clean.substring('resolve://'.length).trim();
    if (clean.isEmpty) throw ArgumentError.value(ticket, 'ticket', 'empty resolve ticket');
    var result = await _signedText(
      'POST',
      '/v1/playback/resolve-line',
      query: {'view': 'compact'},
      payload: {'ticket': clean},
    );
    if (_isSessionRequired(result.status, result.body) && !hasSession) {
      try {
        await ensureGuestSession();
      } on Object {
        // Fall through to the original error below.
      }
      if (hasSession) {
        result = await _signedText(
          'POST',
          '/v1/playback/resolve-line',
          query: {'view': 'compact'},
          payload: {'ticket': clean},
        );
      }
    }
    if (result.status < 200 || result.status >= 300) {
      throw _apiError(result.status, result.body);
    }
    final payload = flexMap(_tryDecodeJson(result.body)) ?? const <String, Object?>{};
    final line = DongpianLineOption.fromJson(flexMap(payload['line']) ?? payload);
    if (!_isHttpStreamUrl(line.url)) {
      throw const DongpianException(502, 'resolved line missing stream URL');
    }
    return DongpianLineOption(
      id: line.id,
      providerId: line.providerId,
      label: line.label,
      url: line.url,
      urlKind: line.urlKind == 'mp4' || line.urlKind == 'm3u8'
          ? line.urlKind
          : line.url.toLowerCase().contains('.m3u8')
          ? 'm3u8'
          : 'mp4',
      preferenceWeight: line.preferenceWeight,
      quality: line.quality,
    );
  }

  bool _isSessionRequired(int status, String body) =>
      status == 401 &&
      (body.contains('playback_user_session_required') ||
          body.contains('login_required') ||
          body.contains('User session is required') ||
          body.contains('登录后播放'));

  bool _isHttpStreamUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  /// Picks a playable stream for an episode: preferred line/provider
  /// first, then official resolve lines (recently dead providers
  /// demoted, global quota/session blocks stop trying them), then
  /// direct lines. `preferredProviderId: 'direct'` prefers direct.
  Future<DongpianResolvedStream> resolvePlayable(String episodeToken, {String preferredProviderId = ''}) async {
    final episode = await resolveEpisode(episodeToken);
    if (episode.lines.isEmpty) {
      throw const DongpianException(404, 'no playback lines available');
    }
    final preferred = preferredProviderId.trim().toLowerCase();
    final exactPreferred = <DongpianLineOption>[];
    final providerPreferred = <DongpianLineOption>[];
    final officialHealthy = <DongpianLineOption>[];
    final officialDemoted = <DongpianLineOption>[];
    final direct = <DongpianLineOption>[];
    for (final line in episode.lines) {
      if (preferred.isNotEmpty &&
          (line.id.trim().toLowerCase() == preferred || line.label.trim().toLowerCase() == preferred)) {
        exactPreferred.add(line);
      } else if (preferred.isNotEmpty && line.providerId.trim().toLowerCase() == preferred) {
        providerPreferred.add(line);
      } else if (line.resolveRequired) {
        (_isProviderRecentlyDead(line.providerId) ? officialDemoted : officialHealthy).add(line);
      } else {
        direct.add(line);
      }
    }
    final official = [...officialHealthy, ...officialDemoted];
    final preferredLines = [...exactPreferred, ...providerPreferred];
    final candidates = preferred == 'direct'
        ? [...preferredLines, ...direct, ...official]
        : [...preferredLines, ...official, ...direct];

    Object? lastError;
    StackTrace? lastStack;
    var skipRemainingOfficial = false;
    var officialFailures = 0;
    for (final candidate in candidates) {
      final needsResolve = candidate.resolveRequired || candidate.url.startsWith('resolve://');
      if (needsResolve && skipRemainingOfficial) continue;
      var resolved = candidate;
      if (needsResolve) {
        try {
          final line = await resolveLine(candidate.url);
          _deadProviders.remove(candidate.providerId.trim().toLowerCase());
          resolved = DongpianLineOption(
            id: line.id,
            providerId: firstNonEmpty([line.providerId, candidate.providerId]),
            label: firstNonEmpty([line.label, candidate.label]),
            url: line.url,
            urlKind: line.urlKind,
            preferenceWeight: line.preferenceWeight,
            quality: firstNonEmpty([line.quality, candidate.quality]),
          );
        } on Object catch (error, stack) {
          lastError = error;
          lastStack = stack;
          officialFailures++;
          final message = '$error';
          if (message.contains('HTTP 404') || message.contains('播放资源暂时不可用')) {
            _markProviderDead(candidate.providerId);
          }
          if (_isGlobalOfficialBlock(error) || (!preferredLines.contains(candidate) && officialFailures >= 3)) {
            skipRemainingOfficial = true;
          }
          continue;
        }
      }
      if (!_isHttpStreamUrl(resolved.url)) {
        lastError = const DongpianException(502, 'invalid stream URL');
        continue;
      }
      return DongpianResolvedStream(
        streamUrl: resolved.url,
        urlKind: resolved.urlKind == 'mp4' || resolved.urlKind == 'm3u8'
            ? resolved.urlKind
            : resolved.url.toLowerCase().contains('.m3u8')
            ? 'm3u8'
            : 'mp4',
        providerId: resolved.providerId,
        label: resolved.label,
        episodeId: episode.episodeId,
        episodeToken: episode.episodeToken,
        displayName: episode.displayName,
        nextEpisodeToken: episode.nextEpisodeToken,
        lines: episode.lines,
      );
    }
    if (lastError != null) Error.throwWithStackTrace(lastError, lastStack!);
    throw const DongpianException(502, 'failed to resolve playable stream');
  }

  bool _isGlobalOfficialBlock(Object error) {
    final message = '$error';
    return message.contains('HTTP 401') ||
        message.contains('HTTP 402') ||
        message.contains('HTTP 429') ||
        message.contains('token_quota_exceeded') ||
        message.contains('playback_token_insufficient') ||
        message.contains('insufficient_quota') ||
        message.contains('playback_user_session_required') ||
        message.contains('今日可用额度已用完') ||
        message.contains('词元不足') ||
        message.contains('登录后播放');
  }

  bool _isProviderRecentlyDead(String providerId) {
    final provider = providerId.trim().toLowerCase();
    if (provider.isEmpty) return false;
    final markedAt = _deadProviders[provider];
    if (markedAt == null) return false;
    if (_nowMillis() - markedAt > 5 * 60 * 1000) {
      _deadProviders.remove(provider);
      return false;
    }
    return true;
  }

  void _markProviderDead(String providerId) {
    final provider = providerId.trim().toLowerCase();
    if (provider.isEmpty) return;
    _deadProviders[provider] = _nowMillis();
  }

  // ----------------------------------------------------------------- auth

  /// Auto-creates a guest session when none exists.
  Future<void> ensureGuestSession() async {
    if (hasSession) return;
    if (_anonymousId.isEmpty) _anonymousId = 'web_${_randomHex(16)}';
    final raw = await _signedJson('POST', '/v1/users/anonymous', payload: {'anonymous_id': _anonymousId});
    final payload = flexMap(raw) ?? const <String, Object?>{};
    final token = flexStr(payload['session_token']);
    if (token.isNotEmpty && !hasSession) _guestToken = token;
    if (!_importedAuth) {
      final user = flexMap(payload['user']);
      if (flexStr(user?['id']).isNotEmpty) _guestUserId = flexStr(user?['id']);
      if (flexStr(user?['display_name']).isNotEmpty) _guestNickname = flexStr(user?['display_name']);
    }
  }

  /// Imports an account cookie (bare token or cookie header); it takes
  /// precedence over any guest session.
  void importCookie(String raw) {
    final token = parseDongpianSessionCookie(raw);
    _guestToken = '';
    _cookies[dongpianSessionCookieName] = token;
    _importedAuth = true;
  }

  /// Clears guest and imported sessions.
  void logout() {
    _guestToken = '';
    _guestUserId = '';
    _guestNickname = '';
    _importedAuth = false;
    _cookies.clear();
  }

  /// Session state, verified against `/v1/users/me` when a session
  /// exists; quota is best-effort.
  Future<DongpianAuthInfo> authStatus() async {
    if (!hasSession) return const DongpianAuthInfo(signedIn: false);
    var info = DongpianAuthInfo(
      signedIn: _importedAuth,
      isGuest: !_importedAuth,
      userId: _importedAuth ? '' : _guestUserId,
      nickname: _importedAuth ? '' : _guestNickname,
    );
    final me = await _signedText('GET', '/v1/users/me');
    if (me.status == 401) return const DongpianAuthInfo(signedIn: false);
    if (me.status >= 200 && me.status < 300) {
      final payload = flexMap(_tryDecodeJson(me.body));
      if (payload != null) {
        final user = flexMap(payload['user']);
        final userId = firstNonEmpty([flexStr(payload['id']), flexStr(user?['id'])]);
        final nickname = firstNonEmpty([
          flexStr(payload['display_name']),
          flexStr(payload['nickname']),
          flexStr(user?['display_name']),
          flexStr(user?['nickname']),
        ]);
        final role = firstNonEmpty([flexStr(payload['role']), flexStr(user?['role'])]).toLowerCase();
        final authenticated = payload['authenticated'] is bool
            ? flexBool(payload['authenticated'])
            : user?['authenticated'] is bool
            ? flexBool(user?['authenticated'])
            : null;
        var signedIn = info.signedIn;
        var isGuest = info.isGuest;
        if (authenticated == true || _importedAuth) {
          signedIn = true;
          isGuest = false;
        } else if (role == 'guest' || authenticated == false) {
          signedIn = false;
          isGuest = true;
        }
        info = DongpianAuthInfo(
          signedIn: signedIn,
          isGuest: isGuest,
          userId: userId.isEmpty ? info.userId : userId,
          nickname: nickname.isEmpty ? info.nickname : nickname,
        );
      }
    }
    try {
      final quota = await _signedText('GET', '/v1/users/me/quota', query: {'view': 'summary'});
      if (quota.status >= 200 && quota.status < 300) {
        final parsed = _parseQuota(quota.body);
        info = DongpianAuthInfo(
          signedIn: info.signedIn,
          isGuest: info.isGuest,
          userId: info.userId,
          nickname: info.nickname,
          quotaUsed: parsed.used,
          quotaMax: parsed.limit,
        );
      }
    } on Object {
      // Quota summary is best-effort.
    }
    return info;
  }

  ({int used, int limit}) _parseQuota(String body) {
    final payload = flexMap(_tryDecodeJson(body));
    if (payload == null) return (used: 0, limit: 0);
    for (final candidate in [payload, flexMap(payload['quota']), flexMap(payload['quota_snapshot'])]) {
      if (candidate == null) continue;
      int? pick(List<String> keys) {
        for (final key in keys) {
          if (candidate[key] is num) return flexInt(candidate[key]);
        }
        return null;
      }

      final used = pick(['used_tokens', 'usedTokens', 'quota_used']);
      final limit = pick(['limit_tokens', 'limitTokens', 'quota_max']);
      if (used != null || limit != null) return (used: used ?? 0, limit: limit ?? 0);
    }
    return (used: 0, limit: 0);
  }

  // ------------------------------------------------------------ transport

  Future<Object?> _signedJson(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? payload,
  }) async {
    final result = await _signedText(method, path, query: query, payload: payload);
    if (result.status < 200 || result.status >= 300) {
      throw _apiError(result.status, result.body);
    }
    final trimmed = result.body.trim();
    if (trimmed.isEmpty) return const <String, Object?>{};
    return jsonDecode(trimmed);
  }

  Future<({int status, String body})> _signedText(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? payload,
  }) async {
    final pathAndQuery = query.isEmpty
        ? path
        : '$path?${query.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final bodyText = payload == null ? null : jsonEncode(payload);
    var result = await _openSigned(method, pathAndQuery, bodyText);
    if (result.status == 502 || result.status == 503 || result.status == 504) {
      await Future<void>.delayed(gatewayRetryDelay);
      result = await _openSigned(method, pathAndQuery, bodyText);
    }
    return result;
  }

  Future<({int status, String body})> _openSigned(String method, String pathAndQuery, String? bodyText) async {
    final failedSecret = _secret;
    var result = await _sendSigned(method, pathAndQuery, bodyText, failedSecret);
    if (result.status == 401 && _isInvalidSignature(result.body)) {
      try {
        final rotated = await _refreshSecret(failedSecret);
        if (rotated.isNotEmpty) {
          result = await _sendSigned(method, pathAndQuery, bodyText, rotated);
        }
      } on Object {
        // Return the original 401 below.
      }
    }
    return result;
  }

  bool _isInvalidSignature(String body) {
    if (body.contains('invalid_request_signature')) return true;
    final payload = flexMap(_tryDecodeJson(body));
    return flexStr(flexMap(payload?['error'])?['code']) == 'invalid_request_signature';
  }

  Future<({int status, String body})> _sendSigned(
    String method,
    String pathAndQuery,
    String? bodyText,
    String secret,
  ) async {
    final timestamp = '${_nowMillis()}';
    final nonce = _nonceProvider();
    final headers = <String, String>{
      'User-Agent': dongpianUserAgent,
      'Accept': 'application/json',
      'X-AI-Movie-Site-Host': dongpianSiteHost,
      'x-ai-movie-timestamp': timestamp,
      'x-ai-movie-nonce': nonce,
      'x-ai-movie-signature': signDongpianRequest(
        secret: secret,
        method: method,
        pathAndQuery: pathAndQuery,
        timestamp: timestamp,
        nonce: nonce,
      ),
      'x-ai-movie-client-name': dongpianClientName,
      'x-ai-movie-client-version': dongpianClientVersion,
      'x-ai-movie-protocol-version': dongpianProtocolVersion,
      if (bodyText != null) 'Content-Type': 'application/json',
    };
    final cookieHeader = _cookieHeader();
    if (cookieHeader.isNotEmpty) headers['Cookie'] = cookieHeader;
    final result = await _transport(method, Uri.parse('$_baseUrl$pathAndQuery'), headers, bodyText);
    _captureCookies(result.headers);
    return (status: result.status, body: result.body);
  }

  String _cookieHeader() {
    if (_cookies.isNotEmpty) {
      return _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
    }
    if (_guestToken.isNotEmpty) return '$dongpianSessionCookieName=$_guestToken';
    return '';
  }

  void _captureCookies(Map<String, String> headers) {
    final setCookie = headers['set-cookie'];
    if (setCookie == null || setCookie.isEmpty) return;
    for (final line in setCookie.split('\n')) {
      final pair = line.split(';').first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      final value = pair.substring(eq + 1).trim();
      if (value.isEmpty) {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }

  /// Re-extracts the HMAC secret from the web bundle after a signature
  /// rejection and stores it for later requests.
  Future<String> _refreshSecret(String failedSecret) async {
    if (_secret.isNotEmpty && _secret != failedSecret) return _secret;
    final root = await _transport('GET', Uri.parse('$_baseUrl/'), {'User-Agent': dongpianUserAgent}, null);
    if (root.status < 200 || root.status >= 300) {
      throw DongpianException(root.status, 'bootstrap root HTTP ${root.status}');
    }
    final candidates = <String>[];
    final seen = <String>{};
    void collect(RegExp pattern) {
      for (final match in pattern.allMatches(root.body)) {
        final ref = (match.group(1) ?? '').trim();
        if (ref.isEmpty) continue;
        final resolved = Uri.parse('$_baseUrl/').resolve(ref).toString();
        if (seen.add(resolved)) candidates.add(resolved);
      }
    }

    collect(RegExp(r'''(?:src|href)=["']([^"']*movie-card-runtime-[^"']*\.js[^"']*)["']''', caseSensitive: false));
    collect(RegExp(r'''(?:src|href)=["']([^"']*assets/[^"']+\.js[^"']*)["']''', caseSensitive: false));
    if (candidates.isEmpty) {
      throw const DongpianException(502, 'no runtime JS bundle found in HTML shell');
    }
    for (final bundleUrl in candidates.take(6)) {
      try {
        final bundle = await _transport('GET', Uri.parse(bundleUrl), {'User-Agent': dongpianUserAgent}, null);
        if (bundle.status < 200 || bundle.status >= 300) continue;
        final secret = extractDongpianSecret(bundle.body);
        if (secret.isNotEmpty) {
          _secret = secret;
          return secret;
        }
      } on Object {
        // Try the next bundle candidate.
      }
    }
    throw const DongpianException(502, 'could not extract HMAC secret from runtime bundle');
  }

  DongpianException _apiError(int status, String body) {
    final payload = flexMap(_tryDecodeJson(body));
    if (payload != null) {
      final error = payload['error'];
      if (error is String && error.trim().isNotEmpty) {
        return DongpianException(status, error.trim());
      }
      final errorMap = flexMap(error);
      if (errorMap != null) {
        final message = firstNonEmpty([flexStr(errorMap['message']), flexStr(errorMap['code'])]);
        if (message.isNotEmpty) {
          return DongpianException(status, message, code: flexStr(errorMap['code']));
        }
      }
      if (flexStr(payload['message']).isNotEmpty) {
        return DongpianException(status, flexStr(payload['message']));
      }
    }
    return DongpianException(status, 'HTTP $status');
  }

  Object? _tryDecodeJson(String text) {
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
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
      final text = await response.transform(const Utf8Decoder(allowMalformed: true)).join();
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
