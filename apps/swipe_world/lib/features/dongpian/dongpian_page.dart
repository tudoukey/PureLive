import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/dongpian/dongpian_detail_page.dart';
import 'package:swipe_world/features/dongpian/dongpian_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:vod_dongpian/vod_dongpian.dart';

/// Dongpian （懂片帝） (stage 5, Android only): home feed shelves, catalog
/// browsing by kind, short-drama feed, the on-device follow list,
/// keyword search and `ai_movie_session` cookie import.
class DongpianPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<DongpianPage> createState() => _DongpianPageState();
}

enum _Tab { discover, catalog, short, followed }

class _DongpianPageState extends ConsumerState<DongpianPage> {
  _Tab _tab = _Tab.discover;
  bool _loading = false;
  String? _error;

  List<DongpianFeedSection> _sections = const [];
  String _homeCursor = '';
  bool _homeHasMore = false;

  static const _kinds = ['', 'movie', 'series', 'anime', 'variety', 'short_drama'];
  int _kindIndex = 0;
  List<DongpianCard> _catalogItems = const [];
  int _catalogPage = 0;
  bool _catalogHasMore = false;

  List<DongpianCard> _shortItems = const [];
  String _shortCursor = '';
  bool _shortHasMore = false;

  List<DongpianCard> _followed = const [];
  String? _selectedId;

