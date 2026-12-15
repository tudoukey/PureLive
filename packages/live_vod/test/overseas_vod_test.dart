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
}
