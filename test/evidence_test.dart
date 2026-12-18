import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/services/screening/evidence.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Map<String, Object> _ok(Object data) => {'code': 0, 'data': data};

final _nav = _ok({
  'wbi_img': {
    'img_url':
        'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
    'sub_url':
        'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
  },
});

final _view = _ok({
  'bvid': 'BV1TEST0001',
  'aid': 12345,
  'cid': 67890,
  'title': '示例视频',
  'desc': '这是视频简介',
  'pic': '//i0.hdslb.com/cover.jpg',
  'duration': 300,
  'tname': '知识',
  'owner': {'mid': 777, 'name': '测试UP'},
  'stat': {
    'view': 1000,
    'like': 50,
    'coin': 10,
    'favorite': 20,
    'share': 2,
    'reply': 3,
    'danmaku': 4,
  },
});

final _replies = _ok({
  'page': {'count': 3},
  'replies': [
    {
      'member': {'mid': 999, 'uname': 'private-comment-user'},
      'content': {'message': '第一条评论'},
      'like': 5,
      'rcount': 2,
      'ctime': 1700000000,
    },
    {
      'content': {'message': '第二条评论'},
      'like': 1,
      'rcount': 0,
      'ctime': 1700000001,
    },
  ],
});

final _archives = _ok({
  'list': {
    'vlist': [
      {'bvid': 'BV1TEST0001', 'title': '当前视频', 'play': 10},
      {'bvid': 'BV1OTHER002', 'title': '另一个投稿', 'play': 20},
      {'bvid': 'BV1OTHER003', 'title': '第三个投稿', 'play': 30},
    ],
  },
});

final _player = _ok({
  'subtitle': {
    'subtitles': [
      {
        'lan': 'zh-CN',
        'lan_doc': '中文（自动生成）',
        'subtitle_url': '//aisubtitle.hdslb.com/bfs/subtitle/zh.json',
      },
      {
        'lan': 'en-US',
        'lan_doc': 'English',
        'subtitle_url': 'https://i0.hdslb.com/bfs/subtitle/en.json',
      },
    ],
  },
});

final _subtitleBody = {
  'body': [
    {'from': 0, 'to': 1.5, 'content': '第一条字幕'},
    {'from': 1.5, 'to': 3.0, 'content': 'second line'},
    {'from': 3.0, 'to': 4.0, 'content': '第三条'},
  ],
};

const _segments = [
  {
    'segment': [50.0, 55.0],
    'category': 'selfpromo',
    'actionType': 'skip',
    'UUID': 'second',
  },
  {
    'segment': [28.133, 35.5],
    'category': 'sponsor',
    'actionType': 'skip',
    'UUID': 'first',
  },
  {
    'segment': [10],
    'category': 'invalid',
  },
];

const _standardSubtitles = {
  'available': true,
  'count': 2,
  'languages': ['zh-CN', 'en-US'],
  'names': ['中文（自动生成）', 'English'],
  'language': 'zh-CN',
  'segments': [
    {'from': 0.0, 'to': 1.5, 'text': '第一条字幕'},
    {'from': 1.5, 'to': 3.0, 'text': 'second line'},
    {'from': 3.0, 'to': 4.0, 'text': '第三条'},
  ],
  'text': '第一条字幕 second line 第三条',
  'bonus': 1,
};

FutureOr<ResponseBody> _standardRoute(RequestOptions request) {
  final path = request.uri.path;
  final host = request.uri.host;
  if (host == 'bsb.prts.cc') return _json(_segments);
  if (host == 'aisubtitle.hdslb.com') return _json(_subtitleBody);
  if (path == '/x/web-interface/nav') return _json(_nav);
  if (path == '/x/web-interface/view') return _json(_view);
  if (path == '/x/v2/reply') return _json(_replies);
  if (path == '/x/space/wbi/arc/search') return _json(_archives);
  if (path == '/x/player/wbi/v2') return _json(_player);
  return _json({'code': -404, 'message': 'not found'}, 404);
}

