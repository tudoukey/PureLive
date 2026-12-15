import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/film_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/renren/renren_detail_page.dart';
import 'package:swipe_world/features/renren/renren_widgets.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';
import 'package:swipe_world/shared/film_marks.dart';
import 'package:vod_renren/vod_renren.dart';

/// Renren Video (stage 5, Android only): home channels, rank boards,
/// filter search, the on-device follow list, keyword search and
/// QR/SMS sign-in.
class RenrenPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<RenrenPage> createState() => _RenrenPageState();
}

enum _Tab { discover, rank, filter, followed }

class _RenrenPageState extends ConsumerState<RenrenPage> {
  _Tab _tab = _Tab.discover;
  bool _loading = false;
  String? _error;

  List<RenrenChannel> _channels = const [];
  int _channelIndex = 0;
  List<RenrenSection> _sections = const [];
  int _homePage = 0;
  bool _homeHasMore = false;

  List<RenrenRankBoard> _boards = const [];
  int _boardIndex = 0;
  List<RenrenDrama> _rankItems = const [];
  int _rankPage = 0;
  bool _rankHasMore = false;

  List<RenrenFilterRow> _filterRows = const [];
  final Map<String, String> _filterValues = {};
  List<RenrenDrama> _filterItems = const [];
  int _filterPage = 0;
  bool _filterHasMore = false;

  List<RenrenDrama> _followed = const [];
  String? _selectedId;

