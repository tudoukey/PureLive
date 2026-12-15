import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/tiktok.dart';
import 'package:meta/meta.dart';

/// One TikTok video (feed, search, author posts).
@immutable
final class TtVideo {
  /// Creates a video.
  const new({
    required this.id,
    required this.username,
    required this.title,
    this.author = '',
    this.authorId = '',
    this.avatar = '',
    this.cover = '',
    this.playUrl = '',
    this.duration = Duration.zero,
    this.likes = 0,
    this.comments = 0,
    this.shares = 0,
    this.plays = 0,
    this.publishedAt,
  });

  /// Restores a marks payload.
  factory fromJson(Map<String, Object?> json) => TtVideo(
    id: json['id']?.toString() ?? '',
    username: json['username']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    author: json['author']?.toString() ?? '',
    authorId: json['authorId']?.toString() ?? '',
    avatar: json['avatar']?.toString() ?? '',
    cover: json['cover']?.toString() ?? '',
    duration: Duration(milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0),
    likes: (json['likes'] as num?)?.toInt() ?? 0,
    comments: (json['comments'] as num?)?.toInt() ?? 0,
    shares: (json['shares'] as num?)?.toInt() ?? 0,
    plays: (json['plays'] as num?)?.toInt() ?? 0,
  );

  /// Video id (exact string, never a rounded number).
  final String id;

  /// Author `@username` without the `@`.
  final String username;

  /// Caption/description.
  final String title;

  /// Author display name.
  final String author;

  /// Author numeric id as a string.
  final String authorId;

  /// Author avatar URL.
  final String avatar;

  /// Cover image URL.
  final String cover;

  /// Direct MP4 from the official feed response, empty when the response
  /// carried none (resolve on play via [TikTokVodClient.playParts]).
  /// In-memory only, never persisted.
  final String playUrl;

  /// Duration.
  final Duration duration;

  /// Like count.
  final int likes;

  /// Comment count.
  final int comments;

  /// Share count.
  final int shares;

  /// Play count.
  final int plays;

  /// Publish time when supplied.
  final DateTime? publishedAt;

  /// The identity the shared player resolver takes.
  PublicWebVideo get publicVideo => PublicWebVideo(
    site: SiteIds.tiktok,
    id: id,
    title: title,
    cover: cover,
    authorId: authorId,
    author: author,
    duration: duration,
    publishedAt: publishedAt,
    pageSource: username,
  );

  /// JSON for the on-device marks payload (no media URL).
  Map<String, Object?> toJson() => {
    'id': id,
    'username': username,
    'title': title,
    'author': author,
    'authorId': authorId,
    'avatar': avatar,
    'cover': cover,
    'durationMs': duration.inMilliseconds,
    'likes': likes,
    'comments': comments,
    'shares': shares,
    'plays': plays,
  };
}

/// A TikTok author profile.
@immutable
final class TtAuthor {
  /// Creates an author.
  const new({
    required this.username,
    required this.name,
    this.id = '',
    this.avatar = '',
    this.signature = '',
    this.followers = 0,
    this.following = 0,
    this.likes = 0,
    this.videoCount = 0,
    this.verified = false,
  });

  /// `@username` without the `@`.
  final String username;

  /// Display name.
  final String name;

  /// Numeric id as a string.
  final String id;

  /// Avatar URL.
  final String avatar;

  /// Bio.
  final String signature;

  /// Follower count.
  final int followers;

  /// Following count.
  final int following;

  /// Total likes received.
  final int likes;

  /// Published video count.
  final int videoCount;

  /// Verified badge.
  final bool verified;
}

/// One TikTok comment.
@immutable
final class TtComment {
  /// Creates a comment.
  const new({
    required this.id,
    required this.author,
    required this.username,
    required this.text,
    this.avatar = '',
    this.likes = 0,
    this.replies = 0,
    this.publishedAt,
  });

  /// Comment id.
  final String id;

  /// Author display name.
  final String author;

  /// Author `@username` without the `@`.
  final String username;

  /// Comment text.
  final String text;

  /// Author avatar URL.
  final String avatar;

  /// Like count.
  final int likes;

