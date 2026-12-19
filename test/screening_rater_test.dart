import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/screening/rater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const video = <String, dynamic>{
    'bvid': 'BVtest',
    'uid': 1,
    'author': 'test',
    'title': 'test',
    'category': 'science',
    'cover': '',
    'view': 100,
    'like': 10,
    'coin': 0,
    'favorite': 0,
    'reply': 0,
    'duration': 60,
    'pubdate': 1,
    'local': 50,
  };

  // Opt in explicitly. Only synthetic evidence may leave this test.
  if (const bool.fromEnvironment('test.magpie')) {
    test('Magpie rates the same unsubtitled clip for two profiles', () async {
      final rater = Rater({
        'base': 'http://127.0.0.1:3425/v1',
        'model': 'deepseek-v4.1-flash',
        'prompt': '依据用户兴趣评估匹配程度，分别给出质量和兴趣评分。',
      });
      final clip = {
        ...video,
        'title': '天文观测入门：用赤道仪追踪木星',
        'category': '天文科普',
      };
      final scores = <num>[];
      for (final topic in ['天文观测', '家常菜烹饪']) {
        final watch = Stopwatch()..start();
        final result = await rater.rate(clip, {}, {
          'interestTags': {topic: 100},
          'preferredKeywords': {topic: 100},
        });
        final interest = result['interest'] as num;
        final quality = result['quality'] as num;
        printOnFailure('$topic $result');
        // Report only synthetic scores and timings, never the raw response.
        stdout.writeln('$topic quality=$quality interest=$interest '
            'elapsedMs=${watch.elapsedMilliseconds}');
        scores.add(interest);
      }
      expect(scores.first, greaterThan(scores.last));
    }, timeout: const Timeout(Duration(minutes: 1)));
  }

  test('rate handles valid reviews, HTTP failure, malformed output and offline', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final rater = Rater({
      'base': 'http://127.0.0.1:${server.port}/v1',
      'model': 'test',
      'prompt': 'science',
    });
    var calls = 0;
    server.listen((request) async {
      expect(request.uri.path, '/v1/chat/completions');
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      expect(body['model'], 'test');
      switch (++calls) {
        case 1:
          request.response.write(jsonEncode({
            'choices': [
              {
                'message': {'content': '{"quality":95,"interest":90,"reason":"ok"}'},
              },
            ],
          }));
        case 2:
          request.response.statusCode = 503;
        default:
          request.response.write('invalid');
      }
      await request.response.close();
    });
    final result = await rater.rate(video, {}, {});
    expect(result['quality'], 95);
    await expectLater(rater.rate(video, {}, {}), throwsA(
      isA<RaterException>().having((error) => error.statusCode, 'status', 503),
    ));
    await expectLater(rater.rate(video, {}, {}), throwsFormatException);
    await server.close(force: true);
    await expectLater(rater.rate(video, {}, {}), throwsA(isA<SocketException>()));
  });

  test('an unresponsive service times out', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) => request.drain<void>());
    final rater = Rater({
      'base': 'http://127.0.0.1:${server.port}/v1',
      'model': 'test',
      'prompt': 'science',
      'timeoutMs': 200,
    });
    await expectLater(rater.rate(video, {}, {}), throwsA(isA<TimeoutException>()));
  });
}