  DongpianClient get _client => ref.read(dongpianClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadDiscover(reset: true));
  }

  Future<void> _loadDiscover({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _sections = const [];
        _homeCursor = '';
        _error = null;
      }
    });
    try {
      final feed = await _client.homeFeed(cursor: reset ? '' : _homeCursor);
      if (!mounted) return;
      setState(() {
        _sections = reset ? feed.sections : [..._sections, ...feed.sections];
        _homeCursor = feed.nextCursor;
        _homeHasMore = feed.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadCatalog({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _catalogItems = const [];
        _catalogPage = 0;
        _error = null;
      }
    });
    try {
      final page = await _client.browseCatalog(kind: _kinds[_kindIndex], page: _catalogPage + 1);
      if (!mounted) return;
      setState(() {
        _catalogPage = page.page;
        _catalogItems = reset ? page.cards : [..._catalogItems, ...page.cards];
        _catalogHasMore = page.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadShort({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _shortItems = const [];
        _shortCursor = '';
        _error = null;
      }
    });
    try {
      final feed = await _client.shortDramaFeed(cursor: reset ? '' : _shortCursor);
      if (!mounted) return;
      setState(() {
        final cards = [for (final item in feed.items) item.card];
        _shortItems = reset ? cards : [..._shortItems, ...cards];
        _shortCursor = feed.nextCursor;
        _shortHasMore = feed.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadFollowed() async {
    final payloads = await FilmMarks.list(ref, 'follow', 'dongpian');
    if (mounted) {
      setState(() => _followed = [for (final payload in payloads) dongpianCardFromPayload(payload)]);
    }
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    switch (tab) {
      case _Tab.discover:
        if (_sections.isEmpty) unawaited(_loadDiscover(reset: true));
      case _Tab.catalog:
        if (_catalogItems.isEmpty) unawaited(_loadCatalog(reset: true));
      case _Tab.short:
        if (_shortItems.isEmpty) unawaited(_loadShort(reset: true));
      case _Tab.followed:
        unawaited(_loadFollowed());
    }
  }

  void _openCard(DongpianCard card) {
    if (card.id.isEmpty) return;
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selectedId = card.id);
      return;
    }
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => DongpianDetailPage(variantId: card.id)))
          .then((_) {
            if (_tab == _Tab.followed) unawaited(_loadFollowed());
          }),
    );
  }

  String _kindLabel(String kind) => switch (kind) {
    'movie' => i18n('dongpian_kind_movie'),
    'series' => i18n('dongpian_kind_series'),
    'anime' => i18n('dongpian_kind_anime'),
    'variety' => i18n('dongpian_kind_variety'),
    'short_drama' => i18n('dongpian_kind_short'),
    _ => i18n('dongpian_kind_all'),
  };

  void _closeDetail() {
    setState(() => _selectedId = null);
    if (_tab == _Tab.followed) unawaited(_loadFollowed());
  }

  @override
  Widget build(BuildContext context) {
    final glass = vodGlassTopBarEnabled(ref);
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        title: Text(i18n('dongpian_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('film_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const DongpianSearchPage())),
          ),
          IconButton(
            icon: const Icon(AppIcons.account),
            tooltip: i18n('dongpian_cookie'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const DongpianCookiePage())),
          ),
        ],
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: AdaptiveListDetail(
          list: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: SegmentedButton<_Tab>(
                  segments: [
                    ButtonSegment(value: _Tab.discover, label: Text(i18n('dongpian_tab_discover'))),
                    ButtonSegment(value: _Tab.catalog, label: Text(i18n('dongpian_tab_catalog'))),
                    ButtonSegment(value: _Tab.short, label: Text(i18n('dongpian_tab_short'))),
                    ButtonSegment(value: _Tab.followed, label: Text(i18n('film_tab_followed'))),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (selection) => _selectTab(selection.single),
                ),
              ),
              if (_tab == _Tab.catalog)
                FilmChipRow(
                  labels: [for (final kind in _kinds) _kindLabel(kind)],
                  selected: _kindIndex,
                  onSelected: (index) {
                    setState(() => _kindIndex = index);
                    unawaited(_loadCatalog(reset: true));
                  },
                ),
              Expanded(child: _body()),
            ],
          ),
          detail: _selectedId == null ? null : DongpianDetailPage(key: ValueKey(_selectedId), variantId: _selectedId!),
          onCloseDetail: _closeDetail,
        ),
      ),
    );
  }

  Widget _body() {
    if (_tab == _Tab.followed) {
      if (_followed.isEmpty) return Center(child: Text(i18n('dongpian_followed_empty')));
      return FilmGrid(
        cards: [for (final card in _followed) DongpianCardWidget(card: card, onTap: () => _openCard(card))],
      );
    }
    final empty = switch (_tab) {
      _Tab.discover => _sections.isEmpty,
      _Tab.catalog => _catalogItems.isEmpty,
      _Tab.short => _shortItems.isEmpty,
      _Tab.followed => true,
    };
    if (_loading && empty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return FilmErrorView(
        message: error,
        onRetry: () => unawaited(switch (_tab) {
          _Tab.catalog => _loadCatalog(reset: true),
          _Tab.short => _loadShort(reset: true),
          _ => _loadDiscover(reset: true),
        }),
      );
    }
    if (empty) return Center(child: Text(i18n('film_empty')));
    return switch (_tab) {
      _Tab.discover => _discoverBody(),
      _Tab.catalog => FilmGrid(
        cards: [for (final card in _catalogItems) DongpianCardWidget(card: card, onTap: () => _openCard(card))],
        hasMore: _catalogHasMore,
        onMore: _loading ? null : () => unawaited(_loadCatalog()),
      ),
      _Tab.short => FilmGrid(
        cards: [for (final card in _shortItems) DongpianCardWidget(card: card, onTap: () => _openCard(card))],
        hasMore: _shortHasMore,
        onMore: _loading ? null : () => unawaited(_loadShort()),
      ),
      _Tab.followed => const SizedBox.shrink(),
    };
  }

  Widget _discoverBody() {
    return ListView.builder(
      itemCount: _sections.length + (_homeHasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _sections.length) {
          return TextButton(
            onPressed: _loading ? null : () => unawaited(_loadDiscover()),
            child: Text(i18n('load_more')),
          );
        }
        final section = _sections[index];
        if (section.cards.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(section.title, style: Theme.of(context).textTheme.titleMedium),
            ),
            SizedBox(
              height: 200,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: section.cards.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) => SizedBox(
                  width: 110,
                  child: DongpianCardWidget(card: section.cards[i], onTap: () => _openCard(section.cards[i])),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Search page: suggestions while typing, then catalog results.
class DongpianSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<DongpianSearchPage> createState() => _DongpianSearchPageState();
}

class _DongpianSearchPageState extends ConsumerState<DongpianSearchPage> {
  final TextEditingController _query = TextEditingController();
  List<DongpianSuggestion> _suggestions = const [];
  List<DongpianCard> _items = const [];
  int _page = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _suggest(String prefix) async {
    if (prefix.trim().isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    try {
      final suggestions = await ref.read(dongpianClientProvider).suggest(prefix);
      if (mounted && !_searched) setState(() => _suggestions = suggestions);
    } on Object {
      // Suggestions are optional.
    }
  }

  Future<void> _search({bool reset = true}) async {
    final query = _query.text.trim();
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _searched = true;
      if (reset) {
        _items = const [];
        _page = 0;
        _error = null;
      }
    });
    try {
      final page = await ref.read(dongpianClientProvider).searchCatalog(query, page: _page + 1);
      if (!mounted) return;
      setState(() {
        _page = page.page;
        _items = reset ? page.cards : [..._items, ...page.cards];
        _hasMore = page.hasMore;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: i18n('dongpian_search_hint'), border: InputBorder.none),
          onChanged: (value) {
            setState(() => _searched = false);
            unawaited(_suggest(value));
          },
          onSubmitted: (_) => unawaited(_search()),
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('film_search'),
            onPressed: () => unawaited(_search()),
          ),
        ],
      ),
      body: _searched ? _results() : _suggestionList(),
    );
  }

  Widget _suggestionList() {
    if (_suggestions.isEmpty) return Center(child: Text(i18n('dongpian_search_hint')));
    return ListView(
      children: [
        for (final suggestion in _suggestions)
          ListTile(
            title: Text(suggestion.label),
            subtitle: suggestion.subtitle.isEmpty ? null : Text(suggestion.subtitle),
            onTap: () {
              if (suggestion.variantId.isNotEmpty) {
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => DongpianDetailPage(variantId: suggestion.variantId)));
              } else {
                _query.text = suggestion.label;
                unawaited(_search());
              }
            },
          ),
      ],
    );
  }

  Widget _results() {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error case final error?) {
      return FilmErrorView(message: error, onRetry: () => unawaited(_search()));
    }
    if (_items.isEmpty) return Center(child: Text(i18n('film_empty')));
    return FilmGrid(
      cards: [
        for (final card in _items)
          DongpianCardWidget(
            card: card,
            onTap: () =>
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => DongpianDetailPage(variantId: card.id))),
          ),
      ],
      hasMore: _hasMore,
      onMore: _loading ? null : () => unawaited(_search(reset: false)),
    );
  }
}

