import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/media3');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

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

  for (final failure in ['rejected', 'exception']) {
    test('failed dub switch keeps last track on reload and allows retry: $failure', () async {
      final opens = <Map>[];
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'open') opens.add(call.arguments as Map);
        if (call.method == 'selectAudioTrack') {
          if (call.arguments['index'] == 2 && ++attempts == 1) {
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
