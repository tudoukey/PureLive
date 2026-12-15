import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/features/fanqie/fanqie_cookie_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_detail_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_search_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_shelf_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/film_marks.dart';

/// Fanqie novels (stage 6, Android only): the bookstore with recommend,
/// category and ranking tabs, plus search, the bookshelf and cookie
/// import in the app bar.
class FanqiePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<FanqiePage> createState() => _FanqiePageState();
}

enum _Tab { recommend, categories, ranking }

const int _pageSize = 20;

class _FanqiePageState extends ConsumerState<FanqiePage> {
  _Tab _tab = _Tab.recommend;
  FanqieBook? _selected;

  List<FanqieBook> _recommended = const [];
  int _recommendPage = 0;
  bool _recommendMore = false;
  bool _recommendLoading = false;
  String? _recommendError;

  List<FanqieCategory> _categories = const [];
  String _gender = '';
  int _categoryIndex = 0;
  List<FanqieBook> _categoryBooks = const [];
  int _categoryPage = 0;
  bool _categoryMore = false;
  bool _categoryLoading = false;
  String? _categoryError;

  List<FanqieBook> _ranking = const [];
  int _rankingPage = 0;
  bool _rankingMore = false;
  bool _rankingLoading = false;
  String? _rankingError;

  FanqieClient get _client => ref.read(fanqieClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecommend(reset: true));
  }

  void _openBook(FanqieBook book) {
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selected = book);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FanqieDetailPage(bookId: fanqieText(book.id), initialBook: book),
      ),
    );
  }

  Future<void> _loadRecommend({bool reset = false}) async {
    if (_recommendLoading) return;
    setState(() {
      _recommendLoading = true;
      if (reset) {
        _recommended = const [];
        _recommendPage = 0;
        _recommendError = null;
      }
    });
    try {
      final books = await _client.recommend(page: _recommendPage);
      if (!mounted) return;
      setState(() {
        _recommendPage++;
        _recommended = reset ? books : [..._recommended, ...books];
        _recommendMore = books.length >= _pageSize;
        _recommendLoading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _recommendLoading = false;
        _recommendError = '$e';
      });
    }
  }

  /// Categories of the selected gender channel (all when none reported).
  List<FanqieCategory> get _visibleCategories => [
    for (final category in _categories)
      if (_gender.isEmpty || fanqieText(category.gender) == _gender) category,
  ];

  List<String> get _genders {
    final seen = <String>{};
    return [
      for (final category in _categories)
        if (fanqieText(category.gender).isNotEmpty && seen.add(fanqieText(category.gender)))
          fanqieText(category.gender),
    ];
  }

  Future<void> _loadCategories({bool reset = false}) async {
    if (_categoryLoading) return;
    setState(() {
      _categoryLoading = true;
      if (reset) {
        _categoryBooks = const [];
        _categoryPage = 0;
        _categoryError = null;
      }
    });
    try {
      if (_categories.isEmpty) {
        // One call per channel: an unfiltered call reports no gender.
        final male = await _client.categories(gender: '1');
        final female = await _client.categories(gender: '0');
        _categories = [...male, ...female];
        final genders = _genders;
        if (_gender.isEmpty && genders.isNotEmpty) _gender = genders.first;
      }
      final visible = _visibleCategories;
      if (visible.isEmpty) {
        if (mounted) setState(() => _categoryLoading = false);
        return;
      }
      _categoryIndex = _categoryIndex.clamp(0, visible.length - 1);
      final books = await _client.categoryBooks(
        fanqieText(visible[_categoryIndex].id),
        page: _categoryPage,
        gender: _gender,
      );
      if (!mounted) return;
      setState(() {
        _categoryPage++;
        _categoryBooks = reset ? books : [..._categoryBooks, ...books];
        _categoryMore = books.length >= _pageSize;
        _categoryLoading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _categoryLoading = false;
        _categoryError = '$e';
      });
    }
  }

  Future<void> _loadRanking({bool reset = false}) async {
    if (_rankingLoading) return;
    setState(() {
      _rankingLoading = true;
      if (reset) {
        _ranking = const [];
        _rankingPage = 0;
        _rankingError = null;
      }
    });
    try {
      final books = await _client.ranking(page: _rankingPage);
      if (!mounted) return;
      setState(() {
        _rankingPage++;
        _ranking = reset ? books : [..._ranking, ...books];
        _rankingMore = books.length >= _pageSize;
        _rankingLoading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _rankingLoading = false;
        _rankingError = '$e';
      });
    }
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    switch (tab) {
      case _Tab.recommend:
        if (_recommended.isEmpty) unawaited(_loadRecommend(reset: true));
      case _Tab.categories:
        if (_categoryBooks.isEmpty) unawaited(_loadCategories(reset: true));
      case _Tab.ranking:
        if (_ranking.isEmpty) unawaited(_loadRanking(reset: true));
    }
  }

  String _genderLabel(String gender) => switch (gender.toLowerCase()) {
    'male' || '1' || '男' || '男频' => i18n('fanqie_gender_male'),
    'female' || '0' || '2' || '女' || '女频' => i18n('fanqie_gender_female'),
    _ => gender,
  };

  @override
  Widget build(BuildContext context) {
    final glass = vodGlassTopBarEnabled(ref);
    final selected = _selected;
    return Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(
        glass: glass,
        title: Text(i18n('fanqie_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('film_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const FanqieSearchPage())),
          ),
          IconButton(
            icon: const Icon(AppIcons.biliFavorite),
            tooltip: i18n('fanqie_shelf'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const FanqieShelfPage())),
          ),
          IconButton(
            icon: const Icon(AppIcons.account),
            tooltip: i18n('fanqie_cookie'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const FanqieCookiePage())),
          ),
        ],
      ),
      body: GlassAppBarInset(
        glass: glass,
        child: AdaptiveListDetail(
          list: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: SegmentedButton<_Tab>(
                  segments: [
                    ButtonSegment(value: _Tab.recommend, label: Text(i18n('fanqie_tab_recommend'))),
                    ButtonSegment(value: _Tab.categories, label: Text(i18n('fanqie_tab_categories'))),
                    ButtonSegment(value: _Tab.ranking, label: Text(i18n('fanqie_tab_ranking'))),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (selection) => _selectTab(selection.single),
                ),
              ),
              if (_tab == _Tab.categories && _genders.length > 1)
                FilmChipRow(
                  labels: [for (final gender in _genders) _genderLabel(gender)],
                  selected: _genders.indexOf(_gender),
                  onSelected: (index) {
                    setState(() {
                      _gender = _genders[index];
                      _categoryIndex = 0;
                    });
                    unawaited(_loadCategories(reset: true));
                  },
                ),
              if (_tab == _Tab.categories && _visibleCategories.isNotEmpty)
                FilmChipRow(
                  labels: [for (final category in _visibleCategories) fanqieText(category.name)],
                  selected: _categoryIndex.clamp(0, _visibleCategories.length - 1),
                  onSelected: (index) {
                    setState(() => _categoryIndex = index);
                    unawaited(_loadCategories(reset: true));
                  },
                ),
              Expanded(child: _body()),
            ],
          ),
          detail: selected == null
              ? null
              : FanqieDetailPage(
                  key: ValueKey(fanqieText(selected.id)),
                  bookId: fanqieText(selected.id),
                  initialBook: selected,
                ),
          onCloseDetail: () => setState(() => _selected = null),
        ),
      ),
    );
  }

  Widget _body() => switch (_tab) {
    _Tab.recommend => _gridBody(
      books: _recommended,
      loading: _recommendLoading,
      error: _recommendError,
      hasMore: _recommendMore,
      onMore: () => unawaited(_loadRecommend()),
      onRetry: () => unawaited(_loadRecommend(reset: true)),
    ),
    _Tab.categories => _gridBody(
      books: _categoryBooks,
      loading: _categoryLoading,
      error: _categoryError,
      hasMore: _categoryMore,
      onMore: () => unawaited(_loadCategories()),
      onRetry: () => unawaited(_loadCategories(reset: true)),
    ),
    _Tab.ranking => _rankingBody(),
  };

  Widget _gridBody({
    required List<FanqieBook> books,
    required bool loading,
    required String? error,
    required bool hasMore,
    required VoidCallback onMore,
    required VoidCallback onRetry,
  }) {
    if (loading && books.isEmpty) return const Center(child: CircularProgressIndicator());
    if (error != null && books.isEmpty) return FanqieErrorView(message: error, onRetry: onRetry);
    if (books.isEmpty) return Center(child: Text(i18n('film_empty')));
    return FilmGrid(
      cards: [for (final book in books) FanqieBookCard(book: book, onTap: () => _openBook(book))],
      hasMore: hasMore,
      onMore: loading ? null : onMore,
    );
  }

  Widget _rankingBody() {
    if (_rankingLoading && _ranking.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_rankingError case final error? when _ranking.isEmpty) {
      return FanqieErrorView(message: error, onRetry: () => unawaited(_loadRanking(reset: true)));
    }
    if (_ranking.isEmpty) return Center(child: Text(i18n('film_empty')));
    return ListView.builder(
      itemCount: _ranking.length + (_rankingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _ranking.length) {
          return TextButton(
            onPressed: _rankingLoading ? null : () => unawaited(_loadRanking()),
            child: Text(i18n('load_more')),
          );
        }
        final book = _ranking[index];
        return FanqieBookTile(book: book, rank: index + 1, onTap: () => _openBook(book));
      },
    );
  }
}