  RenrenClient get _client => ref.read(renrenClientProvider);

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
        _homePage = 0;
        _error = null;
      }
    });
    try {
      if (_channels.isEmpty) {
        try {
          _channels = await _client.categories();
        } on Object {
          _channels = const [];
        }
      }
      final position = _channels.isEmpty ? 'CHANNEL_INDEX' : _channels[_channelIndex].position;
      final home = await _client.homePage(position: position, page: _homePage + 1);
      if (!mounted) return;
      setState(() {
        _homePage = home.page;
        _sections = reset ? home.sections : [..._sections, ...home.sections];
        _homeHasMore = home.hasMore;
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

  Future<void> _loadRank({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _rankItems = const [];
        _rankPage = 0;
        _error = null;
      }
    });
    try {
      if (_boards.isEmpty) {
        final containers = await _client.rankHome();
        _boards = [for (final container in containers) ...container.boards];
      }
      if (_boards.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final page = await _client.rankList(_boards[_boardIndex].id, page: _rankPage + 1);
      if (!mounted) return;
      setState(() {
        _rankPage = page.page;
        _rankItems = reset ? page.items : [..._rankItems, ...page.items];
        _rankHasMore = page.hasMore;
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

  Future<void> _loadFilter({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _filterItems = const [];
        _filterPage = 0;
        _error = null;
      }
    });
    try {
      if (_filterRows.isEmpty) _filterRows = await _client.filterPanel();
      final page = await _client.filterSearch(
        RenrenFilterQuery(
          dramaType: _filterValues['dramaType'] ?? '',
          area: _filterValues['area'] ?? '',
          year: _filterValues['year'] ?? '',
          plotType: _filterValues['plotType'] ?? '',
          sort: _filterValues['sort'] ?? '',
          contentLabel: _filterValues['contentLabel'] ?? '',
          page: _filterPage + 1,
        ),
      );
      if (!mounted) return;
      setState(() {
        _filterPage = page.page;
        _filterItems = reset ? page.items : [..._filterItems, ...page.items];
        _filterHasMore = page.hasMore;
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
    final payloads = await FilmMarks.list(ref, 'follow', 'renren');
    if (mounted) {
      setState(() => _followed = [for (final payload in payloads) renrenDramaFromPayload(payload)]);
    }
  }

  void _selectTab(_Tab tab) {
    setState(() => _tab = tab);
    switch (tab) {
      case _Tab.discover:
        if (_sections.isEmpty) unawaited(_loadDiscover(reset: true));
      case _Tab.rank:
        if (_rankItems.isEmpty) unawaited(_loadRank(reset: true));
      case _Tab.filter:
        if (_filterItems.isEmpty) unawaited(_loadFilter(reset: true));
      case _Tab.followed:
        unawaited(_loadFollowed());
    }
  }

  void _openDrama(String id) {
    if (adaptiveTwoPaneActive(context)) {
      setState(() => _selectedId = id);
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RenrenDetailPage(dramaId: id))).then((_) {
        if (_tab == _Tab.followed) unawaited(_loadFollowed());
      }),
    );
  }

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
        title: Text(i18n('renren_title')),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.search),
            tooltip: i18n('film_search'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const RenrenSearchPage())),
          ),
          IconButton(
            icon: const Icon(AppIcons.account),
            tooltip: i18n('film_login'),
            onPressed: () =>
                Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const RenrenLoginPage())),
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
                    ButtonSegment(value: _Tab.discover, label: Text(i18n('renren_tab_discover'))),
                    ButtonSegment(value: _Tab.rank, label: Text(i18n('renren_tab_rank'))),
                    ButtonSegment(value: _Tab.filter, label: Text(i18n('renren_tab_filter'))),
                    ButtonSegment(value: _Tab.followed, label: Text(i18n('film_tab_followed'))),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (selection) => _selectTab(selection.single),
                ),
              ),
              if (_tab == _Tab.discover && _channels.isNotEmpty)
                FilmChipRow(
                  labels: [for (final channel in _channels) channel.name],
                  selected: _channelIndex,
                  onSelected: (index) {
                    setState(() => _channelIndex = index);
                    unawaited(_loadDiscover(reset: true));
                  },
                ),
              if (_tab == _Tab.rank && _boards.isNotEmpty)
                FilmChipRow(
                  labels: [for (final board in _boards) board.name],
                  selected: _boardIndex,
                  onSelected: (index) {
                    setState(() => _boardIndex = index);
                    unawaited(_loadRank(reset: true));
                  },
                ),
              if (_tab == _Tab.filter)
                for (final row in _filterRows)
                  FilmChipRow(
                    labels: [for (final option in row.options) option.name],
                    selected: row.options.indexWhere((option) => option.value == (_filterValues[row.type] ?? '')),
                    onSelected: (index) {
                      setState(() => _filterValues[row.type] = row.options[index].value);
                      unawaited(_loadFilter(reset: true));
                    },
                  ),
              Expanded(child: _body()),
            ],
          ),
          detail: _selectedId == null ? null : RenrenDetailPage(key: ValueKey(_selectedId), dramaId: _selectedId!),
          onCloseDetail: _closeDetail,
        ),
      ),
    );
  }

  Widget _body() {
    if (_tab == _Tab.followed) {
      if (_followed.isEmpty) return Center(child: Text(i18n('renren_followed_empty')));
      return FilmGrid(
        cards: [for (final drama in _followed) RenrenDramaCard(drama: drama, onTap: () => _openDrama(drama.id))],
      );
    }
    final items = switch (_tab) {
      _Tab.rank => _rankItems,
      _Tab.filter => _filterItems,
      _ => const <RenrenDrama>[],
    };
    if (_loading && _sections.isEmpty && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return FilmErrorView(
        message: error,
        onRetry: () => unawaited(switch (_tab) {
          _Tab.rank => _loadRank(reset: true),
          _Tab.filter => _loadFilter(reset: true),
          _ => _loadDiscover(reset: true),
        }),
      );
    }
    return switch (_tab) {
      _Tab.discover => _discoverBody(),
      _Tab.rank => _rankBody(),
      _Tab.filter =>
        items.isEmpty
            ? Center(child: Text(i18n('film_empty')))
            : FilmGrid(
                cards: [for (final drama in items) RenrenDramaCard(drama: drama, onTap: () => _openDrama(drama.id))],
                hasMore: _filterHasMore,
                onMore: _loading ? null : () => unawaited(_loadFilter()),
              ),
      _Tab.followed => const SizedBox.shrink(),
    };
  }

  Widget _discoverBody() {
    if (_sections.isEmpty) return Center(child: Text(i18n('film_empty')));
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(section.name, style: Theme.of(context).textTheme.titleMedium),
            ),
            SizedBox(
              height: 200,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: section.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) => SizedBox(
                  width: 110,
                  child: RenrenDramaCard(drama: section.items[i], onTap: () => _openDrama(section.items[i].id)),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _rankBody() {
    if (_rankItems.isEmpty) return Center(child: Text(i18n('film_empty')));
    return ListView.builder(
      itemCount: _rankItems.length + (_rankHasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _rankItems.length) {
          return TextButton(onPressed: _loading ? null : () => unawaited(_loadRank()), child: Text(i18n('load_more')));
        }
        final drama = _rankItems[index];
        return ListTile(
          leading: SizedBox(
            width: 48,
            height: 64,
            child: FilmCover(url: drama.coverUrl, headers: _client.mediaHeaders),
          ),
          title: Text('${index + 1}. ${drama.title}'),
          subtitle: Text(
            [
              if (drama.score.isNotEmpty) drama.score,
              if (drama.statusText.isNotEmpty) drama.statusText,
              if (drama.actors.isNotEmpty) drama.actors,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _openDrama(drama.id),
        );
      },
    );
  }
}

/// Search page: hot searches first, then keyword results.
class RenrenSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<RenrenSearchPage> createState() => _RenrenSearchPageState();
}

