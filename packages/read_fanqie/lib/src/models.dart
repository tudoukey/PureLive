import 'package:meta/meta.dart';
import 'package:read_fanqie/src/flex.dart';

/// One Fanqie book (list card or full detail; detail fills more fields).
@immutable
final class FanqieBook {
  /// Creates a book.
  const new({
    this.id = '',
    this.title = '',
    this.author = '',
    this.coverUrl = '',
    this.intro = '',
    this.category = '',
    this.status = '',
    this.wordCount = 0,
    this.chapterCount = 0,
    this.score = 0,
    this.updatedAt = '',
    this.tags = const [],
  });

  /// Parses one wire book object. Accepts both the app-API shape
  /// (`book_id`/`book_name`/`thumb_url`/`book_abstract_v2`) and the web
  /// rank-list shape (`bookId`/`bookName`/`thumbUri`).
  factory fromJson(Map<String, Object?> json) {
    final categoryV2 = _categoryV2Names(json['category_v2'] ?? json['categoryV2']);
    var category = stripHtml(firstNonEmpty([flexStr(json['category']), flexStr(json['book_type'])]));
    if (category.isEmpty && categoryV2.isNotEmpty) category = categoryV2.first;
    final tags = <String>{
      ..._splitTags(flexStr(json['tags'])),
      ..._splitTags(flexStr(json['pure_category_tags'])),
      ...categoryV2,
    }.toList();
    if (category.isEmpty && tags.isNotEmpty) category = tags.first;
    var chapterCount = flexInt(json['serial_count']);
    if (chapterCount == 0) chapterCount = flexInt(json['content_chapter_number']);
    if (chapterCount == 0) chapterCount = flexInt(json['chapter_count'] ?? json['chapterCount']);
    var wordCount = flexInt(json['word_number']);
    if (wordCount == 0) wordCount = flexInt(json['wordNumber'] ?? json['word_count']);
    return FanqieBook(
      id: firstNonEmpty([flexStr(json['book_id']), flexStr(json['bookId']), flexStr(json['id'])]),
      title: stripHtml(firstNonEmpty([flexStr(json['book_name']), flexStr(json['bookName']), flexStr(json['title'])])),
      author: stripHtml(flexStr(json['author'])),
      coverUrl: firstNonEmpty([
        flexStr(json['thumb_url']),
        flexStr(json['expand_thumb_url']),
        flexStr(json['thumbUri']),
        flexStr(json['cover_url']),
        flexStr(json['coverUrl']),
      ]),
      intro: stripHtml(
        firstNonEmpty([
          flexStr(json['book_abstract_v2']),
          flexStr(json['abstract']),
          flexStr(json['desc']),
          flexStr(json['intro']),
        ]),
      ),
      category: category,
      status: _statusText(json),
      wordCount: wordCount,
      chapterCount: chapterCount,
      score: normalizeFanqieScore(flexStr(json['score']).isNotEmpty ? json['score'] : json['rank_score']),
      updatedAt: _updatedAtText(json),
      tags: tags,
    );
  }

  /// Book id (numeric string); detail/directory/reading are keyed by it.
  final String id;

  /// Book title.
  final String title;

  /// Author name.
  final String author;

  /// Cover image URL.
  final String coverUrl;

  /// Introduction / abstract.
  final String intro;

  /// Primary category name.
  final String category;

  /// Serialisation status text （连载中 / 已完结 when known).
  final String status;

  /// Total word count, 0 when unknown.
  final int wordCount;

  /// Chapter count, 0 when unknown.
  final int chapterCount;

  /// Rating in (0, 10], 0 when unknown or not a genuine rating.
  final double score;

  /// Last update time: ISO-8601 when the wire value was an epoch,
  /// otherwise the server's own text; empty when unknown.
  final String updatedAt;

  /// Category/tag names.
  final List<String> tags;

  /// Copies with the given fields replaced.
  FanqieBook copyWith({
    String? id,
    String? title,
    String? author,
    String? coverUrl,
    String? intro,
    String? category,
    String? status,
    int? wordCount,
    int? chapterCount,
    double? score,
    String? updatedAt,
    List<String>? tags,
  }) => FanqieBook(
    id: id ?? this.id,
    title: title ?? this.title,
    author: author ?? this.author,
    coverUrl: coverUrl ?? this.coverUrl,
    intro: intro ?? this.intro,
    category: category ?? this.category,
    status: status ?? this.status,
    wordCount: wordCount ?? this.wordCount,
    chapterCount: chapterCount ?? this.chapterCount,
    score: score ?? this.score,
    updatedAt: updatedAt ?? this.updatedAt,
    tags: tags ?? this.tags,
  );

  @override
  String toString() => 'FanqieBook($id, $title)';
}

/// One top-level novel category.
@immutable
final class FanqieCategory {
  /// Creates a category.
  const new({this.id = '', this.name = '', this.gender = ''});

  /// Category id, as passed to `categoryBooks`.
  final String id;

  /// Category name.
  final String name;

  /// Gender channel the category was listed under: '1' male, '0'
  /// female, '' when listed without a gender filter.
  final String gender;

  @override
  String toString() => 'FanqieCategory($id, $name, $gender)';
}

