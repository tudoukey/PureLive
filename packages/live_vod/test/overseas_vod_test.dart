import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

Map<String, Object?> _ytVideo(String id, {String title = 'Video'}) => {
  'videoRenderer': {
    'videoId': id,
    'title': {
      'runs': [
        {'text': title},
      ],
    },
    'ownerText': {
      'runs': [
        {
          'text': 'Channel',
          'navigationEndpoint': {
            'browseEndpoint': {'browseId': 'UC1234567890123456789012'},
          },
        },
      ],
    },
    'lengthText': {'simpleText': '3:25'},
    'viewCountText': {'simpleText': '1.2M views'},
    'publishedTimeText': {'simpleText': '2 days ago'},
    'thumbnail': {
      'thumbnails': [
        {'url': 'https://i.ytimg.com/vi/$id/hq.jpg', 'width': 480},
      ],
    },
  },
};

final class _YtHttp implements LiveHttp {
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest r) async {
    requests.add(r);
    final body = jsonDecode(utf8.decode(r.body!)) as Map<String, dynamic>;
    final Map<String, Object?> payload;
    if (r.url.path.endsWith('/search')) {
      payload = {
        'responseContext': {'visitorData': 'visitor-1'},
        'contents': [_ytVideo('abcdefghijk', title: 'Found')],
      };
    } else if (body['continuation'] == 'comments-token') {
      payload = {
        'onResponseReceivedEndpoints': [
          {
            'appendContinuationItemsAction': {
              'continuationItems': [
                {
                  'commentThreadRenderer': {
                    'comment': {
                      'commentRenderer': {
                        'commentId': 'c1',
                        'authorText': {'simpleText': '@fan'},
                        'contentText': {
                          'runs': [
                            {'text': 'Nice'},
                          ],
                        },
                        'voteCount': {'simpleText': '12'},
                        'publishedTimeText': {
                          'runs': [
                            {'text': '1 hour ago'},
                          ],
                        },
                        'replyCount': 3,
                      },
                    },
                  },
                },
                {
                  'continuationItemRenderer': {
                    'continuationEndpoint': {
                      'continuationCommand': {'token': 'comments-next'},
                    },
                  },
                },
              ],
            },
          },
        ],
      };
    } else if (r.url.path.endsWith('/next')) {
      payload = {
        'contents': {
          'twoColumnWatchNextResults': {
            'results': {
              'results': {
                'contents': [
                  {
                    'videoPrimaryInfoRenderer': {
                      'title': {
                        'runs': [
                          {'text': 'Main'},
                        ],
                      },
                      'dateText': {'simpleText': 'Jan 1, 2026'},
                    },
                  },
                  {
                    'itemSectionRenderer': {
                      'sectionIdentifier': 'comment-item-section',
                      'contents': [
                        {
                          'continuationItemRenderer': {
                            'continuationEndpoint': {
                              'continuationCommand': {'token': 'comments-token'},
                            },
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            },
            'secondaryResults': {
              'secondaryResults': {
                'results': [_ytVideo('lmnopqrstuv', title: 'Related')],
              },
            },
          },
        },
      };
    } else {
      payload = {
        'contents': [
          _ytVideo('abcdefghijk'),
          {
            'continuationItemRenderer': {
              'continuationEndpoint': {
                'continuationCommand': {'token': 'home-next'},
              },
            },
          },
        ],
      };
    }
    return LiveResponse(status: 200, url: r.url, bytes: utf8.encode(jsonEncode(payload)));
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest r) => throw UnimplementedError();
  @override
  void close() {}
}

Map<String, Object?> _ttRow(int i) => {
  'id': (BigInt.parse('1234567890123456789') + BigInt.from(i)).toString(),
  'username': 'author',
  'title': 'Clip $i',
  'author': 'Author',
  'authorId': '9000000000000000001',
  'avatar': 'https://p16.tiktokcdn.com/a.jpg',
  'cover': 'https://p16.tiktokcdn.com/c.jpg',
  'playUrl': 'https://v16-webapp-prime.us.tiktok.com/video/content?token=x',
  'duration': 30,
  'createTime': 1700000000,
  'likes': 10,
  'comments': 2,
  'shares': 1,
  'plays': 100,
};

void main() {
  group('YouTubeVodClient', () {
    test('home parses cards and continuation; search reuses visitorData', () async {
      final http = _YtHttp();
      final client = YouTubeVodClient(http);
      final home = await client.home();
      expect(home.items.single.id, 'abcdefghijk');
      expect(home.items.single.authorId, 'UC1234567890123456789012');
      expect(home.items.single.duration, const Duration(minutes: 3, seconds: 25));
      expect(home.continuation, 'home-next');
      expect(http.requests.single.site, 'youtube');
      final found = await client.search('cats');
      expect(found.items.single.title, 'Found');
      final searchBody = jsonDecode(utf8.decode(http.requests.last.body!)) as Map<String, dynamic>;
      expect(searchBody['query'], 'cats');
    });

    test('detail carries related and comments token; comments page', () async {
      final client = YouTubeVodClient(_YtHttp());
      const video = YtVideo(id: 'abcdefghijk', title: 'Main');
      final detail = await client.detail(video);
      expect(detail.related.single.title, 'Related');
      expect(detail.commentsContinuation, 'comments-token');
      final comments = await client.comments(detail.commentsContinuation!);
      expect(comments.items.single.text, 'Nice');
      expect(comments.items.single.replyCount, 3);
      expect(comments.continuation, 'comments-next');
    });

    test('empty response is ApiChanged, not an empty feed', () {
      expect(() => YouTubeVodClient.parseVideoPage(const {'contents': <Object?>[]}), throwsA(isA<ApiChanged>()));
    });
  });

  group('TikTokVodClient', () {
    test('feed visits For You and slices by offset', () async {
      final pages = <Uri>[];
      Future<Object?> guest({
        required String site,
        required Uri page,
        required String capture,
        required String script,
        CancelToken? cancel,
      }) async {
        pages.add(page);
        expect(site, 'tiktok');
        return {
          'kind': 'ok',
          'items': [for (var i = 0; i < 25; i++) _ttRow(i)],
          'hasMore': true,
        };
      }

      final client = TikTokVodClient(http: _YtHttp(), guest: guest);
      final first = await client.feed();
      expect(pages.single.path, '/foryou');
      expect(first.items, hasLength(25));
      expect(first.items.first.playUrl, contains('tiktok.com'));
      expect(first.nextOffset, 25);
      final second = await client.feed(offset: 20);
      expect(second.items, hasLength(5));
    });

    test('search and author and comments use official pages', () async {
      final pages = <Uri>[];
      Future<Object?> guest({
        required String site,
        required Uri page,
        required String capture,
        required String script,
        CancelToken? cancel,
      }) async {
        pages.add(page);
        if (page.path == '/search') {
          return {
            'kind': 'ok',
            'items': [_ttRow(0)],
            'hasMore': false,
          };
        }
        if (page.path == '/@author') {
          return {
            'kind': 'ok',
            'user': {'username': 'author', 'name': 'Author', 'followers': 42, 'verified': true},
            'items': [_ttRow(1)],
            'hasMore': false,
          };
        }
        return {
          'kind': 'ok',
          'comments': [
            {'id': 'c1', 'text': 'Hi', 'author': 'Fan', 'username': 'fan', 'likes': 5, 'replies': 1},
          ],
          'hasMore': false,
        };
      }

      final client = TikTokVodClient(http: _YtHttp(), guest: guest);
      expect((await client.search('dance')).items.single.title, 'Clip 0');
      final author = await client.author('author');
      expect(author.author.followers, 42);
      expect(author.author.verified, isTrue);
      final video = author.page.items.single;
      final comments = await client.comments(video);
      expect(comments.items.single.text, 'Hi');
      expect(pages.map((p) => p.path), ['/search', '/@author', '/@author/video/${video.id}']);
    });

    test('login refusal surfaces as NeedsLogin for search', () async {
      Future<Object?> guest({
        required String site,
        required Uri page,
        required String capture,
        required String script,
        CancelToken? cancel,
      }) async => {'kind': 'login'};
      final client = TikTokVodClient(http: _YtHttp(), guest: guest);
      await expectLater(client.search('x'), throwsA(isA<NeedsLogin>()));
    });

    test('untrusted play URL is dropped, item kept for resolver', () {
      final videos = TikTokVodClient.parseVideos({
        'items': [
          {..._ttRow(0), 'playUrl': 'https://evil.example/video.mp4'},
        ],
      });
      expect(videos.single.playUrl, isEmpty);
    });
  });
}
