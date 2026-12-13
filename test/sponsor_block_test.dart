import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/sponsor_block_servers.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final FutureOr<ResponseBody> Function(RequestOptions) respond;

  _Adapter(this.respond);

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

const _sample = {
  'cid': '196018899',
  'category': 'sponsor',
  'actionType': 'skip',
  'segment': [28.133, 35.5],
  'UUID': 'sample',
};

Future<LoadingState<List<SegmentItemModel>>> _read() =>
    SponsorBlock.getSkipSegments(bvid: 'BV1fK4y1t7hj', cid: 196018899);

void main() {
  late Box cache;

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    cache = await Hive.openBox('catalogTest', bytes: Uint8List(0));
    await GStorage.setting.put(SettingBoxKey.blockUserID, 'private-id');
    isTelevision = true;
  });

  tearDownAll(Hive.close);

  setUp(() => GStorage.setting.delete(SettingBoxKey.blockServer));

  test(
    'TV default uses isolated requests and fails over on bad segments',
    () async {
      final adapter = _Adapter((request) {
        if (request.path == SponsorBlockServers.catalogUrl) return _json({});
        if (request.uri.host == 'eo.bsb.9612306.xyz') {
          return _json([
            {
              ..._sample,
              'segment': [9],
            },
          ]);
        }
        return _json([_sample]);
      });
      SponsorBlock.adapter = adapter;
      final result = await _read();
      expect(result.data.single.segment, [28133, 35500]);
      final reads = adapter.requests.where(
        (request) => request.uri.path == '/api/skipSegments',
      );
      expect(reads.map((request) => request.uri.host), [
        'eo.bsb.9612306.xyz',
        'bsb.prts.cc',
      ]);
      for (final request in adapter.requests) {
        expect(request.followRedirects, isFalse);
        expect(
          request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains(anyOf('cookie', 'authorization', 'referer'))),
        );
        expect(request.uri.toString(), isNot(contains('private-id')));
        expect(request.data, isNull);
      }
      for (final request in reads) {
        expect(request.uri.queryParameters, {
          'videoID': 'BV1fK4y1t7hj',
          'cid': '196018899',
        });
      }
      await _read();
      expect(adapter.requests.last.uri.host, 'bsb.prts.cc');
    },
  );

  test('custom address stays first and empty segments stop retries', () async {
    await GStorage.setting.put(
      SettingBoxKey.blockServer,
      'https://custom.example/bsb/',
    );
    final adapter = _Adapter((request) => _json([]));
    SponsorBlock.adapter = adapter;
    expect((await _read()).data, isEmpty);
    expect(
      adapter.requests
          .singleWhere(
            (request) => request.path != SponsorBlockServers.catalogUrl,
          )
          .path,
      'https://custom.example/bsb/api/skipSegments',
    );
  });

  test(
    'private reads and writes stay on the configured server even on failure',
    () async {
      await GStorage.setting.put(
        SettingBoxKey.blockServer,
        'https://private.example/',
      );
      final adapter = _Adapter((request) => _json({}, 503));
      SponsorBlock.adapter = adapter;
      await SponsorBlock.userInfo(['viewCount']);
      await SponsorBlock.voteOnSponsorTime(uuid: 'sample', type: 1);
      await SponsorBlock.viewedVideoSponsorTime('sample');
      await SponsorBlock.postSkipSegments(
        bvid: 'BV1fK4y1t7hj',
        cid: 196018899,
        videoDuration: 295,
        segments: [],
      );
      await SponsorBlock.postPortVideo(
        bvid: 'BV1fK4y1t7hj',
        cid: 196018899,
        ytbId: 'sample',
        videoDuration: 295,
      );
      expect(adapter.requests.map((request) => request.method), [
        'GET',
        'POST',
        'POST',
        'POST',
        'POST',
      ]);
      for (final request in adapter.requests) {
        expect(request.uri.host, 'private.example');
        expect(request.followRedirects, isFalse);
        expect(request.headers, isNot(contains('cookie')));
        expect(request.headers, isNot(contains('authorization')));
      }
      expect(adapter.requests.first.queryParameters['userID'], 'private-id');
    },
  );

  test(
    'expired cache serves immediately, refreshes once and survives restart',
    () async {
      await cache.put(SponsorBlockServers.cacheKey, {
        'time': 0,
        'servers': ['https://cached.example'],
      });
      final pending = Completer<ResponseBody>();
      final adapter = _Adapter((request) => pending.future);
      final dio = Dio()..httpClientAdapter = adapter;
      final pool = SponsorBlockServers(dio, cache);
      const primary = 'https://first.example';
      Future<LoadingState<String>> send(String url) async =>
          url == primary ? const Error('unavailable', code: 503) : Success(url);
      final results = await Future.wait([
        pool.read(primary, send),
        pool.read(primary, send),
      ]);
      expect(
        results.map((result) => result.data),
        everyElement('https://cached.example'),
      );
      final updated = cache.watch(key: SponsorBlockServers.cacheKey).first;
      pending.complete(
        _json({
          'servers': [
            {'url': 'http://unsafe.example'},
            {'url': 'https://user:secret@unsafe.example'},
            {'url': 'https://localhost'},
            {'url': 'https://127.0.0.1'},
            {'url': 'https://unsafe.example?token=secret'},
            {'url': 'https://new.example/'},
            {'url': 'https://new.example'},
            null,
          ],
        }),
      );
      final event = await updated.timeout(const Duration(seconds: 2));
      expect(event.value['servers'], ['https://new.example']);
      final restarted = SponsorBlockServers(dio, cache);
      expect((await restarted.read(primary, send)).data, 'https://new.example');
      expect(adapter.requests.single.path, SponsorBlockServers.catalogUrl);
    },
  );

  test('broken catalog keeps cached nodes and bounds retries', () async {
    final stale = {
      'time': 0,
      'servers': [
        'https://one.example',
        'https://two.example',
        'https://three.example',
      ],
    };
    await cache.put(SponsorBlockServers.cacheKey, stale);
    final adapter = _Adapter((request) => _json({'servers': []}));
    final pool = SponsorBlockServers(Dio()..httpClientAdapter = adapter, cache);
    final attempts = <String>[];
    Future<LoadingState<String>> fail(String url) async {
      attempts.add(url);
      return const Error('unavailable', code: 429);
    }

    await pool.read('https://one.example', fail);
    expect(attempts, stale['servers']);
    await pool.refreshIfNeeded();
    expect(cache.get(SponsorBlockServers.cacheKey), stale);
    expect(adapter.requests, hasLength(1));
  });
}