/// One chapter entry in a book directory.
@immutable
final class FanqieChapter {
  /// Creates a chapter entry.
  const new({
    this.id = '',
    this.bookId = '',
    this.title = '',
    this.index = 0,
    this.wordCount = 0,
    this.isVip = false,
    this.volumeTitle = '',
  });

  /// Chapter item id; chapter content is keyed by it.
  final String id;

  /// Owning book id.
  final String bookId;

  /// Chapter title.
  final String title;

  /// 1-based position in the directory.
  final int index;

  /// Chapter word count, 0 when unknown.
  final int wordCount;

  /// Whether the chapter belongs to a paid book / needs payment.
  /// Free chapters of free books are false.
  final bool isVip;

  /// Volume the chapter belongs to, empty when the book has none.
  final String volumeTitle;

  @override
  String toString() => 'FanqieChapter($index, $id, $title)';
}

/// Decrypted chapter text, split into paragraphs.
@immutable
final class FanqieChapterContent {
  /// Creates chapter content.
  const new({
    this.bookId = '',
    this.chapterId = '',
    this.title = '',
    this.paragraphs = const [],
    this.previousChapterId = '',
    this.nextChapterId = '',
  });

  /// Owning book id.
  final String bookId;

  /// Chapter item id.
  final String chapterId;

  /// Chapter title.
  final String title;

  /// Body paragraphs in reading order.
  final List<String> paragraphs;

  /// Previous chapter item id, empty at the start.
  final String previousChapterId;

  /// Next chapter item id, empty at the end.
  final String nextChapterId;

  @override
  String toString() => 'FanqieChapterContent($chapterId, $title, ${paragraphs.length} paragraphs)';
}

/// The logged-in web user (from an imported cookie).
@immutable
final class FanqieUser {
  /// Creates a user.
  const new({this.id = '', this.nickname = '', this.avatarUrl = ''});

  /// User id.
  final String id;

  /// Nickname.
  final String nickname;

  /// Avatar image URL.
  final String avatarUrl;

  @override
  String toString() => 'FanqieUser($id, $nickname)';
}

/// Validates a raw Fanqie rating and returns it as a double in
/// (0, 10]; zero, negative and popularity strings ("2550万热度")
/// return 0.
double normalizeFanqieScore(Object? raw) {
  var s = flexStr(raw);
  if (s.isEmpty) return 0;
  if (s.startsWith('★')) s = s.substring(1);
  if (s.endsWith('分')) s = s.substring(0, s.length - 1);
  final value = double.tryParse(s.trim());
  if (value == null || value.isNaN || value.isInfinite || value <= 0 || value > 10) return 0;
  final rounded = (value * 10).round() / 10;
  return rounded <= 0 || rounded > 10 ? 0 : rounded;
}

List<String> _splitTags(String raw) {
  if (raw.trim().isEmpty) return const [];
  return [
    for (final part in raw.split(RegExp('[,，、/|]')))
      if (stripHtml(part).isNotEmpty) stripHtml(part),
  ];
}

/// Extracts category names from `category_v2`, which arrives as a JSON
/// string like `[{"Name":"都市脑洞"}]`, a decoded list/map, or plain text.
List<String> _categoryV2Names(Object? raw) {
  final names = <String>[];
  void addFromMap(Map<String, Object?> map) {
    final name = stripHtml(firstNonEmpty([flexStr(map['Name']), flexStr(map['category_name']), flexStr(map['name'])]));
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }

  if (raw is List) {
    for (final item in raw) {
      final map = flexMap(item);
      if (map != null) addFromMap(map);
    }
    return names;
  }
  final map = flexMap(raw);
  if (map != null) {
    addFromMap(map);
    return names;
  }
  final text = flexStr(raw);
  if (text.isEmpty) return names;
  for (final match in RegExp(r'"(?:Name|category_name|name)"\s*:\s*"([^"]+)"').allMatches(text)) {
    final name = stripHtml(match.group(1)!);
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }
  if (names.isEmpty && !text.startsWith('[') && !text.startsWith('{')) {
    final name = stripHtml(text);
    if (name.isNotEmpty) names.add(name);
  }
  return names;
}

String _statusText(Map<String, Object?> json) {
  for (final key in ['update_status', 'creation_status', 'creationStatus', 'status']) {
    final raw = flexStr(json[key]);
    if (raw.isEmpty) continue;
    return switch (raw) {
      '1' => '连载中',
      '0' => '已完结',
      _ => raw,
    };
  }
  return '';
}

String _updatedAtText(Map<String, Object?> json) {
  final raw = firstNonEmpty([
    flexStr(json['last_publish_time']),
    flexStr(json['lastPublishTime']),
    flexStr(json['updated_at']),
    flexStr(json['update_time']),
  ]);
  if (raw.isEmpty) return '';
  final epoch = int.tryParse(raw);
  if (epoch != null && epoch > 0) {
    // Wire epochs are seconds (10 digits) or milliseconds (13).
    final millis = epoch > 9999999999 ? epoch : epoch * 1000;
    return DateTime.fromMillisecondsSinceEpoch(millis).toIso8601String();
  }
  return raw;
}