  /// Reply count.
  final int replies;

  /// Publish time when supplied.
  final DateTime? publishedAt;
}

/// A page of TikTok results; [nextOffset] continues by scrolling further
/// in a fresh official-page visit (the guest profile is not retained).
@immutable
final class TtPage<T> {
  /// Creates a page.
  const new(this.items, {this.nextOffset});

  /// Items in platform order.
  final List<T> items;

  /// Offset for the next page, null at the end.
  final int? nextOffset;
}

/// Anonymous TikTok on-demand client. Signing stays in the official
/// website SDK inside the isolated guest WebView (the same operation the
/// Explore catalog uses); no account state is read or stored, so the feed
/// is the visitor recommendation and there is no account login to offer.
/// The guest browser and the HTTP transport both follow the app's
/// per-site proxy route for `tiktok`.
final class TikTokVodClient {
  /// Creates a client; [guest] is the app-owned official-page operation.
  new({required this.http, required this.guest});

  /// Anonymous transport for selected-video resolution.
  final LiveHttp http;

  /// Application-owned isolated official-page operation.
  final PublicGuestOperation guest;
  late final TikTokVideoCatalog _catalog = TikTokVideoCatalog(http: http, guest: guest);

  static final _id = RegExp(r'^[1-9][0-9]{14,23}$');
  static final _slug = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.]{0,23}$');

  /// Visitor recommendation feed (For You), paged by offset. When the
  /// official For You page refuses visitors, falls back to the Explore
  /// catalog snapshot the app already ships.
  Future<TtPage<TtVideo>> feed({int offset = 0, CancelToken? cancel}) async {
    try {
      return await _visitVideos(Uri.https('www.tiktok.com', '/foryou'), 'recommend', offset: offset, cancel: cancel);
    } on Object catch (error) {
      if (cancel?.isCancelled ?? false) rethrow;
      try {
        return await _exploreFeed(offset: offset, cancel: cancel);
      } on Object {
        // The For You refusal is the honest error; Explore was a fallback.
        Error.throwWithStackTrace(error, StackTrace.current);
      }
    }
  }

  Future<TtPage<TtVideo>> _exploreFeed({required int offset, CancelToken? cancel}) async {
    final categories = await _catalog.categories(cancel: cancel);
    if (categories.isEmpty) throw const ApiChanged('tiktok', 'Official Explore categories missing');
    final page = await _catalog.page(categories.first, cancel: cancel);
    final all = [
      for (final item in page.items)
        if (item.video case final PublicWebVideo video)
          TtVideo(
            id: item.id,
            username: video.pageSource,
            title: item.title,
            author: item.author,
            authorId: video.authorId,
            cover: item.cover,
            duration: item.duration,
            publishedAt: item.publishedAt,
          ),
    ];
    final slice = offset >= all.length ? const <TtVideo>[] : all.sublist(offset);
    return TtPage(List.unmodifiable(slice), nextOffset: page.hasMore ? offset + slice.length : null);
  }

  /// Keyword search (videos), paged by offset.
  Future<TtPage<TtVideo>> search(String query, {int offset = 0, CancelToken? cancel}) {
    final q = query.trim();
    if (q.isEmpty || q.runes.length > 128) throw const FormatException('Invalid TikTok search');
    return _visitVideos(Uri.https('www.tiktok.com', '/search', {'q': q}), 'search', offset: offset, cancel: cancel);
  }

  /// An author's profile and posts, paged by offset.
  Future<({TtAuthor author, TtPage<TtVideo> page})> author(
    String username, {
    int offset = 0,
    CancelToken? cancel,
  }) async {
    if (!_slug.hasMatch(username)) throw const FormatException('Invalid TikTok author');
    final value = await _visit(Uri.https('www.tiktok.com', '/@$username'), {
      'mode': 'author',
      'offset': offset,
    }, cancel: cancel);
    final author = parseAuthor(value, username);
    return (author: author, page: _videoPage(value, offset));
  }

  /// Comments of one video, paged by offset.
  Future<TtPage<TtComment>> comments(TtVideo video, {int offset = 0, CancelToken? cancel}) async {
    if (!_id.hasMatch(video.id) || !_slug.hasMatch(video.username)) {
      throw const FormatException('Invalid TikTok video');
    }
    final value = await _visit(Uri.https('www.tiktok.com', '/@${video.username}/video/${video.id}'), {
      'mode': 'comments',
      'offset': offset,
      'videoId': video.id,
    }, cancel: cancel);
    return parseComments(value, offset);
  }

  /// Playable renditions: the feed's own MP4 when present and allowed,
  /// otherwise the selected-video resolver of the Explore catalog.
  Future<List<PublicVideoPart>> playParts(TtVideo video, {CancelToken? cancel}) async {
    final uri = Uri.tryParse(video.playUrl);
    if (uri != null && TikTokVideoCatalog.mediaAllowed(uri)) {
      return [
        PublicVideoPart(
          id: '${video.id}:1',
          title: video.title,
          duration: video.duration,
          qualities: [
            PublicVideoQuality(
              id: 'official',
              label: 'MP4',
              url: uri.toString(),
              headers: {
                'user-agent': TikTokApi.userAgent,
                'referer': 'https://www.tiktok.com/@${video.username}/video/${video.id}',
              },
            ),
          ],
        ),
      ];
    }
    return await _catalog.detail(video.publicVideo, cancel: cancel);
  }

  Future<TtPage<TtVideo>> _visitVideos(Uri page, String mode, {required int offset, CancelToken? cancel}) async {
    final value = await _visit(page, {'mode': mode, 'offset': offset}, cancel: cancel);
    return _videoPage(value, offset);
  }

  Future<Map<String, dynamic>> _visit(Uri page, Map<String, Object?> options, {CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) throw const TransportFailure('tiktok', TransportReason.cancelled);
    final raw = await guest(
      site: SiteIds.tiktok,
      page: page,
      capture: _capture,
      script: _operation.replaceFirst('__SWIPEWORLD_OPTIONS__', jsonEncode(options)),
      cancel: cancel,
    );
    if (cancel?.isCancelled ?? false) throw const TransportFailure('tiktok', TransportReason.cancelled);
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      throw const ApiChanged('tiktok', 'Official TikTok payload unavailable');
    }
    final value = Map<String, dynamic>.from(raw);
    switch (value['kind']) {
      case 'ok':
        return value;
      case 'login':
        throw const NeedsLogin('tiktok', 'Official TikTok page requires login');
      case 'refused':
        throw const RiskControl('tiktok', detail: 'Official TikTok visitor request refused');
      default:
        throw const ApiChanged('tiktok', 'Official TikTok page did not initialize');
    }
  }

  TtPage<TtVideo> _videoPage(Map<String, dynamic> value, int offset) {
    final all = parseVideos(value);
    if (all.isEmpty && offset == 0) {
      throw const ApiChanged('tiktok', 'No verified videos in the official response');
    }
    final slice = offset >= all.length ? const <TtVideo>[] : all.sublist(offset);
    final hasMore = value['hasMore'] == true && slice.isNotEmpty;
    return TtPage(List.unmodifiable(slice), nextOffset: hasMore ? offset + slice.length : null);
  }

  /// Parses projected feed/search/author items from the guest operation.
  static List<TtVideo> parseVideos(Map<String, dynamic> value) {
    final rows = value['items'];
    if (rows is! List || rows.length > 200) throw const ApiChanged('tiktok', 'Official TikTok video rows missing');
    final result = <TtVideo>[];
    final seen = <String>{};
    for (final raw in rows) {
      if (raw is! Map) continue;
      final id = raw['id'];
      final username = raw['username'];
      if (id is! String || !_id.hasMatch(id) || username is! String || !_slug.hasMatch(username) || !seen.add(id)) {
        continue;
      }
      final title = jsonString(raw['title'])?.trim() ?? '';
      if (title.isEmpty || title.runes.length > 2048) continue;
      final play = jsonString(raw['playUrl']) ?? '';
      final playUri = Uri.tryParse(play);
      final seconds = jsonInt(raw['duration']);
      final timestamp = jsonInt(raw['createTime']);
      result.add(
        TtVideo(
          id: id,
          username: username,
          title: title,
          author: jsonString(raw['author']) ?? '',
          authorId: raw['authorId'] is String ? raw['authorId'] as String : '',
          avatar: jsonUrl(raw['avatar'])?.toString() ?? '',
          cover: jsonUrl(raw['cover'])?.toString() ?? '',
          playUrl: playUri != null && TikTokVideoCatalog.mediaAllowed(playUri) ? play : '',
          duration: seconds != null && seconds > 0 && seconds < 86400 ? Duration(seconds: seconds) : Duration.zero,
          likes: _count(raw['likes']),
          comments: _count(raw['comments']),
          shares: _count(raw['shares']),
          plays: _count(raw['plays']),
          publishedAt: timestamp != null && timestamp > 0 && timestamp < 100000000000
              ? DateTime.fromMillisecondsSinceEpoch(timestamp * 1000)
              : null,
        ),
      );
    }
    if (rows.isNotEmpty && result.isEmpty) {
      throw const ApiChanged('tiktok', 'No verified video identity in the official feed');
    }
    return List.unmodifiable(result);
  }

  /// Parses the projected author profile.
  static TtAuthor parseAuthor(Map<String, dynamic> value, String username) {
    final raw = value['user'];
    if (raw is! Map) return TtAuthor(username: username, name: username);
    final slug = jsonString(raw['username']) ?? username;
    if (slug.toLowerCase() != username.toLowerCase()) {
      throw const ApiChanged('tiktok', 'Official TikTok author identity changed');
    }
    return TtAuthor(
      username: slug,
      name: jsonString(raw['name'])?.trim().ifEmpty(slug) ?? slug,
      id: raw['id'] is String ? raw['id'] as String : '',
      avatar: jsonUrl(raw['avatar'])?.toString() ?? '',
      signature: jsonString(raw['signature']) ?? '',
      followers: _count(raw['followers']),
      following: _count(raw['following']),
      likes: _count(raw['likes']),
      videoCount: _count(raw['videoCount']),
      verified: raw['verified'] == true,
    );
  }

  /// Parses projected comments.
  static TtPage<TtComment> parseComments(Map<String, dynamic> value, int offset) {
    final rows = value['comments'];
    if (rows is! List || rows.length > 200) throw const ApiChanged('tiktok', 'Official TikTok comments missing');
    final all = <TtComment>[];
    final seen = <String>{};
    for (final raw in rows) {
      if (raw is! Map) continue;
      final id = raw['id'];
      final text = jsonString(raw['text'])?.trim() ?? '';
      if (id is! String || id.isEmpty || id.length > 64 || text.isEmpty || !seen.add(id)) continue;
      final timestamp = jsonInt(raw['createTime']);
      all.add(
        TtComment(
          id: id,
          author: jsonString(raw['author']) ?? '',
          username: jsonString(raw['username']) ?? '',
          text: text,
          avatar: jsonUrl(raw['avatar'])?.toString() ?? '',
          likes: _count(raw['likes']),
          replies: _count(raw['replies']),
          publishedAt: timestamp != null && timestamp > 0 && timestamp < 100000000000
              ? DateTime.fromMillisecondsSinceEpoch(timestamp * 1000)
              : null,
        ),
      );
    }
    final slice = offset >= all.length ? const <TtComment>[] : all.sublist(offset);
    final hasMore = value['hasMore'] == true && slice.isNotEmpty;
    return TtPage(List.unmodifiable(slice), nextOffset: hasMore ? offset + slice.length : null);
  }

  static int _count(Object? value) {
    final count = jsonInt(value) ?? 0;
    return count < 0 ? 0 : count;
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

// Capture: observe only the official page's own signed requests for the
// feed/search/author/comments endpoints and project the JSON in-page, so
// no signed request context ever leaves the guest browser.
const _capture = r'''
(()=>{
if(window.__swipeWorldTtVod)return;
const s=window.__swipeWorldTtVod={feeds:new Map(),blocked:null};
const paths={'/api/recommend/item_list/':'recommend','/api/explore/item_list/':'recommend',
 '/api/search/general/full/':'search','/api/search/item/full/':'search','/api/search/video/full/':'search',
 '/api/post/item_list/':'author','/api/comment/list/':'comments'};
function mode(raw){try{const u=new URL(raw,location.href);
 if(u.protocol!=='https:'||u.hostname!=='www.tiktok.com')return null;return paths[u.pathname]||null;}catch(_){return null;}}
function str(v,n){return typeof v==='string'?Array.from(v).slice(0,n).join(''):'';}
function num(v){return Number.isSafeInteger(v)&&v>=0?v:0;}
function project(item){
 if(!item||typeof item!=='object')return null;
 const id=item.id,user=item.author,video=item.video,stats=item.stats||item.statsV2||{};
 if(typeof id!=='string'||!/^[1-9][0-9]{14,23}$/.test(id))return null;
 if(!user||typeof user.uniqueId!=='string'||!/^[A-Za-z0-9_][A-Za-z0-9_.]{0,23}$/.test(user.uniqueId))return null;
 if(item.isAd===true||item.adInfo)return null;
 const title=str(item.desc,2048).trim()||str(user.nickname,120).trim();if(!title)return null;
 let play='';if(video&&typeof video.playAddr==='string')play=video.playAddr;
 if(!play&&video&&Array.isArray(video.bitrateInfo)){for(const row of video.bitrateInfo){
  const urls=row?.PlayAddr?.UrlList||row?.playAddr?.urlList;if(Array.isArray(urls)&&typeof urls[0]==='string'){play=urls[0];break;}}}
 return {id,username:user.uniqueId,title,author:str(user.nickname,120),
  authorId:typeof user.id==='string'?user.id:'',avatar:str(user.avatarThumb||user.avatarMedium,2048),
  cover:str(video?.cover||video?.originCover||video?.dynamicCover,2048),playUrl:str(play,4096),
  duration:num(video?.duration),createTime:num(item.createTime),
  likes:num(stats.diggCount),comments:num(stats.commentCount),shares:num(stats.shareCount),plays:num(stats.playCount)};
}
function projectComment(c){
 if(!c||typeof c!=='object')return null;
 const id=c.cid,user=c.user||{};
 if(typeof id!=='string'||!id||id.length>64)return null;
 const text=str(c.text,2048).trim();if(!text)return null;
 const avatar=Array.isArray(user.avatar_thumb?.url_list)?user.avatar_thumb.url_list[0]:'';
 return {id,text,author:str(user.nickname,120),username:str(user.unique_id,24),avatar:str(avatar,2048),
  likes:num(c.digg_count),replies:num(c.reply_comment_total),createTime:num(c.create_time)};
}
function received(kind,status,text){
 if(!kind)return;
 if(status===401){s.blocked='login';return;}
 if([403,412,429].includes(status)){s.blocked='refused';return;}
 if(status!==200||typeof text!=='string'||!text.length||text.length>8388608)return;
 let root;try{root=JSON.parse(text);}catch(_){return;}
 if(root.statusCode!==0&&root.status_code!==0){if(root.statusCode===-1)s.blocked='refused';return;}
 let record=s.feeds.get(kind);
 if(!record){record={items:[],ids:new Set(),comments:[],cids:new Set(),hasMore:false};s.feeds.set(kind,record);}
 if(kind==='comments'){
  const rows=Array.isArray(root.comments)?root.comments:[];
  for(const row of rows){const c=projectComment(row);if(c&&!record.cids.has(c.id)){record.cids.add(c.id);record.comments.push(c);}}
  record.hasMore=root.has_more===1||root.has_more===true||root.hasMore===true;
 }else{
  let rows=[];
  if(Array.isArray(root.itemList))rows=root.itemList;
  else if(Array.isArray(root.data))rows=root.data.map(row=>row?.item||row?.aweme_info||row).filter(Boolean);
  for(const row of rows){const item=project(row);if(item&&!record.ids.has(item.id)){record.ids.add(item.id);record.items.push(item);}}
  record.hasMore=root.hasMore===true||root.has_more===1||root.has_more===true;
 }
}
const original=window.fetch;
if(typeof original==='function')window.fetch=function(input,init){
 const kind=mode(typeof input==='string'||input instanceof URL?String(input):input?.url);
 return original.call(this,input,init).then(response=>{
  if(kind)response.clone().text().then(text=>received(kind,response.status,text)).catch(()=>{});
  return response;});};
const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send;
XMLHttpRequest.prototype.open=function(method,url,...rest){this.__swipeWorldTtKind=mode(String(url));return open.call(this,method,url,...rest);};
XMLHttpRequest.prototype.send=function(...args){const kind=this.__swipeWorldTtKind;
 if(kind)this.addEventListener('load',()=>{try{received(kind,this.status,this.responseType==='json'?JSON.stringify(this.response):this.responseText);}catch(_){}},{once:true});
 return send.apply(this,args);};
})();
''';

const _operation = r'''
const options=__SWIPEWORLD_OPTIONS__,state=()=>window.__swipeWorldTtVod,deadline=Date.now()+40000;
const pause=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function guest(){return !document.cookie.split(';').some(pair=>/^(sessionid(?:_ss)?|sid_tt|sid_guard|uid_tt(?:_ss)?)\s*=/i.test(pair.trim()));}
if(!guest())return {kind:'refused'};
const want=(options.offset||0)+20;
function record(){return state()?.feeds.get(options.mode);}
function count(){const r=record();return r?(options.mode==='comments'?r.comments.length:r.items.length):0;}
let lastScroll=0;
while(Date.now()<deadline){
 if(location.pathname.startsWith('/login'))return {kind:'login'};
 if(state()?.blocked)return {kind:state().blocked};
 if(count()>=want)break;
 if(count()>0&&record()&&!record().hasMore)break;
 if(Date.now()-lastScroll>1200){lastScroll=Date.now();window.scrollTo(0,document.documentElement.scrollHeight);}
 await pause(150);
}
if(!guest())return {kind:'refused'};
if(state()?.blocked)return {kind:state().blocked};
const r=record();
function user(){
 try{const node=document.querySelector('script#__UNIVERSAL_DATA_FOR_REHYDRATION__');
  if(!node||node.textContent.length>8388608)return null;
  const scope=JSON.parse(node.textContent).__DEFAULT_SCOPE__;
  const detail=scope?.['webapp.user-detail'];if(!detail||detail.statusCode!==0)return null;
  const info=detail.userInfo||{},u=info.user||{},stats=info.stats||{};
  const str=(v,n)=>typeof v==='string'?Array.from(v).slice(0,n).join(''):'';
  const num=v=>Number.isSafeInteger(v)&&v>=0?v:0;
  return {username:str(u.uniqueId,24),name:str(u.nickname,120),id:typeof u.id==='string'?u.id:'',
   avatar:str(u.avatarMedium||u.avatarThumb,2048),signature:str(u.signature,512),
   followers:num(stats.followerCount),following:num(stats.followingCount),likes:num(stats.heartCount),
   videoCount:num(stats.videoCount),verified:u.verified===true};
 }catch(_){return null;}
}
if(options.mode==='comments'){
 if(!r){
  // A video with comments disabled/zero never fires the endpoint; the SSR
  // stats decide between a real empty list and a failed initialization.
  try{const node=document.querySelector('script#__UNIVERSAL_DATA_FOR_REHYDRATION__');
   const scope=JSON.parse(node.textContent).__DEFAULT_SCOPE__;
   const item=scope?.['webapp.video-detail']?.itemInfo?.itemStruct;
   if(item&&item.id===options.videoId&&(item.stats?.commentCount===0||item.commentPermission===0))
    return {kind:'ok',comments:[],hasMore:false};
  }catch(_){}
  return {kind:'uninitialized'};
 }
 return {kind:'ok',comments:r.comments.slice(0,200),hasMore:r.hasMore};
}
if(options.mode==='author'){
 const profile=user();
 if(!r&&!profile)return {kind:'uninitialized'};
 return {kind:'ok',user:profile,items:(r?r.items:[]).slice(0,200),hasMore:r?r.hasMore:false};
}
if(!r||!r.items.length)return {kind:'uninitialized'};
return {kind:'ok',items:r.items.slice(0,200),hasMore:r.hasMore};
''';
