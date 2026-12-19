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
    GStorage.localCache = await Hive.openBox('feed');
    await Screening.community.setEnabled(false);
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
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

  test('changing service destinations invalidates old credentials', () async {
    await Screening.save({'token': 'cloud', 'key': 'model', 'autoSync': true});
    await Screening.save({'provider': 'webdav', 'base': 'https://example.org'});
    expect(Screening.config['key'], isEmpty);
    expect(Screening.config['token'], isEmpty);
    expect(Screening.config['autoSync'], isFalse);
  });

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
        request.response.write(jsonEncode({
          'choices': [
            {
              'message': {'content': '{"quality":5,"interest":5,"reason":"test"}'},
            },
          ],
        }));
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
}