void main() {
  late Box localCache;
  late Box<int> watchProgress;

  setUpAll(() async {
    localCache = await Hive.openBox(
      'evidenceLocalCacheTest',
      bytes: Uint8List(0),
    );
    watchProgress = await Hive.openBox<int>(
      'evidenceWatchProgressTest',
      bytes: Uint8List(0),
    );
    GStorage.localCache = localCache;
    GStorage.watchProgress = watchProgress;
  });

  setUp(() async {
    await localCache.clear();
    await watchProgress.clear();
    Evidence.resetForTesting();
  });

  tearDownAll(Hive.close);

  test('video collects basic info, comments, up videos, subtitle text, cover and sponsor segments', () async {
    final adapter = _Adapter(_standardRoute);
    Evidence.httpClientAdapter = adapter;

    final result = await Evidence.video(bvid: ' BV1TEST0001 ', uid: 777);

    expect(result['bvid'], 'BV1TEST0001');
    expect(result['ok'], isTrue);
    expect(result['degraded'], isFalse);
    expect(result['degradedSources'], isEmpty);
    expect(result['aid'], 12345);
    expect(result['cid'], 67890);
    expect(result['title'], '示例视频');
    expect(result['desc'], '这是视频简介');
    expect(result['category'], '知识');
    expect(result['owner'], {'mid': 777, 'name': '测试UP'});
    expect(result['cover'], {
      'url': 'https://i0.hdslb.com/cover.jpg',
      'available': true,
    });
    expect(result['stats']['view'], 1000);
    expect(result['comments'], [
      {
        'text': '第一条评论',
        'like': 5,
        'replyCount': 2,
        'createdAt': 1700000000,
      },
      {
        'text': '第二条评论',
        'like': 1,
        'replyCount': 0,
        'createdAt': 1700000001,
      },
    ]);
    expect(result['commentCount'], 3);
    expect(result['upVideos'], [
      {
        'bvid': 'BV1OTHER002',
        'title': '另一个投稿',
        'duration': 0,
        'play': 20,
        'commentCount': 0,
        'createdAt': 0,
      },
      {
        'bvid': 'BV1OTHER003',
        'title': '第三个投稿',
        'duration': 0,
        'play': 30,
        'commentCount': 0,
        'createdAt': 0,
      },
    ]);
    expect(result['subtitle'], _standardSubtitles);
    expect(result['subtitleBonus'], isTrue);
    expect(result['sponsorSegments'], [
      {
        'start': 28.133,
        'end': 35.5,
        'startMs': 28133,
        'endMs': 35500,
        'category': 'sponsor',
        'actionType': 'skip',
      },
      {
        'start': 50.0,
        'end': 55.0,
        'startMs': 50000,
        'endMs': 55000,
        'category': 'selfpromo',
        'actionType': 'skip',
      },
    ]);

    expect(
      adapter.requests.map((request) => request.method),
      everyElement('GET'),
    );
    final subtitleRequest = adapter.requests.singleWhere(
      (request) => request.uri.host == 'aisubtitle.hdslb.com',
    );
    expect(subtitleRequest.uri.scheme, 'https');
    expect(subtitleRequest.uri.path, '/bfs/subtitle/zh.json');
    for (final request in adapter.requests) {
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
    }
    final archiveRequest = adapter.requests.singleWhere(
      (request) => request.uri.path == '/x/space/wbi/arc/search',
    );
    expect(archiveRequest.uri.queryParameters['mid'], '777');
    expect(archiveRequest.uri.queryParameters['w_rid'], isNotEmpty);
    expect(archiveRequest.uri.queryParameters['wts'], isNotEmpty);

    final encoded = jsonEncode(result);
    expect(encoded, isNot(contains('private-comment-user')));
    expect(encoded, isNot(contains('"mid":999')));
  });

  test('subtitle content is clipped into bounded segments', () async {
    final manySegments = {
      'body': [
        for (var index = 0; index < 40; index++)
          {
            'from': index.toDouble(),
            'to': index + 1.0,
            'content': List.filled(100, '字').join(),
          },
      ],
    };
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (request.uri.host == 'aisubtitle.hdslb.com') {
        return _json(manySegments);
      }
      if (request.uri.host == 'bsb.prts.cc') return _json(const []);
      if (path == '/x/web-interface/nav') return _json(_nav);
      if (path == '/x/web-interface/view') return _json(_view);
      if (path == '/x/v2/reply') return _json(_replies);
      if (path == '/x/space/wbi/arc/search') return _json(_archives);
      if (path == '/x/player/wbi/v2') return _json(_player);
      return _json({'code': -404, 'message': 'not found'}, 404);
    });
    Evidence.httpClientAdapter = adapter;

    final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 777);
    final subtitle = result['subtitle'] as Map<String, dynamic>;
    final segments = subtitle['segments'] as List;
    final text = subtitle['text'] as String;

    expect(subtitle['available'], isTrue);
    expect(segments.length, lessThanOrEqualTo(30));
    expect(text.length, lessThanOrEqualTo(2000));
    expect(text.length, 2000);
    final last = segments.last as Map<String, dynamic>;
    expect((last['text'] as String).length, 81);
  });

  test('subtitle rejects insecure or non-bilibili URLs and degrades', () async {
    final badPlayer = _ok({
      'subtitle': {
        'subtitles': [
          {
            'lan': 'zh-CN',
            'lan_doc': '中文',
            'subtitle_url': 'http://aisubtitle.hdslb.com/bfs/subtitle/zh.json',
          },
          {
            'lan': 'en-US',
            'lan_doc': 'English',
            'subtitle_url': 'https://evil.example/bfs/subtitle/en.json',
          },
        ],
      },
    });
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (request.uri.host == 'bsb.prts.cc') return _json(const []);
      if (path == '/x/web-interface/nav') return _json(_nav);
      if (path == '/x/web-interface/view') return _json(_view);
      if (path == '/x/v2/reply') return _json(_replies);
      if (path == '/x/space/wbi/arc/search') return _json(_archives);
      if (path == '/x/player/wbi/v2') return _json(badPlayer);
      return _json({'code': -404, 'message': 'not found'}, 404);
    });
    Evidence.httpClientAdapter = adapter;

    final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 777);

    expect(result['degraded'], isTrue);
    expect(result['degradedSources'], contains('subtitle'));
    expect(result['sources']['subtitle'], {
      'ok': false,
      'error': 'no allowed subtitle url',
    });
    expect(result['subtitle']['available'], isFalse);
    expect(result['subtitle']['text'], '');
    expect(result['subtitleBonus'], isFalse);
    expect(
      adapter.requests.where(
        (request) =>
            request.uri.host == 'evil.example' ||
            request.uri.scheme == 'http' ||
            request.uri.host == 'aisubtitle.hdslb.com',
      ),
      isEmpty,
    );
  });

  test(
    'video degrades a timed out source without failing the whole call',
    () async {
      final never = Completer<ResponseBody>();
      final adapter = _Adapter((request) {
        if (request.uri.path == '/x/v2/reply') return never.future;
        return _standardRoute(request);
      });
      Evidence.httpClientAdapter = adapter;
      Evidence.sourceTimeout = const Duration(milliseconds: 60);

      final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 777);

      expect(result['ok'], isTrue);
      expect(result['degraded'], isTrue);
      expect(result['degradedSources'], contains('comments'));
      expect(result['sources']['comments'], {
        'ok': false,
        'error': 'timeout',
      });
      expect(result['sources']['basic'], {'ok': true});
      expect(result['comments'], isEmpty);
      expect(result['upVideos'], hasLength(2));
      expect(result['subtitle']['available'], isTrue);
      expect(result['sponsorSegments'], hasLength(2));
    },
  );

  test('video degrades basic timeout and still uses the supplied uid for up videos', () async {
    final never = Completer<ResponseBody>();
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (request.uri.host == 'bsb.prts.cc') return never.future;
      if (path == '/x/web-interface/nav') return _json(_nav);
      if (path == '/x/web-interface/view') return never.future;
      if (path == '/x/space/wbi/arc/search') return _json(_archives);
      return never.future;
    });
    Evidence.httpClientAdapter = adapter;
    Evidence.sourceTimeout = const Duration(milliseconds: 60);

    final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 555);

    expect(result['ok'], isFalse);
    expect(result['degraded'], isTrue);
    expect(
      result['degradedSources'],
      containsAll(['basic', 'comments', 'subtitle', 'sponsor', 'cover']),
    );
    expect(result['uid'], 555);
    expect(result['title'], '');
    expect(result['cover'], {'url': '', 'available': false});
    expect(result['sources']['upVideos'], {'ok': true});
    expect(result['upVideos'], hasLength(2));
    final archiveRequest = adapter.requests.singleWhere(
      (request) => request.uri.path == '/x/space/wbi/arc/search',
    );
    expect(archiveRequest.uri.queryParameters['mid'], '555');
  });

  test(
    'video falls back to unsigned endpoints when wbi keys are unavailable',
    () async {
      final adapter = _Adapter((request) {
        final path = request.uri.path;
        if (request.uri.host == 'bsb.prts.cc') return _json(const []);
        if (request.uri.host == 'aisubtitle.hdslb.com') {
          return _json(_subtitleBody);
        }
        if (path == '/x/web-interface/nav') {
          return _json({'code': -101, 'message': 'not login'});
        }
        if (path == '/x/web-interface/view') return _json(_view);
        if (path == '/x/v2/reply') return _json(_replies);
        if (path == '/x/space/arc/search') return _json(_archives);
        if (path == '/x/player/v2') return _json(_player);
        return _json({'code': -404, 'message': 'not found'}, 404);
      });
      Evidence.httpClientAdapter = adapter;

      final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 777);

      expect(result['degraded'], isFalse);
      expect(result['subtitle']['available'], isTrue);
      expect(result['subtitle']['text'], '第一条字幕 second line 第三条');
      expect(result['upVideos'], hasLength(2));
      expect(
        adapter.requests.map((request) => request.uri.path),
        containsAll(['/x/space/arc/search', '/x/player/v2']),
      );
    },
  );

  test(
    'video treats sponsor 404 as empty segments and empty bvid as degraded',
    () async {
      final adapter = _Adapter((request) {
        if (request.uri.host == 'bsb.prts.cc') {
          return ResponseBody.fromString('', 404);
        }
        return _standardRoute(request);
      });
      Evidence.httpClientAdapter = adapter;

      final result = await Evidence.video(bvid: 'BV1TEST0001', uid: 777);
      expect(result['sources']['sponsor'], {'ok': true});
      expect(result['sponsorSegments'], isEmpty);
      expect(result['degraded'], isFalse);

      final requestsBefore = adapter.requests.length;
      final empty = await Evidence.video(bvid: '   ', uid: 777);
      expect(empty['ok'], isFalse);
      expect(empty['degraded'], isTrue);
      expect(empty['degradedSources'], ['bvid']);
      expect(adapter.requests.length, requestsBefore);
    },
  );

  test('profile aggregates real preference inputs and never leaks raw personal data', () async {
    Evidence.debugProfileLoaders = EvidenceProfileLoaders(
      history: () async => {
        'items': [
          {'progress': -1, 'duration': 600, 'tag': '知识'},
          {'progress': 580, 'duration': 600, 'tag': '知识'},
          {'progress': 100, 'duration': 600, 'tag': '科技'},
          {'progress': 30, 'duration': 600, 'tag': '   '},
        ],
      },
      favorites: () async => {
        'count': 2,
        'folders': [
          {
            'mediaCount': 5,
            'title': 'secret-folder',
            'items': [
              {'title': '机器学习 入门', 'uploader': '老师A'},
              {'title': 'Dart 编程', 'uploader': '老师B'},
            ],
          },
          {
            'mediaCount': 3,
            'title': 'private-folder',
            'items': [
              {'title': '机器学习 实战', 'uploader': '老师A'},
            ],
          },
        ],
      },
      follows: () async => {
        'total': 12,
        'items': [
          {
            'name': 'UP甲',
            'tags': ['官方认证'],
          },
          {
            'name': 'UP乙',
            'uname': 'secret-follow',
            'mid': 123456,
          },
        ],
      },
      likes: () async => {
        'total': 7,
        'items': [
          {
            'title': '算法 入门',
            'rawTitle': 'secret-liked-title',
            'id': 123456,
          },
        ],
      },
      coins: () async => {
        'total': 9,
        'items': [
          {
            'title': '技术 教程',
            'rawTitle': 'secret-coined-title',
            'id': 123456,
          },
        ],
      },
    );

    final profile = await Evidence.profile();

    expect(profile['localOnly'], isTrue);
    expect(profile['rawDataIncluded'], isFalse);
    expect(profile['historyCount'], 4);
    expect(profile['completedCount'], 2);
    expect(profile['completionRate'], 0.5);
    expect(profile['quickExitCount'], 2);
    expect(profile['quickExitRate'], 0.5);
    expect(profile['rewindCount'], 2);
    expect(profile['rewindRate'], 0.5);
    expect(profile['favoriteCount'], 8);
    expect(profile['favoriteFolderCount'], 2);
    expect(profile['followCount'], 12);
    expect(profile['likeCount'], 7);
    expect(profile['coinCount'], 9);
    expect(profile['interestTags'], {
      '知识': 0.6667,
      '科技': 0.3333,
    });

    final keywords = profile['preferredKeywords'] as Map<String, dynamic>;
    expect(keywords.keys, containsAll(['机器学习', 'dart', '编程', '算法', '技术']));
    expect(keywords['机器学习'], 0.1429);
    expect(
      keywords.values.fold<double>(0, (sum, value) => sum + value),
      closeTo(1, 0.01),
    );
    final uploaders = profile['preferredUploaders'] as Map<String, dynamic>;
    expect(uploaders, {
      '老师A': 0.4,
      'UP乙': 0.2,
      'UP甲': 0.2,
      '老师B': 0.2,
    });

    expect(profile['degraded'], isFalse);
    expect(profile['degradedSources'], isEmpty);
    expect(
      profile['sources'].keys,
      containsAll(['history', 'favorites', 'follows', 'likes', 'coins']),
    );

    final cacheKey = Evidence.profileCacheKeyForTesting(null);
    final encodedProfile = jsonEncode(profile);
    final cached = jsonEncode(localCache.get(cacheKey));
    for (final secret in [
      'secret',
      'private-folder',
      '123456',
      'rawTitle',
    ]) {
      expect(encodedProfile, isNot(contains(secret)));
      expect(cached, isNot(contains(secret)));
    }
    final cachedMap = localCache.get(cacheKey) as Map;
    expect(cachedMap.keys, isNot(contains('items')));
    expect((cachedMap['history'] as Map)['count'], 4);
    expect((cachedMap['favorites'] as Map)['videos'], 8);
  });

  test('profile caches are isolated per account', () async {
    Evidence.debugCurrentUid = 111;
    Evidence.debugProfileLoaders = EvidenceProfileLoaders(
      history: () async => {
        'items': [
          {'progress': -1, 'duration': 100, 'tag': '账号一'},
        ],
      },
      favorites: () async => {
        'folders': [
          {
            'mediaCount': 2,
            'items': [
              {'title': '账号一内容', 'uploader': 'UP一'},
            ],
          },
        ],
      },
      follows: () async => {'total': 1},
      likes: () async => {'total': 1},
      coins: () async => {'total': 1},
    );
    final first = await Evidence.profile();
    expect(first['historyCount'], 1);
    expect(first['favoriteCount'], 2);
    expect(first['interestTags'], {'账号一': 1.0});

    Evidence.debugCurrentUid = 222;
    Evidence.debugProfileLoaders = EvidenceProfileLoaders(
      history: () async => {
        'items': [
          {'progress': -1, 'duration': 100, 'tag': '账号二'},
          {'progress': 10, 'duration': 100, 'tag': '账号二'},
        ],
      },
      favorites: () async => {
        'folders': [
          {
            'mediaCount': 5,
            'items': [
              {'title': '账号二内容', 'uploader': 'UP二'},
            ],
          },
        ],
      },
      follows: () async => {'total': 3},
      likes: () async => {'total': 4},
      coins: () async => {'total': 5},
    );
    final second = await Evidence.profile();
    expect(second['historyCount'], 2);
    expect(second['favoriteCount'], 5);
    expect(second['interestTags'], {'账号二': 1.0});

    final key111 = Evidence.profileCacheKeyForTesting(111);
    final key222 = Evidence.profileCacheKeyForTesting(222);
    expect(key111, isNot(key222));
    expect((localCache.get(key111) as Map)['history']['count'], 1);
    expect((localCache.get(key222) as Map)['history']['count'], 2);

    // A failing account 111 request must only reuse account 111's cache.
    final never = Completer<Map<String, dynamic>>();
    Evidence.debugCurrentUid = 111;
    Evidence.debugProfileLoaders = EvidenceProfileLoaders(
      history: () => never.future,
      favorites: () => never.future,
      follows: () => never.future,
      likes: () => never.future,
      coins: () => never.future,
    );
    Evidence.sourceTimeout = const Duration(milliseconds: 50);
    final fallback = await Evidence.profile();
    expect(fallback['degraded'], isTrue);
    expect(fallback['historyCount'], 1);
    expect(fallback['favoriteCount'], 2);
    expect(fallback['interestTags'], {'账号一': 1.0});
    expect(fallback['sources']['history'], {
      'ok': false,
      'error': 'timeout',
      'cached': true,
    });
  });

  test(
    'profile falls back to cached aggregates when a source times out',
    () async {
      Evidence.debugProfileLoaders = EvidenceProfileLoaders(
        history: () async => {
          'items': [
            {'progress': -1, 'duration': 100, 'tag': '知识'},
            {'progress': 10, 'duration': 100, 'tag': '科技'},
          ],
        },
        favorites: () async => {
          'folders': [
            {'mediaCount': 4},
          ],
        },
        follows: () async => {'total': 6},
        likes: () async => {'total': 8},
        coins: () async => {'total': 2},
      );
      await Evidence.profile();

      final never = Completer<Map<String, dynamic>>();
      Evidence.debugProfileLoaders = EvidenceProfileLoaders(
        history: () => never.future,
        favorites: () async => {
          'folders': [
            {
              'mediaCount': 10,
              'items': [
                {'title': '新收藏', 'uploader': '新UP'},
              ],
            },
          ],
        },
        follows: () async => {'total': 1},
        likes: () async => {'total': 2},
        coins: () async => {'total': 3},
      );
      Evidence.sourceTimeout = const Duration(milliseconds: 60);

      final profile = await Evidence.profile();

      expect(profile['degraded'], isTrue);
      expect(profile['degradedSources'], ['history']);
      expect(profile['historyCount'], 2);
      expect(profile['completedCount'], 1);
      expect(profile['completionRate'], 0.5);
      expect(profile['quickExitCount'], 1);
      expect(profile['quickExitRate'], 0.5);
      expect(profile['interestTags'], {'知识': 0.5, '科技': 0.5});
      expect(profile['sources']['history'], {
        'ok': false,
        'error': 'timeout',
        'cached': true,
      });
      expect(profile['favoriteCount'], 10);
      expect(profile['followCount'], 1);
      expect(profile['likeCount'], 2);
      expect(profile['coinCount'], 3);
      expect(
        (profile['preferredKeywords'] as Map).containsKey('新收藏'),
        isTrue,
      );
      expect(
        (profile['preferredUploaders'] as Map).containsKey('新UP'),
        isTrue,
      );
    },
  );

  test(
    'profile default loaders stay local when no account is stored',
    () async {
      await watchProgress.put('101', 5000);
      await watchProgress.put('102', 9000);
      Evidence.debugProfileLoaders = null;

      final profile = await Evidence.profile();

      expect(profile['historyCount'], 2);
      expect(profile['quickExitCount'], 0);
      expect(profile['favoriteCount'], 0);
      expect(profile['followCount'], 0);
      expect(profile['likeCount'], 0);
      expect(profile['coinCount'], 0);
      expect(profile['preferredKeywords'], isEmpty);
      expect(profile['preferredUploaders'], isEmpty);
      expect(profile['degraded'], isFalse);
      expect(profile['sources'].values, everyElement({'ok': true}));
    },
  );

  test(
    'profile returns zeroed degraded map when all loaders fail without cache',
    () async {
      final never = Completer<Map<String, dynamic>>();
      Evidence.debugProfileLoaders = EvidenceProfileLoaders(
        history: () => never.future,
        favorites: () => never.future,
        follows: () => never.future,
        likes: () => never.future,
        coins: () => never.future,
      );
      Evidence.sourceTimeout = const Duration(milliseconds: 50);

      final profile = await Evidence.profile();

      expect(profile['degraded'], isTrue);
      expect(
        profile['degradedSources'],
        containsAll(['history', 'favorites', 'follows', 'likes', 'coins']),
      );
      expect(profile['historyCount'], 0);
      expect(profile['completionRate'], 0.0);
      expect(profile['quickExitCount'], 0);
      expect(profile['favoriteCount'], 0);
      expect(profile['followCount'], 0);
      expect(profile['likeCount'], 0);
      expect(profile['coinCount'], 0);
      expect(profile['interestTags'], isEmpty);
      expect(profile['preferredKeywords'], isEmpty);
      expect(profile['preferredUploaders'], isEmpty);
      expect(profile['localOnly'], isTrue);
      expect(profile['rawDataIncluded'], isFalse);
    },
  );
}
