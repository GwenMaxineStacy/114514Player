import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_playback_info.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/media3');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('transparent video reports centered physical bounds without a picture', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1600, 1200);
    addTearDown(tester.view.reset);
    final bounds = <List>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'underlay' && call.arguments['bounds'] != null) {
        bounds.add(call.arguments['bounds'] as List);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = TvMedia3();
    addTearDown(player.dispose);
    await player.start({'video': 'https://cdn.test/v'});
    await tester.pumpWidget(
      TvMediaSurface(player, initialRatio: 16 / 9, transparentBackground: true),
    );
    expect(bounds.single, [0, 150, 1600, 1050, 0, 150, 1600, 1050]);
    tester.view.physicalSize = const Size(1920, 1080);
    await tester.pump();
    expect(bounds.last, [0, 0, 1920, 1080, 0, 0, 1920, 1080]);
  });

  testWidgets('TV DASH sends bitrate and refreshes CDN stats on state', (
    tester,
  ) async {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    isTelevision = true;
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    addTearDown(GStorage.setting.close);
    final opens = <Map>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') opens.add(call.arguments as Map);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = TvMedia3();
    addTearDown(player.dispose);
    const video = 'https://cdn.test/v';
    final mirrors = [
      for (var i = 1; i <= 8; i++) 'https://cdn$i.test/v?sign=a%2b$i',
    ];
    await player.start({
      'video': video,
      'videoBandwidth': 4500000,
      'dashBackupUrls': VideoUtils.tvDashBackups({
        video: [video, ...mirrors, mirrors.first],
      }, primaryVideo: video),
    });
    expect(opens.single['parallelCdn'], isTrue);
    expect(opens.single['dashBackupUrls'], {video: mirrors});
    expect(opens.single['videoBandwidth'], 4500000);
    await tester.pumpWidget(MaterialApp(home: TvPlaybackInfo(player: player)));
    const stats = '2 · 4.5 MB/s';

    Future<void> state(String? value) async {
      final call = MethodCall('state', {
        'id': player.id,
        'position': 0,
        'duration': 9000,
        'buffer': 0,
        'playing': false,
        'ended': false,
        'buffering': true,
        'width': 0,
        'height': 0,
        'cdnStats': ?value,
      });
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        (_) {},
      );
      await tester.pump();
    }

    await state(stats);
    expect(find.text(stats), findsOneWidget);
    await state(null);
    expect(find.text(stats), findsNothing);
    await state(stats);
    await GStorage.setting.put(SettingBoxKey.tvParallelCdn, false);
    await player.reload();
    expect(player.cdnStats, isNull);
    expect(opens.last['parallelCdn'], isFalse);
    expect(opens.last['videoBandwidth'], 4500000);
    await player.start({'video': 'local'});
    expect(opens.last['videoBandwidth'], 0);
  });

  test('audio resumes paused and live photos start immediately', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final audio = TvMedia3(audioOnly: true)..referer = 'https://example.org/';
    final photo = TvMedia3();
    await audio.openUrl('audio', startAt: const Duration(seconds: 4), play: false);
    await photo.openUrl('photo');
    expect(calls.map((call) => call.method), ['open', 'open', 'play']);
    expect(calls.first.arguments['position'], 4000);
    expect(calls.first.arguments['audioOnly'], isTrue);
    expect(calls.first.arguments['referer'], audio.referer);
    expect(calls[1].arguments['audioOnly'], isFalse);
    expect(calls.last.arguments['id'], photo.id);
    await audio.dispose();
    await photo.dispose();
  });

  for (final playing in [true, false]) {
    test('switching dubs keeps session and position, playing=$playing', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'selectAudioTrack') {
          if (call.arguments['index'] == 3) {
            throw PlatformException(code: 'unavailable');
          }
          return call.arguments['index'] < 2;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final native = TvMedia3();
      await native.start({
        'video': 'picture',
        'audio': 'original',
        'alternateAudio': ['english'],
      });
      native.state
        ..position = const Duration(seconds: 143)
        ..playing = playing;
      expect(await native.selectAudioTrack(1), isTrue);
      expect(await native.selectAudioTrack(2), isFalse);
      expect(await native.selectAudioTrack(3), isFalse);
      expect(native.state.position.inSeconds, 143);
      expect(native.state.playing, playing);
      expect(await native.selectAudioTrack(0), isTrue);
      expect(native.state.position.inSeconds, 143);
      expect(native.state.playing, playing);
      expect(calls.map((call) => call.method), [
        'open',
        'selectAudioTrack',
        'selectAudioTrack',
        'selectAudioTrack',
        'selectAudioTrack',
      ]);
      expect(calls.map((call) => call.arguments['id']), everyElement(native.id));
      await native.dispose();
    });
  }

  for (final failure in ['rejected', 'exception', 'missing plugin']) {
    test('failed dub switch keeps last track on reload and allows retry: $failure', () async {
      final opens = <Map>[];
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'open') opens.add(call.arguments as Map);
        if (call.method == 'selectAudioTrack') {
          if (call.arguments['index'] == 2 && ++attempts == 1) {
            if (failure == 'missing plugin') throw MissingPluginException();
            if (failure == 'exception') throw PlatformException(code: 'unavailable');
            return false;
          }
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final native = TvMedia3();
      addTearDown(native.dispose);
      await native.start({
        'video': 'picture',
        'audio': 'original',
        'alternateAudio': ['english', 'japanese'],
      });
      expect(await native.selectAudioTrack(1), isTrue);
      native.state.position = const Duration(milliseconds: 143250);
      expect(await native.selectAudioTrack(2), isFalse);
      expect(native.state.position.inMilliseconds, 143250);
      expect(opens, hasLength(1));
      await native.reload();
      expect(opens.last['audioIndex'], 1);
      expect(opens.last['position'], 143250);
      expect(await native.selectAudioTrack(2), isTrue);
      await native.reload();
      expect(opens.last['audioIndex'], 2);
      expect(attempts, 2);
    });
  }

  test('late dub success cannot change a reopened source', () async {
    final pending = Completer<bool>();
    final opens = <Map>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') opens.add(call.arguments as Map);
      if (call.method == 'selectAudioTrack') return pending.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final native = TvMedia3();
    addTearDown(native.dispose);
    const source = {
      'video': 'picture',
      'audio': 'original',
      'alternateAudio': ['english'],
    };
    await native.start(source);
    final previous = native.selectAudioTrack(1);
    await native.start(source);
    pending.complete(true);
    expect(await previous, isFalse);
    await native.reload();
    expect(opens.last['audioIndex'], isNull);
  });

  for (final playing in [true, false]) {
    test('dub rejection preserves latest progress and retry, playing=$playing', () async {
      final pending = Completer<bool>();
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'selectAudioTrack') {
          if (!pending.isCompleted) return pending.future;
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final native = TvMedia3();
      addTearDown(native.dispose);
      await native.start({
        'video': 'picture',
        'audio': 'original',
        'alternateAudio': ['english'],
      });
      const initial = 143250;
      final latest = playing ? initial + 527 : initial;
      native.state
        ..playing = playing
        ..position = const Duration(milliseconds: initial)
        ..rate = 1.25;
      final selection = native.selectAudioTrack(1);
      final update = MethodCall('state', {
        'id': native.id,
        'position': latest,
        'duration': 300000,
        'buffer': 158000,
        'playing': playing,
        'ended': false,
        'buffering': false,
        'width': 1920,
        'height': 1080,
      });
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(update),
        (_) {},
      );
      pending.complete(false);
      expect(await selection, isFalse);
      expect(native.state.position.inMilliseconds, latest);
      expect(native.state.playing, playing);
      expect(await native.selectAudioTrack(1), isTrue);
      expect(await native.selectAudioTrack(0), isTrue);
      expect(native.state.position.inMilliseconds, latest);
      expect(native.state.playing, playing);
      expect(native.state.rate, 1.25);
      expect(calls.map((call) => call.method), [
        'open',
        'selectAudioTrack',
        'selectAudioTrack',
        'selectAudioTrack',
      ]);
      expect(calls.skip(1).map((call) => call.arguments['index']), [1, 1, 0]);
    });
  }

  test(
    'Media3 playback state and errors only reach the current session',
    () async {
      final commands = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final native = TvMedia3();
      final failures = <String>[];
      native.stream.error.listen(failures.add);
      await native.start({'video': 'test', 'sourceFps': 59.937});
      Future<void> event(
        String name,
        int id, {
        double fps = -1,
        bool ended = false,
        bool missingFirstFrame = false,
        bool switchingAudio = false,
      }) async {
        final call = MethodCall(name, {
          'id': id,
          if (missingFirstFrame) 'missingFirstFrame': true,
          'position': 4500,
          'duration': 9000,
          'buffer': 8000,
          'playing': true,
          'ended': ended,
          'buffering': switchingAudio,
          'switchingAudio': switchingAudio,
          'width': 3840,
          'height': 2160,
          'frames': 270,
          'fps': fps,
          'drops': 1,
          'format': 'video/avc',
          'audioOutput': 'PCM',
        });
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(call),
          (_) {},
        );
      }

      await event('state', native.id - 1);
      expect(native.state.position, Duration.zero);
      final position = native.stream.position.first;
      await event('state', native.id);
      expect(await position, const Duration(milliseconds: 4500));
      expect(native.state.playing, isTrue);
      expect(native.state.duration.inSeconds, 9);
      expect(native.summary, contains('3840×2160'));
      expect(native.frameRate, 59.937);
      expect(native.audioOutput, 'PCM');
      expect(native.summary, contains('59.94 fps'));
      await event('state', native.id, switchingAudio: true);
      expect(native.switchingAudio, isTrue);
      await event('state', native.id - 1);
      expect(native.switchingAudio, isTrue);
      await event('state', native.id, fps: 30);
      expect(native.switchingAudio, isFalse);
      expect(native.frameRate, 30);
      final completions = <bool>[];
      final subscription = native.stream.completed.listen(completions.add);
      await event('state', native.id - 1, ended: true);
      await event('state', native.id);
      await Future<void>.delayed(Duration.zero);
      expect(completions, isEmpty);
      expect(native.state.completed, isFalse);
      await event('state', native.id, ended: true);
      await event('state', native.id, ended: true);
      await event('state', native.id);
      await Future<void>.delayed(Duration.zero);
      expect(completions, [true, false]);
      await event('state', native.id, ended: true);
      await native.seek(Duration.zero);
      await native.play();
      await Future<void>.delayed(Duration.zero);
      expect(completions, [true, false, true, false]);
      expect(native.state.position, Duration.zero);
      expect(native.state.completed, isFalse);
      await subscription.cancel();
      await native.start({'video': 'another'});
      expect(native.audioOutput, isNull);
      await event('state', native.id);
      expect(native.frameRate, isNull);
      await native.send('seek', 2000);
      await event('failed', native.id - 1);
      await Future<void>.delayed(Duration.zero);
      expect(failures, isEmpty);
      await event('failed', native.id);
      await event('failed', native.id, missingFirstFrame: true);
      await Future<void>.delayed(Duration.zero);
      expect(failures, ['Media3 播放失败', TvMedia3.firstFrameError]);
      await native.dispose();
      await native.send('play');
      expect(commands.map((command) => command.method), [
        'open',
        'seek',
        'play',
        'open',
        'seek',
        'release',
      ]);
    },
  );
}
