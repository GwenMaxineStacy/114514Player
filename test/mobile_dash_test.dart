import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/mobile_dash.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const video = 'https://a.test/video?sig=a%2bb';
  const audio = 'https://b.test/audio?sig=c%2Bd';
  final source = NetworkSource(
    videoSource: video,
    audioSource: audio,
    dashBackupUrls: const {
      video: [video, 'https://b.test/video'],
      audio: [audio],
    },
  );
  tearDown(() => messenger.setMockMethodCallHandler(MobileDash.channel, null));

  test(
    'a single audio URL shares the local video transport and timeout',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(MobileDash.channel, (call) async {
        calls.add(call);
        return call.method == 'open'
            ? {
                'video': 'http://127.0.0.1:8080/v',
                'audio': 'http://127.0.0.1:8080/a',
              }
            : null;
      });
      final session = MobileDash();
      final urls = await session.open(source);
      expect(urls.keys, containsAll(['video', 'audio']));
      expect(calls.single.arguments['tracks'], {
        video: ['https://b.test/video'],
        audio: <String>[],
      });
      session.updateBuffer(const Duration(milliseconds: 1700));
      session.updateBuffer(const Duration(milliseconds: 1800));
      await session.close();
      await session.close();
      session.updateBuffer(Duration.zero);
      expect(calls.map((call) => call.method), ['open', 'buffer', 'close']);
    },
  );

  test(
    'failed listener setup falls back without sending buffer events',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(MobileDash.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'open') throw PlatformException(code: 'unavailable');
        return null;
      });
      final session = MobileDash();
      expect(await session.open(source), isEmpty);
      session.updateBuffer(const Duration(seconds: 2));
      await session.close();
      expect(calls, ['open']);
    },
  );

  test('a late open cannot revive a closed playback session', () async {
    final reply = Completer<Map<String, String>>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(MobileDash.channel, (call) async {
      calls.add(call.method);
      if (call.method == 'open') return reply.future;
      return null;
    });
    final session = MobileDash();
    final opening = session.open(source);
    await session.close();
    reply.complete({'video': 'http://127.0.0.1:8080/v'});
    expect(await opening, isEmpty);
    session.updateBuffer(Duration.zero);
    expect(calls, ['open', 'close']);
  });
}
