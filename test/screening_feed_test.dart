import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/services/screening/evidence.dart';
import 'package:PiliPlus/services/screening/screening.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw const SocketException('offline');

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('feed_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('feed');
    await Screening.community.setEnabled(false);
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  setUp(() async {
    await GStorage.localCache.delete('screening.ratings.0');
    await GStorage.localCache.delete('screening.config.0');
  });

  RcmdVideoItemModel item(int id) => RcmdVideoItemModel.fromJson({
    'id': id,
    'bvid': 'BV1GJ411x7h$id',
    'goto': 'av',
    'title': 'video $id',
    'duration': 60,
    'owner': {'mid': id, 'name': 'author $id'},
    'stat': {'view': 5000, 'like': 20},
  });

  test('fresh cards win over duplicates in a retained feed', () async {
    await Screening.save({'ai': false});
    final seen = <String>{};
    final fresh = [item(1), item(3), item(3)];
    final old = [item(1), item(2)];
    Screening.apply(fresh, seen: seen);
    Screening.apply(old, enqueue: false, seen: seen);
    expect([...fresh, ...old].map((video) => video.owner.mid), [1, 3, 2]);
  });

  test(
    'a synced review is reused across models and a whitelist wins',
    () async {
      await Screening.save({'ai': true, 'model': 'another-device'});
      final hash = sha256
          .convert(utf8.encode(jsonEncode(['v1', ''])))
          .toString();
      await GStorage.localCache.put('screening.ratings.0', {
        for (final i in [1, 2, 3])
          item(i).bvid!: {
            'quality': i * 30,
            'interest': i * 30,
            'updated': i,
            'uid': i,
            'bvid': item(i).bvid,
            'profileHash': hash,
            'title': 'video $i',
            'reason': 'review',
          },
      });
      final feed = [item(1), item(2), item(3)];
      Screening.apply(feed);
      expect(feed.map((entry) => entry.owner.mid), [3, 2]);
      await Screening.community.addWhitelist(1);
      final restored = [item(1)];
      Screening.apply(restored, enqueue: false);
      expect(restored, hasLength(1));
      await Screening.save({'prompt': 'different'});
      final stale = [item(1), item(2)];
      await Screening.community.removeWhitelist(1);
      Screening.apply(stale, enqueue: false);
      expect(stale, hasLength(2));
    },
  );

  test(
    'low interest vetoes a passing score without invalidating ratings',
    () async {
      const prompt = 'outdoor';
      await Screening.save({'ai': true, 'prompt': prompt});
      final hash = sha256
          .convert(utf8.encode(jsonEncode(['v1', prompt])))
          .toString();
      final scores = [
        (65, 5),
        (64, 14),
        (60, 12),
        (68, 32),
        (55, 82),
        (80, 65),
        (100, 20),
      ];
      await GStorage.localCache.put('screening.ratings.0', {
        for (final (i, score) in scores.indexed)
          item(i + 1).bvid!: {
            'quality': score.$1,
            'interest': score.$2,
            'profileHash': hash,
            'updated': i,
          },
      });
      List<int?> visible() {
        final feed = [for (var i = 1; i <= scores.length; i++) item(i)];
        Screening.apply(feed, enqueue: false);
        return feed.map((e) => e.owner.mid).toList();
      }

      expect(visible(), [4, 5, 6, 7]);
      await Screening.community.addWhitelist(1);
      expect(visible(), [1, 4, 5, 6, 7]);
      await Screening.community.removeWhitelist(1);
      await Screening.save({'interestThreshold': 0});
      expect(visible(), [1, 2, 3, 4, 5, 6, 7]);
      await Screening.save({'interestThreshold': 40});
      expect(visible(), [5, 6]);
      await Screening.save({'interestThreshold': 20});
    },
  );

  test('changing service destinations invalidates old credentials', () async {
    await Screening.save({'token': 'cloud', 'key': 'model', 'autoSync': true});
    await Screening.save({'provider': 'webdav', 'base': 'https://example.org'});
    expect(Screening.config['key'], isEmpty);
    expect(Screening.config['token'], isEmpty);
    expect(Screening.config['autoSync'], isFalse);
  });

  test(
    'limits simultaneous reviews and commits out-of-order results once',
    () async {
      Evidence.debugProfileLoaders = const EvidenceProfileLoaders();
      Evidence.httpClientAdapter = _Offline();
      addTearDown(Evidence.resetForTesting);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = List.generate(5, (_) => Completer<String>());
      final gates = List.generate(5, (_) => Completer<void>());
      var calls = 0;
      var active = 0;
      var peak = 0;
      server.listen((request) async {
        final index = calls++;
        active++;
        if (active > peak) peak = active;
        final body = await utf8.decoder.bind(request).join();
        final bv = RegExp(r'BV1GJ411x7h\d').firstMatch(body)![0]!;
        started[index].complete(bv);
        await gates[index].future;
        active--;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '{"quality":80,"interest":70,"reason":"ok"}',
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      final complete = Completer<void>();
      void listen() {
        if (Screening.history.length == 5 && !complete.isCompleted) {
          complete.complete();
        }
      }

      const timeout = Duration(seconds: 5);
      await Screening.save({
        'base': 'http://127.0.0.1:${server.port}',
        'ai': true,
        'model': 'test',
      });
      Screening.changes.addListener(listen);
      try {
        final cards = [for (var i = 1; i <= 5; i++) item(i)];
        Screening.apply(cards);
        final first = await started[0].future.timeout(timeout);
        final second = await started[1].future.timeout(timeout);
        expect(first, isNot(second));
        Screening.apply([...cards]);
        Screening.prioritize(['BVmissing', item(5).bvid!, item(4).bvid!]);
        gates[1].complete();
        expect(await started[2].future.timeout(timeout), item(5).bvid);
        gates[2].complete();
        expect(await started[3].future.timeout(timeout), item(4).bvid);
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete();
        }
        await complete.future.timeout(timeout);
        expect(calls, 5);
        expect(peak, 2);
        expect(Screening.hasPendingReviews, isFalse);
        expect(Screening.lastError, isNull);
      } finally {
        Screening.changes.removeListener(listen);
        await Screening.save({'ai': false});
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete();
        }
      }
    },
  );

  test('failed reviews keep cards and retry only uncached videos', () async {
    Evidence.debugProfileLoaders = const EvidenceProfileLoaders();
    Evidence.httpClientAdapter = _Offline();
    addTearDown(Evidence.resetForTesting);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    server.listen((request) async {
      await request.drain<void>();
      if (++calls == 1) {
        request.response.statusCode = 503;
      } else {
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '{"quality":5,"interest":5,"reason":"test"}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    await Screening.save({
      'base': 'http://127.0.0.1:${server.port}',
      'ai': true,
      'autoSync': false,
      'model': 'test',
    });
    final feed = [item(7)];
    Future<void> evaluate() async {
      final changed = Completer<void>();
      void listen() {
        if (!changed.isCompleted) changed.complete();
      }

      Screening.changes.addListener(listen);
      try {
        Screening.apply(feed);
        await changed.future.timeout(const Duration(seconds: 5));
      } finally {
        Screening.changes.removeListener(listen);
      }
    }

    await evaluate();
    expect(Screening.lastError, contains('503'));
    Screening.apply(feed, enqueue: false);
    expect(feed, hasLength(1));
    await evaluate();
    expect(Screening.lastError, isNull);
    Screening.apply(feed);
    expect(feed, isEmpty);
    expect(calls, 2);

    await server.close(force: true);
    feed.addAll([item(8), item(9), item(6)]);
    await evaluate();
    expect(Screening.lastError, contains('连接失败'));
    Screening.apply(feed, enqueue: false);
    expect(feed, hasLength(3));
  });

  test('sync invalidates the active feed only when rules change', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? remote;
    server.listen((request) async {
      if (request.method == 'PUT') {
        remote = await utf8.decoder.bind(request).join();
      } else if (remote == null) {
        request.response.statusCode = 404;
      } else {
        request.response.headers.set('etag', '"v1"');
        request.response.write(remote);
      }
      await request.response.close();
    });
    final cloud = {
      'provider': 'webdav',
      'url': 'http://127.0.0.1:${server.port}',
      'token': 'test',
    };
    await Screening.save({...cloud, 'ai': false, 'prompt': 'new rules'});
    await Screening.backup();
    await GStorage.localCache.clear();
    await Screening.save(cloud);
    final before = Screening.revision;
    await Screening.sync();
    expect(Screening.config['prompt'], 'new rules');
    expect(Screening.revision, before + 1);
    await Screening.sync();
    expect(Screening.revision, before + 1);
  });
}
