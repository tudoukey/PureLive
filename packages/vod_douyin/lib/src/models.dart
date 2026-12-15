import 'package:meta/meta.dart';

/// One Douyin video as the rust-core gateway returns it (`DyVideo`).
@immutable
final class DyVideo {
  /// Creates a video; gateway JSON goes through [DyVideo.fromJson].
  const new({
    required this.id,
    required this.desc,
    required this.author,
    required this.authorId,
    required this.playUrl,
    this.authorUid = '',
    this.cover = '',
    this.avatar = '',
    this.durationMs = 0,
    this.likes = 0,
    this.comments = 0,
    this.collects = 0,
    this.shares = 0,
    this.createdAtMs = 0,
    this.width = 0,
    this.height = 0,
    this.isAlbum = false,
    this.isLive = false,
    this.qualities = const [],
  });

  /// Parses one gateway item, tolerating missing optional fields.
  factory fromJson(Map<String, Object?> json) => DyVideo(
    id: _str(json['id']),
    desc: _str(json['desc']),
    author: _str(json['author']),
    authorId: _str(json['authorId']),
    authorUid: _str(json['authorUid']),
    playUrl: _str(json['playUrl']),
    cover: _str(json['cover']),
    avatar: _str(json['avatar']),
    durationMs: _int(json['durationMs']),
    likes: _int(json['likes']),
    comments: _int(json['comments']),
    collects: _int(json['collects']),
    shares: _int(json['shares']),
    createdAtMs: _int(json['createdAt']),
    width: _int(json['width']),
    height: _int(json['height']),
    isAlbum: json['isAlbum'] == true,
    isLive: json['isLive'] == true,
    qualities: [
      for (final q in _list(json['qualities']))
        if (q is Map<String, Object?>)
          DyQuality(name: _str(q['name']), playUrl: _str(q['playUrl']), size: _int(q['size'])),
    ],
  );

  /// Aweme id (10-20 digits).
  final String id;

  /// Caption text.
  final String desc;

  /// Author display name.
  final String author;

  /// Author sec_uid, the author-page key.
  final String authorId;

  /// Author numeric uid when supplied.
  final String authorUid;

  /// Direct CDN play URL; exchange it via the gateway play proxy to play.
  final String playUrl;

  /// Cover image URL.
  final String cover;

  /// Author avatar URL.
  final String avatar;

  /// Duration in milliseconds.
  final int durationMs;

  /// Like count.
  final int likes;

  /// Comment count.
  final int comments;

  /// Collect count.
  final int collects;

  /// Share count.
  final int shares;

  /// Publish time, epoch milliseconds.
  final int createdAtMs;

  /// Video width in pixels.
  final int width;

  /// Video height in pixels.
  final int height;

  /// Image-album post instead of a plain video.
  final bool isAlbum;

  /// Live-room card instead of a video.
  final bool isLive;

  /// Renditions when the gateway resolved them.
  final List<DyQuality> qualities;
}

/// One rendition of a [DyVideo].
@immutable
final class DyQuality {
  /// Creates a rendition.
  const new({required this.name, required this.playUrl, this.size = 0});

  /// Label such as `720P`.
  final String name;

  /// Direct CDN URL.
  final String playUrl;

  /// Byte size when known.
  final int size;
}

/// A Douyin author profile (`DyUser`).
@immutable
final class DyUser {
  /// Creates a profile.
  const new({
    required this.id,
    required this.name,
    this.uid = '',
    this.handle = '',
    this.signature = '',
    this.avatar = '',
    this.following = 0,
    this.followers = 0,
    this.liked = 0,
    this.works = 0,
  });

  /// Parses a gateway profile.
  factory fromJson(Map<String, Object?> json) => DyUser(
    id: _str(json['id']),
    uid: _str(json['uid']),
    handle: _str(json['handle']),
    name: _str(json['name']),
    signature: _str(json['signature']),
    avatar: _str(json['avatar']),
    following: _int(json['following']),
    followers: _int(json['followers']),
    liked: _int(json['liked']),
    works: _int(json['works']),
  );

  /// sec_uid.
  final String id;

  /// Numeric uid.
  final String uid;

  /// Douyin handle.
  final String handle;

  /// Display name.
  final String name;

  /// Bio line.
  final String signature;

  /// Avatar URL.
  final String avatar;

  /// Following count.
  final int following;

  /// Follower count.
  final int followers;

  /// Total likes received.
  final int liked;

  /// Published works count.
  final int works;
}

/// One comment (`DyComment`).
@immutable
final class DyComment {
  /// Creates a comment.
  const new({
    required this.id,
    required this.author,
    required this.authorId,
    required this.text,
    this.avatar = '',
    this.place = '',
    this.likes = 0,
    this.replies = 0,
    this.createdAtMs = 0,
  });

  /// Parses a gateway comment.
  factory fromJson(Map<String, Object?> json) => DyComment(
    id: _str(json['id']),
    author: _str(json['author']),
    authorId: _str(json['authorId']),
    avatar: _str(json['avatar']),
    text: _str(json['text']),
    place: _str(json['place']),
    likes: _int(json['likes']),
    replies: _int(json['replies']),
    createdAtMs: _int(json['createdAt']),
  );

  /// Comment id.
  final String id;

  /// Commenter display name.
  final String author;

  /// Commenter sec_uid.
  final String authorId;

  /// Commenter avatar URL.
  final String avatar;

  /// Comment text.
  final String text;

  /// IP location label when supplied.
  final String place;

  /// Like count.
  final int likes;

  /// Reply count.
  final int replies;

  /// Publish time, epoch milliseconds.
  final int createdAtMs;
}

/// One page of gateway items with its continuation cursor.
@immutable
final class DyPage<T> {
  /// Creates a page.
  const new(this.items, {this.cursor, this.hasMore = false, this.guestLimited = false});

  /// Items in gateway order.
  final List<T> items;

  /// Opaque continuation cursor for the next page.
  final String? cursor;

  /// Whether another page exists.
  final bool hasMore;

  /// The gateway returned nothing because no account is signed in.
  final bool guestLimited;
}

/// A picks (精选) category tab.
@immutable
final class DyTab {
  /// Creates a tab.
  const new({required this.id, required this.name});

  /// Parses a gateway tab.
  factory fromJson(Map<String, Object?> json) => DyTab(id: _int(json['id']), name: _str(json['name']));

  /// Category id (`0` is 全部).
  final int id;

  /// Display name.
  final String name;
}

String _str(Object? value) => value is String ? value : (value?.toString() ?? '');
int _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? 0,
  _ => 0,
};
List<Object?> _list(Object? value) => value is List<Object?> ? value : const [];
