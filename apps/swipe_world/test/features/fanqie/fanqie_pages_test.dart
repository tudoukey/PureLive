// The fake server encrypts chapters with the protocol package's own
// AES helpers, which are not part of its public API.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:read_fanqie/src/crypto.dart';
import 'package:swipe_world/app/fanqie_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/features/fanqie/fanqie_detail_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_page.dart';
import 'package:swipe_world/features/fanqie/fanqie_reader_settings.dart';
import 'package:swipe_world/shared/navigation/home_menu_button.dart';

import '../../support.dart';

typedef _Result = ({int status, Map<String, String> headers, String body, Uri finalUri});

_Result _ok(Object? json, Uri uri) =>
    (status: 200, headers: const {}, body: json is String ? json : jsonEncode(json), finalUri: uri);

/// Offline Fanqie fake: web recommend/ranking/category lists plus the
/// app channel (device register, directory, encrypted chapter content),
/// mirroring the protocol package's own fake server.
final class _FakeFanqieServer {
  bool _keyRegistered = false;

  static final Uint8List _contentKey = hexDecode('0123456789abcdeffedcba9876543210');
  static final Uint8List _staticKey = hexDecode('ac25c67ddd8f38c1b37a2348828e222e');

  Future<_Result> call(String method, Uri uri, Map<String, String> headers, String? body) async {
    switch (uri.path) {
      case '/api/rank/recommend/list':
        return _ok({
          'code': 0,
          'data': {
            'list': [
              {'bookId': '999', 'bookName': '测试之书', 'author': '匿名作者', 'category': '都市脑洞', 'score': '9.4'},
            ],
          },
        }, uri);
      case '/api/author/misc/top_book_list/v1/':
        return _ok({
          'code': 0,
          'data': {
            'book_list': [
              {'book_id': '999', 'book_name': '排行之书', 'author': '匿名作者'},
            ],
          },
        }, uri);
      case '/api/author/book/category_list/v0/':
        return _ok({
          'code': 0,
          'data': [
            {'category_id': 1140, 'label': '主分类', 'name': uri.queryParameters['gender'] == '0' ? '现代言情' : '东方仙侠'},
          ],
        }, uri);
      case '/api/rank/category/list':
        return _ok({
          'code': 0,
          'data': {
            'book_list': [
              {'book_id': '999', 'book_name': '分类之书', 'author': '匿名作者'},
            ],
          },
        }, uri);
      case '/service/2/device_register/':
        return _ok({'device_id_str': '987654321012345678', 'install_id_str': '876543210987654321'}, uri);
      case '/reading/crypt/registerkey':
        _keyRegistered = true;
        final iv = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
        final cipher = Aes.encryptCbcRaw(_staticKey, iv, Aes.pkcs7Pad(_contentKey));
        return _ok({
          'data': {
            'key': base64Encode([...iv, ...cipher]),
            'keyver': 0,
          },
        }, uri);
      case '/reading/reader/full/v':
        return _readerFull(uri);
      case '/reading/bookapi/directory/all_items/v':
        return _directory(uri);
      default:
        return (status: 404, headers: const <String, String>{}, body: '{}', finalUri: uri);
    }
  }

  String _encryptChapter(String markup) {
    final iv = Uint8List.fromList(List<int>.generate(16, (i) => 0xa0 + i));
    final plain = Aes.pkcs7Pad(gzip.encode(utf8.encode(markup)));
    return base64Encode([...iv, ...Aes.encryptCbcRaw(_contentKey, iv, plain)]);
  }

  _Result _readerFull(Uri uri) {
    final itemId = uri.queryParameters['item_id'] ?? '';
    final novel = <String, Object?>{
      'book_id': uri.queryParameters['book_id'],
      'item_id': itemId,
      'title': '第$itemId章',
      'pre_item_id': itemId == '101' ? '100' : '0',
      'next_item_id': itemId == '100' ? '101' : '0',
      'need_pay': 0,
    };
    if (!_keyRegistered) {
      return _ok({
        'data': {'title': '占位', 'content': 'Invalid', 'crypt_status': 2, 'novel_data': novel},
      }, uri);
    }
    return _ok({
      'data': {
        'title': '章节$itemId',
        'content': _encryptChapter('<p>第一段：他醒来了。</p><p>第二段：窗外在下雨。</p>'),
        'crypt_status': 0,
        'compress_status': 1,
        'novel_data': novel,
      },
    }, uri);
  }

