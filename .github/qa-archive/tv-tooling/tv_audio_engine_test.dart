import 'dart:io';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart';

class Engine with AudioNormalizationMixin {}

class RecordingPlayer extends Fake implements Player {
  @override
  final release = <Future<void> Function()>[];
  @override
  bool disposed = false;
  final properties = <String, String>{};
  int filterChanges = 0;

  @override
  void setProperty(String property, String value) {
    expect(disposed, isFalse);
    properties[property] = value;
    if (property == 'af') filterChanges++;
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    setProperty('volume', volume.toString());
  }

  double get volume => double.parse(properties['volume']!);
  String get filter => properties['af']!;

  @override
  Future<void> dispose() async {
    disposed = true;
    await Future.wait(release.map((callback) => callback()));
  }
}

void main() {
  late Directory temp;
  late RecordingPlayer player;
  late Engine engine;
  const dynamicFilter = 'lavfi=[dynaudnorm=g=5:f=250:r=0.9:p=0.5]';
  final measured = Volume.fromJson({
    'measured_i': -22, 'measured_lra': 6, 'measured_tp': -2,
    'measured_threshold': -33,
  });
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('tv-audio-hive-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });
  setUp(() async {
    isTelevision = true;
    await GStorage.setting.clear();
    engine = Engine();
    player = RecordingPlayer();
  });
  tearDown(() async {
    if (!player.disposed) await player.dispose();
    isTelevision = false;
  });
  Future<void> init() async {
    await engine.setVolumeCapped(player, Pref.playerVolume / 100);
  }
  Future<void> write(String key, Object value) async {
    await GStorage.setting.put(key, value);
    await Future<void>.delayed(Duration.zero);
  }
  test('TV defaults use mpv percent, with no writes or media extras', () async {
    await init();
    expect(Pref.playerVolume, 50);
    expect(Pref.audioNormalization, '1');
    expect(engine.enableAudioNormalization, isTrue);
    expect(player.volume, 50);
    expect(player.filter, dynamicFilter);
    expect(engine.audioFilterExtras(null), isNull);
    expect(engine.audioFilterExtras(measured, map: {'cache': 'no'}), {'cache': 'no'});
    expect(GStorage.setting.isEmpty, isTrue);
  });
  test('persistent integer mute and explicit off survive a fresh player', () async {
    await write(SettingBoxKey.playerVolume, 0);
    await write(SettingBoxKey.audioNormalization, '0');
    await init();
    expect(player.volume, 0);
    expect(player.filter, '');
    expect(engine.enableAudioNormalization, isFalse);
    await player.dispose();
    engine = Engine();
    player = RecordingPlayer();
    await init();
    expect(player.volume, 0);
    expect(player.filter, '');
  });
  test('live updates cover boosted settings, mutable normalization and clean release', () async {
    await init();
    await write(SettingBoxKey.playerVolume, 68.5);
    expect(player.volume, 68.5);
    expect(player.filterChanges, 1);
    await write(SettingBoxKey.playerVolume, 200);
    expect(player.volume, 100);
    expect(player.filter, '$dynamicFilter,alimiter=level_in=7.943:limit=1:level=0');
    await write(SettingBoxKey.audioNormalization, '0');
    expect(player.filter, 'alimiter=level_in=7.943:limit=1:level=0');
    await write(SettingBoxKey.playerVolume, 100);
    expect(player.filter, '');
    await write(SettingBoxKey.audioNormalization, '1');
    await write(SettingBoxKey.playerVolume, 50.0);
    expect(player.filter, dynamicFilter);
    expect(player.volume, 50);
    await init();
    expect(player.release, hasLength(1));
    await player.dispose();
    await write(SettingBoxKey.playerVolume, 80);
    expect(player.volume, 50);
  });
  test('switching measured, unmeasured and refreshed sources uses current fallback', () async {
    await write(SettingBoxKey.audioNormalization, '2');
    await init();
    engine.audioFilterExtras(measured);
    expect(player.filter, contains('measured_I=-22'));
    engine.audioFilterExtras(null);
    expect(player.filter, dynamicFilter);
    await write(SettingBoxKey.fallbackNormalization, '0');
    expect(player.filter, '');
    engine.audioFilterExtras(measured);
    expect(player.filter, contains('measured_I=-22'));
    await write(SettingBoxKey.audioNormalization, '0');
    expect(player.filter, '');
    await write(SettingBoxKey.audioNormalization, '2');
    engine.applyTvAudioSettings();
    expect(player.filter, contains('measured_I=-22'));
    await write(SettingBoxKey.audioNormalization, 'loudnorm=I=-16:linear=true');
    expect(player.filter, 'lavfi=[loudnorm=I=-16:linear=true]');
  });
  testWidgets('TV controller ignores interactive and interruption volume requests', (tester) async {
    final controller = (await tester.runAsync(() async => PlPlayerController.getInstance()))!;
    await controller.setVolumeCapped(player, 0.5);
    final original = controller.volume.value;
    expect(original, 0.5);
    await controller.setVolume(0.25);
    await PlPlayerController.setVolumeIfExists(0.3, showIndicator: false);
    expect(controller.volume.value, original);
    expect(controller.volumeIndicator.value, isFalse);
    expect(controller.enableScrollVolume, isFalse);
    expect(GStorage.setting.isEmpty, isTrue);
    await tester.runAsync(() => write(SettingBoxKey.playerVolume, 45));
    await tester.pump();
    expect(player.volume, 45);
    expect(controller.volume.value, 0.45);
  });
  test('non-TV defaults and legacy boost behavior', () async {
    isTelevision = false;
    expect(Pref.playerVolume, 100);
    expect(Pref.audioNormalization, '0');
    await engine.setVolumeCapped(player, 2);
    expect(player.filter, startsWith('alimiter='));
    await engine.setVolumeCapped(player, 0.5);
    expect(player.volume, 50);
    expect(player.filter, '');
    expect(player.release, isEmpty);
  });
  test('saved integer mute and explicit off survive reopening Hive', () async {
    await write(SettingBoxKey.playerVolume, 0);
    await write(SettingBoxKey.audioNormalization, '0');
    await GStorage.setting.close();
    final reopened = await Hive.openBox('setting');
    expect(reopened.get('playerVolume'), 0);
    expect(reopened.get('audioNormalization'), '0');
  });
}