class _RenrenSearchPageState extends ConsumerState<RenrenSearchPage> {
  final TextEditingController _query = TextEditingController();
  List<RenrenHotSearchItem> _hot = const [];
  List<RenrenDrama> _items = const [];
  String _cursor = '';
  bool _hasMore = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHot());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadHot() async {
    try {
      final hot = await ref.read(renrenClientProvider).hotSearch();
      if (mounted) setState(() => _hot = hot);
    } on Object {
      // Search still works without the hot list.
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
        _cursor = '';
        _error = null;
      }
    });
    try {
      final page = await ref.read(renrenClientProvider).search(query, searchAfter: reset ? '' : _cursor);
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : [..._items, ...page.items];
        _cursor = page.nextCursor;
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
          decoration: InputDecoration(hintText: i18n('renren_search_hint'), border: InputBorder.none),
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
      body: _searched ? _results() : _hotList(),
    );
  }

  Widget _hotList() {
    if (_hot.isEmpty) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(i18n('film_hot_search'), style: Theme.of(context).textTheme.titleMedium),
        for (final item in _hot)
          ListTile(
            title: Text(item.title),
            subtitle: Text([if (item.score.isNotEmpty) item.score, if (item.year.isNotEmpty) item.year].join(' · ')),
            trailing: Text(item.heat),
            onTap: () {
              if (item.dramaId.isNotEmpty) {
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => RenrenDetailPage(dramaId: item.dramaId)));
              } else {
                _query.text = item.title;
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
        for (final drama in _items)
          RenrenDramaCard(
            drama: drama,
            onTap: () =>
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => RenrenDetailPage(dramaId: drama.id))),
          ),
      ],
      hasMore: _hasMore,
      onMore: _loading ? null : () => unawaited(_search(reset: false)),
    );
  }
}

/// Sign-in page: QR scan or SMS code, per the client API. The session
/// token and device id persist in the sealed secret store.
class RenrenLoginPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<RenrenLoginPage> createState() => _RenrenLoginPageState();
}

class _RenrenLoginPageState extends ConsumerState<RenrenLoginPage> {
  final TextEditingController _mobile = TextEditingController();
  final TextEditingController _code = TextEditingController();
  RenrenAccount? _account;
  RenrenQrSession? _qr;
  bool _qrExpired = false;
  bool _busy = false;
  String? _message;
  Timer? _pollTimer;

