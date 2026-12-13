import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/media3');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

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
      var failures = 0;
      native.stream.error.listen((_) {
        failures++;
      });
      await native.start({'video': 'test', 'sourceFps': 59.937});
      Future<void> event(String name, int id, {double fps = -1, bool ended = false}) async {
        final call = MethodCall(name, {
          'id': id,
          'position': 4500,
          'duration': 9000,
          'buffer': 8000,
          'playing': true,
          'ended': ended,
          'buffering': false,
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
      await event('state', native.id, fps: 30);
      expect(native.frameRate, 30);
      final completions = <bool>[];
      final subscription = native.stream.completed.listen(completions.add);
      await event('state', native.id, ended: true);
      await event('state', native.id, ended: true);
      await event('state', native.id);
      await Future<void>.delayed(Duration.zero);
      expect(completions, [true, false]);
      await subscription.cancel();
      await native.start({'video': 'another'});
      expect(native.audioOutput, isNull);
      await event('state', native.id);
      expect(native.frameRate, isNull);
      await native.send('seek', 2000);
      await event('failed', native.id - 1);
      await Future<void>.delayed(Duration.zero);
      expect(failures, 0);
      await event('failed', native.id);
      await Future<void>.delayed(Duration.zero);
      expect(failures, 1);
      await native.dispose();
      await native.send('play');
      expect(commands.map((command) => command.method), [
        'open',
        'open',
        'seek',
        'release',
      ]);
    },
  );
}