  _Result _directory(Uri uri) {
    return _ok({
      'data': {
        'item_data_list': [
          {'item_id': '100', 'title': '第一章', 'volume_name': '正文', 'chapter_word_number': 2000},
          {'item_id': '101', 'title': '第二章', 'volume_name': '正文', 'chapter_word_number': 2100},
        ],
        'book_info': {
          'book_id': uri.queryParameters['book_id'],
          'book_name': '测试之书',
          'author': '匿名作者',
          'book_abstract_v2': '完整简介内容',
          'category_v2': '[{"Name":"都市脑洞"}]',
          'update_status': '连载中',
          'word_number': 123456,
          'serial_count': 2,
          'score': '9.4',
          'tags': '都市,脑洞',
        },
      },
    }, uri);
  }
}

void main() {
  late LiveStore store;
  setUp(() async => store = await LiveStore.memory(cipher: FakeCipher()));
  tearDown(() => store.close());

  Widget app(Widget home, _FakeFanqieServer server) => ProviderScope(
    overrides: [
      storeProvider.overrideWithValue(store),
      fanqieClientProvider.overrideWithValue(FanqieClient(transport: server.call)),
    ],
    child: MaterialApp(home: home),
  );

  testWidgets('bookstore recommend, ranking and category tabs render books', (tester) async {
    final server = _FakeFanqieServer();
    await tester.pumpWidget(app(const FanqiePage(), server));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('测试之书'), findsOneWidget);

    await tester.tap(find.text('fanqie_tab_ranking'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('排行之书'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('fanqie_tab_categories'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('fanqie_gender_male'), findsOneWidget);
    expect(find.text('fanqie_gender_female'), findsOneWidget);
    expect(find.text('东方仙侠'), findsOneWidget);
    expect(find.text('分类之书'), findsOneWidget);
  });

  testWidgets('detail shows intro and directory, shelves, reader renders and saves progress', (tester) async {
    final server = _FakeFanqieServer();
    await tester.pumpWidget(app(const FanqieDetailPage(bookId: '999'), server));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('测试之书'), findsWidgets);
    expect(find.text('完整简介内容'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('第二章'), findsOneWidget);

    await tester.tap(find.text('fanqie_add_shelf'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('fanqie_on_shelf'), findsOneWidget);
    var rows = await store.database.rows('SELECT on_shelf FROM fanqie_shelf WHERE book_id = ?', ['999']);
    expect(rows.single.read<int>('on_shelf'), 1);

    await tester.tap(find.text('fanqie_start_reading'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('第一段：他醒来了。'), findsOneWidget);
    expect(find.text('章节100'), findsOneWidget);
    rows = await store.database.rows('SELECT chapter_id, chapter_index FROM fanqie_shelf WHERE book_id = ?', ['999']);
    expect(rows.single.read<String>('chapter_id'), '100');
    expect(rows.single.read<int>('chapter_index'), 0);

    // Tap to reveal the chrome, then next chapter from the bottom bar.
    await tester.tap(find.textContaining('第一段：他醒来了。'));
    await tester.pump();
    expect(find.text('fanqie_next_chapter'), findsWidgets);
    await tester.tap(find.text('fanqie_next_chapter').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('章节101'), findsOneWidget);
    rows = await store.database.rows('SELECT chapter_id, chapter_index FROM fanqie_shelf WHERE book_id = ?', ['999']);
    expect(rows.single.read<String>('chapter_id'), '101');
    expect(rows.single.read<int>('chapter_index'), 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('reader settings sheet changes and persists typography', (tester) async {
    final server = _FakeFanqieServer();
    await tester.pumpWidget(app(const FanqieDetailPage(bookId: '999'), server));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('fanqie_start_reading'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.textContaining('第一段：他醒来了。'));
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.textSize));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('18'), findsOneWidget);
    await tester.tap(find.byIcon(AppIcons.increase));
    await tester.pump();
    expect(find.text('19'), findsOneWidget);
    await tester.tap(find.text('fanqie_paper_night'));
    await tester.pump();
    final saved = store.settings.get(fanqieReaderSetting);
    expect(saved['fontSize'], 19);
    expect(saved['paper'], 'night');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test('reader settings clamp and round-trip', () {
    final settings = FanqieReaderSettings(fontSize: 99, lineHeight: 0.5, paper: FanqiePaper.eyeCare, indent: false);
    expect(settings.fontSize, FanqieReaderSettings.maxFontSize);
    expect(settings.lineHeight, FanqieReaderSettings.minLineHeight);
    final restored = FanqieReaderSettings.fromJson(settings.toJson());
    expect(restored.paper, FanqiePaper.eyeCare);
    expect(restored.indent, isFalse);
    expect(FanqieReaderSettings.fromJson(const {}).fontSize, 18);
  });

  test('home actions hide fanqie off Android', () {
    expect(homeActions(multiView: false, android: true), contains(HomeAction.fanqie));
    expect(homeActions(multiView: true, android: false), isNot(contains(HomeAction.fanqie)));
  });
}