  RenrenClient get _client => ref.read(renrenClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _mobile.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_client.loggedIn) {
      try {
        final account = await _client.profile();
        if (mounted && account != null) setState(() => _account = account);
        if (account == null) await _persistToken('');
      } on Object {
        if (mounted) setState(() => _account = _client.currentAccount);
      }
    }
    if (_account == null) unawaited(_startQr());
  }

  Future<void> _persistToken(String token) async {
    final secrets = ref.read(storeProvider).secrets;
    await secrets.write(FilmSecrets.renrenToken, token.isEmpty ? null : token);
    await secrets.write(FilmSecrets.renrenDevice, _client.deviceId);
  }

  Future<void> _startQr() async {
    _pollTimer?.cancel();
    setState(() {
      _qr = null;
      _qrExpired = false;
      _message = null;
    });
    try {
      final session = await _client.qrStart();
      if (!mounted) return;
      setState(() => _qr = session);
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_pollQr(session.mark)));
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    }
  }

  Future<void> _pollQr(String mark) async {
    try {
      final poll = await _client.qrPoll(mark);
      if (!mounted) return;
      switch (poll.status) {
        case RenrenQrStatus.waiting:
          return;
        case RenrenQrStatus.expired:
          _pollTimer?.cancel();
          setState(() => _qrExpired = true);
        case RenrenQrStatus.success:
          _pollTimer?.cancel();
          await _persistToken(poll.account.token);
          if (mounted) {
            setState(() {
              _account = poll.account;
              _message = i18n('renren_login_success');
            });
          }
      }
    } on Object {
      // Keep polling; a transient failure is not an expiry.
    }
  }

  Future<void> _sendCode() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await _client.sendSmsCode(_mobile.text);
      if (mounted) setState(() => _message = i18n('renren_code_sent'));
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginSms() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final account = await _client.loginWithSms(_mobile.text, _code.text);
      await _persistToken(account.token);
      if (mounted) {
        setState(() {
          _account = account;
          _message = i18n('renren_login_success');
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await _client.logout();
    await _persistToken('');
    if (!mounted) return;
    setState(() {
      _account = null;
      _message = null;
    });
    unawaited(_startQr());
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    return Scaffold(
      appBar: AppBar(title: Text(i18n('film_login'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (account != null) ...[
            ListTile(
              leading: const Icon(AppIcons.account),
              title: Text(
                i18n('film_logged_in_as', args: {'name': account.nickname.isEmpty ? account.id : account.nickname}),
              ),
              subtitle: Text(
                [if (account.mobile.isNotEmpty) account.mobile, if (account.isVip) i18n('film_vip')].join(' · '),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => unawaited(_logout()), child: Text(i18n('film_logout'))),
          ] else ...[
            Text(i18n('renren_login_qr'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(i18n('renren_login_hint')),
            const SizedBox(height: 12),
            Center(
              child: _qr == null
                  ? const Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())
                  : QrCodeWidget(data: _qr!.content, size: 200),
            ),
            if (_qrExpired)
              Center(
                child: TextButton(onPressed: () => unawaited(_startQr()), child: Text(i18n('renren_qr_expired'))),
              )
            else if (_qr != null)
              Center(child: Text(i18n('renren_qr_waiting'))),
            const Divider(height: 32),
            Text(i18n('renren_login_sms'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _mobile,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: i18n('renren_mobile'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: i18n('renren_sms_code'), border: const OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _busy ? null : () => unawaited(_sendCode()),
                  child: Text(i18n('renren_send_code')),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : () => unawaited(_loginSms()), child: Text(i18n('film_login'))),
          ],
          if (_message case final message?) ...[const SizedBox(height: 16), Text(message, textAlign: TextAlign.center)],
        ],
      ),
    );
  }
}