/// Cookie import: paste an `ai_movie_session` value (or a full Cookie
/// header); it is sealed in the secret store and applied to the client.
/// Without one the client runs as an auto-created guest.
class DongpianCookiePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<DongpianCookiePage> createState() => _DongpianCookiePageState();
}

class _DongpianCookiePageState extends ConsumerState<DongpianCookiePage> {
  final TextEditingController _cookie = TextEditingController();
  DongpianAuthInfo? _auth;
  bool _busy = false;
  String? _message;

  DongpianClient get _client => ref.read(dongpianClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAuth());
  }

  @override
  void dispose() {
    _cookie.dispose();
    super.dispose();
  }

  Future<void> _refreshAuth() async {
    try {
      final auth = await _client.authStatus();
      if (mounted) setState(() => _auth = auth);
    } on Object {
      if (mounted) setState(() => _auth = const DongpianAuthInfo(signedIn: false));
    }
  }

  Future<void> _import() async {
    final raw = _cookie.text.trim();
    if (raw.isEmpty || _busy) return;
    final String token;
    try {
      token = parseDongpianSessionCookie(raw);
    } on FormatException {
      setState(() => _message = i18n('dongpian_cookie_invalid'));
      return;
    }
    if (token.isEmpty) {
      setState(() => _message = i18n('dongpian_cookie_invalid'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _client.importCookie(raw);
      await ref.read(storeProvider).secrets.write(FilmSecrets.dongpianCookie, raw);
      _cookie.clear();
      await _refreshAuth();
      if (mounted) setState(() => _message = i18n('dongpian_cookie_saved'));
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    _client.logout();
    await ref.read(storeProvider).secrets.write(FilmSecrets.dongpianCookie, null);
    if (!mounted) return;
    setState(() {
      _auth = const DongpianAuthInfo(signedIn: false);
      _message = i18n('dongpian_cookie_cleared');
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    return Scaffold(
      appBar: AppBar(title: Text(i18n('dongpian_cookie'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(AppIcons.account),
            title: Text(
              auth == null
                  ? i18n('dongpian_guest')
                  : auth.signedIn
                  ? i18n('film_logged_in_as', args: {'name': auth.nickname.isEmpty ? auth.userId : auth.nickname})
                  : i18n('dongpian_guest'),
            ),
            subtitle: Text(i18n('dongpian_cookie_desc')),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cookie,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(hintText: i18n('dongpian_cookie_hint'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : () => unawaited(_import()), child: Text(i18n('dongpian_cookie'))),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy ? null : () => unawaited(_clear()),
            child: Text(i18n('dongpian_clear_cookie')),
          ),
          if (_message case final message?) ...[const SizedBox(height: 16), Text(message, textAlign: TextAlign.center)],
        ],
      ),
    );
  }
}
