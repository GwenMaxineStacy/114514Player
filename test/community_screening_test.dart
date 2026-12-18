import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/services/screening/community.dart';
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

ResponseBody _text(String body, [int status = 200]) =>
    ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );

Dio _dio(_Adapter adapter) => Dio()..httpClientAdapter = adapter;

const _flags = {
  'data': [
    {
      'code': 'spam',
      'name': '垃圾内容',
      'description': '流水线垃圾账号',
      'recommended': true,
      'uidCount': 5,
    },
    {
      'code': 'sales',
      'name': '推销带货',
      'description': '广告引流',
      'recommended': false,
      'uidCount': 3,
    },
  ],
};

void main() {
  late Box cache;

  setUpAll(() async {
    cache = await Hive.openBox(
      'communityScreeningTest',
      bytes: Uint8List(0),
    );
  });

  setUp(() async {
    await cache.clear();
  });

  tearDownAll(Hive.close);

  test('refresh loads built-in rules and persists category settings', () async {
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (path == '/api/flags') return _json(_flags);
      if (path == '/uploads/rules/spam.txt') {
        return _text('# comment\n1001\n1002\n');
      }
      if (path == '/uploads/rules/sales.txt') {
        return _text('2001\n2002, 2003\n');
      }
      return _text('', 404);
    });
    final now = DateTime.utc(2026, 12, 17, 12);
    final community = Community(
      dio: _dio(adapter),
      cache: cache,
      now: () => now,
    );

    await community.refresh();

    expect(community.categories.map((item) => item.code), ['spam', 'sales']);
    expect(community.isCategoryEnabled('spam'), isTrue);
    expect(community.isCategoryEnabled('sales'), isFalse);
    expect(community.reason(1001), '垃圾内容');
    final matched = community.match(1001);
    expect(matched?.type, CommunityMatchType.category);
    expect(matched?.code, 'spam');
    expect(community.reason(2001), isNull);
    expect(community.lastRefreshAt, now);
    expect(community.lastRefreshErrors, isEmpty);

    expect(adapter.requests.map((request) => request.method), everyElement('GET'));
    for (final request in adapter.requests) {
      expect(request.uri.host, 'bilibili-blocker.guoyunhe.me');
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains(anyOf('cookie', 'authorization'))),
      );
    }
    expect(
      adapter.requests.map((request) => request.uri.path).toSet(),
      {
        '/api/flags',
        '/uploads/rules/spam.txt',
        '/uploads/rules/sales.txt',
      },
    );

    await community.setCategoryEnabled('sales', true);
    await community.setCategoryEnabled('spam', false);
    expect(community.reason(1001), isNull);
    expect(community.reason(2001), '推销带货');

    final offline = Community(
      dio: _dio(_Adapter((request) => _text('', 503))),
      cache: cache,
    );
    expect(offline.reason(2001), '推销带货');
    expect(offline.reason(1001), isNull);
    expect(offline.isCategoryEnabled('sales'), isTrue);
    expect(offline.isCategoryEnabled('spam'), isFalse);
    expect(offline.lastRefreshAt?.toUtc(), now);
  });

  test('whitelist, blacklist and follow exemption precedence persists', () async {
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (path == '/api/flags') return _json(_flags);
      if (path == '/uploads/rules/spam.txt') {
        return _text('1001\n1002\n1003\n1004\n1005\n1006\n');
      }
      if (path == '/uploads/rules/sales.txt') return _text('2001\n');
      return _text('', 404);
    });
    final dio = _dio(adapter);
    final community = Community(dio: dio, cache: cache);
    await community.refresh();

    await community.setBlacklist([1003, 1004, 1006]);
    await community.setWhitelist([1001, 1003]);
    await community.setFollowedUids([1005, 1006]);

    expect(community.reason(1001), isNull);
    expect(community.reason(1002), '垃圾内容');
    expect(community.reason(1003), isNull);
    expect(community.reason(1004), '黑名单');
    expect(community.match(1004)?.type, CommunityMatchType.blacklist);
    expect(community.reason(1005), isNull);
    expect(community.reason(1006), '黑名单');

    await community.setExemptFollowed(false);
    expect(community.reason(1005), '垃圾内容');
    await community.setFollowed(1002, true);
    await community.setExemptFollowed(true);
    expect(community.reason(1002), isNull);
    await community.setFollowed(1002, false);
    expect(community.reason(1002), '垃圾内容');

    await community.setEnabled(false);
    expect(community.reason(1002), isNull);
    expect(community.reason(1004), isNull);
    await community.setEnabled(true);
    await community.setExemptFollowed(true);

    await community.setExemptFollowed(false);
    final callbackCommunity = Community(
      dio: dio,
      cache: cache,
      isFollowed: (uid) => uid == 1002,
    );
    expect(callbackCommunity.reason(1002), '垃圾内容');
    await callbackCommunity.setExemptFollowed(true);
    expect(callbackCommunity.reason(1002), isNull);
    expect(callbackCommunity.reason(1004), '黑名单');
    expect(callbackCommunity.reason(1001), isNull);

    final offline = Community(
      dio: _dio(_Adapter((request) => _text('', 503))),
      cache: cache,
    );
    expect(offline.reason(1002), '垃圾内容');
    expect(offline.reason(1004), '黑名单');
    expect(offline.reason(1001), isNull);
    expect(offline.exemptFollowed, isTrue);
    expect(offline.blacklist, {1003, 1004, 1006});
    expect(offline.whitelist, {1001, 1003});
    expect(offline.followedUids, {1005, 1006});
  });

  test('custom subscriptions cache and recover from refresh failures', () async {
    var mode = 0;
    final adapter = _Adapter((request) {
      if (mode == 1) return _text('', 503);
      if (mode == 2) {
        final path = request.uri.path;
        if (path == '/api/flags') return _text('{bad', 200);
        if (path == '/uploads/rules/spam.txt') {
          return _text('<html>error</html>', 200);
        }
        return _text('', 200);
      }
      final path = request.uri.path;
      if (path == '/api/flags') return _json(_flags);
      if (path == '/uploads/rules/spam.txt') return _text('1001\n');
      if (path == '/uploads/rules/sales.txt') return _text('2001\n');
      if (request.uri.host == 'custom.example') {
        return _text('9001\n9002 # comment\nbad line\n');
      }
      return _text('', 404);
    });
    final dio = _dio(adapter);
    final community = Community(dio: dio, cache: cache);
    await community.addSubscription(
      url: 'https://custom.example/list.txt',
      name: '我的订阅',
    );
    expect(community.isSubscriptionEnabled('https://custom.example/list.txt'), isTrue);
    await community.refresh();

    expect(community.reason(9001), '自定义订阅：我的订阅');
    expect(community.reason(9002), '自定义订阅：我的订阅');
    expect(community.reason(1001), '垃圾内容');
    final customMatch = community.match(9001);
    expect(customMatch?.type, CommunityMatchType.customSubscription);
    expect(customMatch?.url, 'https://custom.example/list.txt');

    await community.setSubscriptionEnabled(
      'https://custom.example/list.txt',
      false,
    );
    expect(community.reason(9001), isNull);
    await community.setSubscriptionEnabled(
      'https://custom.example/list.txt',
      true,
    );
    expect(community.reason(9001), '自定义订阅：我的订阅');

    mode = 1;
    await community.refresh();
    expect(community.lastRefreshErrors, hasLength(4));
    expect(community.reason(1001), '垃圾内容');
    expect(community.reason(2001), isNull);
    expect(community.reason(9001), '自定义订阅：我的订阅');

    mode = 2;
    await community.refresh();
    expect(community.lastRefreshErrors, hasLength(4));
    expect(community.reason(1001), '垃圾内容');
    expect(community.reason(9001), '自定义订阅：我的订阅');

    final offline = Community(
      dio: _dio(_Adapter((request) => _text('', 503))),
      cache: cache,
    );
    expect(offline.reason(1001), '垃圾内容');
    expect(offline.reason(9001), '自定义订阅：我的订阅');
    expect(offline.subscriptions.single.name, '我的订阅');

    await community.removeSubscription('https://custom.example/list.txt');
    expect(community.reason(9001), isNull);
    expect(community.subscriptions, isEmpty);
    final afterRemove = Community(
      dio: _dio(_Adapter((request) => _text('', 503))),
      cache: cache,
    );
    expect(afterRemove.reason(9001), isNull);

    await community.setCategoryEnabled('sales', true);
    expect(community.reason(2001), '推销带货');
  });

  test('concurrent refresh calls share one request cycle', () async {
    final flagsCompleter = Completer<ResponseBody>();
    final adapter = _Adapter((request) {
      final path = request.uri.path;
      if (path == '/api/flags') return flagsCompleter.future;
      if (path == '/uploads/rules/spam.txt') return _text('1001\n');
      if (path == '/uploads/rules/sales.txt') return _text('2001\n');
      return _text('', 404);
    });
    final community = Community(dio: _dio(adapter), cache: cache);
    final first = community.refresh();
    final second = community.refresh();

    expect(identical(first, second), isTrue);
    flagsCompleter.complete(_json(_flags));
    await Future.wait([first, second]);

    expect(
      adapter.requests.where((request) => request.uri.path == '/api/flags'),
      hasLength(1),
    );
    expect(adapter.requests, hasLength(3));
    expect(community.reason(1001), '垃圾内容');
  });

  test('corrupt cache falls back to defaults and invalid input is rejected', () async {
    await cache.put('communityScreening.settings.v1', {
      'enabled': 'yes',
      'exemptFollowed': 1,
      'blacklist': ['bad', -5, 123],
      'whitelist': 'not-list',
      'subscriptions': [
        {'url': 'not-a-url', 'name': 'bad'},
        {'url': 'https://ok.example/a.txt', 'name': 7, 'enabled': 'yes'},
        'bad',
      ],
    });
    await cache.put('communityScreening.meta.v1', {
      'categories': [
        {
          'code': 'spam',
          'name': '垃圾内容',
          'description': '',
          'recommended': true,
        },
        {
          'code': 'bad code',
          'name': 'x',
          'description': '',
          'recommended': true,
        },
        'bad',
      ],
      'lastRefreshAt': 'bad',
    });
    await cache.put('communityScreening.rule.v1.spam', {
      'uids': [1001, 'bad', -1],
    });
    final community = Community(
      dio: _dio(_Adapter((request) => _text('', 503))),
      cache: cache,
    );

    expect(community.enabled, isTrue);
    expect(community.exemptFollowed, isTrue);
    expect(community.blacklist, {123});
    expect(community.whitelist, isEmpty);
    expect(community.categories.map((item) => item.code), ['spam']);
    expect(community.subscriptions.single.url, 'https://ok.example/a.txt');
    expect(community.subscriptions.single.name, '');
    expect(community.subscriptions.single.enabled, isTrue);
    expect(community.reason(1001), '垃圾内容');
    expect(community.lastRefreshAt, isNull);
    expect(community.reason(-1), isNull);

    await expectLater(
      community.addSubscription(url: 'ftp://x'),
      throwsArgumentError,
    );
    await expectLater(community.addBlacklist(-1), throwsArgumentError);
    await expectLater(community.setFollowed(-1, true), throwsArgumentError);
  });
}
