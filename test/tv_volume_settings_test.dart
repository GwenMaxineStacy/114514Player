import 'dart:io';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart' show AudioItem, Volume;
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/recommend_settings.dart';
import 'package:PiliPlus/pages/setting/pages/play_speed_set.dart';
import 'package:PiliPlus/pages/setting/view.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _PlaybackAudio with AudioNormalizationMixin {}

Future<void> _openSettings(WidgetTester tester) async {
  final settings = playSettings;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          navigationMode: NavigationMode.directional,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          children: [for (final item in settings.take(5)) item.widget],
        ),
      ),
    ),
  );
  Focus.of(tester.element(find.text('整体音量'))).requestFocus();
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  LiveTestWidgetsFlutterBinding().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  late Directory directory;
  final previousTv = isTelevision;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_volume_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    await Accounts.init();
  });

  setUp(() async {
    isTelevision = true;
    await GStorage.setting.clear();
    await GStorage.video.clear();
    await GStorage.localCache.clear();
    await GStorage.setting.put(SettingBoxKey.horizontalScreen, true);
  });

  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'TV feed uses four columns and preserves legacy width settings',
    () async {
      expect(Pref.tvFeedColumns, 4);
      expect(recommendSettings.first.title, '视频信息流列数');
      await GStorage.setting.put(SettingBoxKey.recommendCardWidth, 235.0);
      expect(Pref.tvFeedColumns, 0);
      await GStorage.setting.put(SettingBoxKey.tvFeedColumns, 5);
      expect(Pref.tvFeedColumns, 5);
      isTelevision = false;
      expect(recommendSettings.first.title, '首页推荐来源');
    },
  );

  testWidgets('changing columns relayouts the same width immediately', (
    tester,
  ) async {
    for (final columns in [4, 6, 2, 0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: GridView.builder(
            gridDelegate: SliverGridDelegateWithExtentAndRatio(
              maxCrossAxisExtent: 300,
              columns: columns,
              crossAxisSpacing: 12,
            ),
            itemCount: 12,
            itemBuilder: (_, index) => Text('card $index'),
          ),
        ),
      );
      final count = columns == 0 ? 3 : columns;
      final first = tester.getTopLeft(find.text('card 0'));
      expect(tester.getTopLeft(find.text('card ${count - 1}')).dy, first.dy);
      expect(
        tester.getTopLeft(find.text('card $count')).dy,
        greaterThan(first.dy),
      );
    }
  });

  test('autoplay defaults to TV and respects saved choices', () async {
    expect(Pref.autoPlayEnable, isTrue);
    isTelevision = false;
    expect(Pref.autoPlayEnable, isFalse);
    isTelevision = true;
    await GStorage.setting.put(SettingBoxKey.autoPlayEnable, false);
    expect(Pref.autoPlayEnable, isFalse);
  });

  test(
    'fresh TV prefers surround then Hi-Res after preference change',
    () async {
      final tracks = [
        for (final id in [30251, 30255])
          AudioItem.fromJson({'id': id, 'baseUrl': 'https://audio.test/$id'}),
      ];
      int selected() => TvQualitySession()
          .selectAudio(tracks, preferDolby: Pref.tvPreferSurround)!
          .id;
      expect(Pref.tvMultichannelDb, 0);
      expect(Pref.tvPassthrough, isFalse);
      expect(selected(), 30255);
      await GStorage.setting.put(SettingBoxKey.tvPreferSurround, false);
      expect(selected(), 30251);
    },
  );

  test('TV sound controls replace the old entries only in TV mode', () {
    final titles = playSettings.map((item) => item.title);
    expect(titles.take(3), ['整体音量', '响度均衡', '多声道补偿']);
    expect(titles.where((title) => title?.contains('音量') ?? false), ['整体音量']);
    isTelevision = false;
    final original = playSettings.map((item) => item.title);
    expect(original, containsAll(['播放器音量', '音量均衡']));
    expect(original, isNot(contains('整体音量')));
    expect(original, isNot(contains('多声道补偿')));
  });

  testWidgets('remote saves integer compensation and back discards edits', (
    tester,
  ) async {
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final entry = Focus.of(tester.element(find.text('多声道补偿')));
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('0 dB'), findsOneWidget);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect((slider.min, slider.max, slider.divisions), (-6.0, 24.0, 30));
    expect(find.textContaining('所有声道等比例'), findsOneWidget);
    expect(find.textContaining('手动补偿最高 +24 dB'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('+1 dB'), findsOneWidget);
    expect(Pref.tvMultichannelDb, 0);
    await _press(tester, LogicalKeyboardKey.select);
    expect(entry.hasFocus, isTrue);
    expect(GStorage.setting.get(SettingBoxKey.tvMultichannelDb), isA<int>());
    expect(Pref.tvMultichannelDb, 1);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('-1 dB'), findsOneWidget);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.goBack,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await tester.pumpAndSettle();
    expect(Pref.tvMultichannelDb, 1);
    expect(entry.hasFocus, isTrue);
  });

  test(
    'Media3 applies global volume, measured gain and fallback per source',
    () async {
      const channel = MethodChannel('piliplus/media3');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final commands = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final player = TvMedia3();
      addTearDown(player.dispose);
      final audio = _PlaybackAudio();
      await audio.setVolumeCapped(player, 0.5);
      const measured = {
        'measured_i': -23,
        'measured_tp': -8,
        'measured_lra': 12,
        'measured_threshold': -33,
      };
      audio.audioFilterExtras(Volume.fromJson(measured));
      await player.start({'video': 'test'});
      expect(commands.single.method, 'open');
      expect(commands.single.arguments['multichannelDb'], 0);
      for (final (stored, expected) in [
        (9, 9),
        (15, 15),
        (25, 24),
        (-9, -6),
        ('bad', 0),
        (3, 3),
      ]) {
        final count = commands.length;
        await GStorage.setting.put(SettingBoxKey.tvMultichannelDb, stored);
        await Future<void>.delayed(Duration.zero);
        expect(commands, hasLength(count + 1));
        expect(commands.last.method, 'volume');
        expect(commands.last.arguments['multichannelDb'], expected);
        expect(commands.last.arguments['value'], 0.125);
      }
      // The PCM processor receives a fixed +5 dB correction separately from master volume.
      expect(
        commands.first.arguments['measuredGain'],
        closeTo(1.77828, 0.00001),
      );
      expect(
        commands.last.arguments['measuredGain'],
        closeTo(1.77828, 0.00001),
      );
      audio.audioFilterExtras(null);
      expect(commands.last.arguments['measuredGain'], isNull);
      audio.audioFilterExtras(Volume.fromJson(measured));
      expect(commands.first.arguments['volume'], 0.125);
      expect(commands.last.arguments['leveling'], isTrue);
      await GStorage.setting.put(SettingBoxKey.audioNormalization, '2');
      await Future<void>.delayed(Duration.zero);
      // Static mode targets -16 LUFS, capped at +6 dB by the true peak.
      expect(commands.last.arguments['value'], closeTo(0.249408, 0.00001));
      expect(commands.last.arguments['leveling'], isFalse);

      audio.audioFilterExtras(
        Volume.fromJson({...measured, 'measured_tp': -1}),
      );
      expect(commands.last.method, 'volume');
      // The true peak constrains gain to -1 dB to preserve 2 dB of headroom.
      expect(commands.last.arguments['value'], closeTo(0.111406, 0.00001));
      expect(commands.last.arguments['leveling'], isFalse);
      audio.audioFilterExtras(
        Volume.fromJson({...measured, 'measured_i': double.nan}),
      );
      expect(commands.last.arguments['value'], 0.125);
      expect(commands.last.arguments['leveling'], isTrue);
      audio.audioFilterExtras(null);
      await player.start({'video': 'next'});
      expect(commands.last.arguments['multichannelDb'], 3);
      expect(commands.last.arguments['leveling'], isTrue);
      expect(commands.last.arguments['volume'], 0.125);

      await GStorage.setting.put(SettingBoxKey.audioNormalization, '0');
      await Future<void>.delayed(Duration.zero);
      expect(commands.last.method, 'volume');
      expect(commands.last.arguments['leveling'], isFalse);
      await GStorage.setting.put(SettingBoxKey.playerVolume, 0.0);
      await Future<void>.delayed(Duration.zero);
      expect(commands.last.arguments['value'], 0);
      for (final command in commands) {
        expect(command.arguments['multichannelDb'], isA<int>());
      }
      expect(commands.last.arguments['multichannelDb'], 3);
    },
  );

  testWidgets(
    'Chinese settings retain order and focus after switching languages',
    (tester) async {
      addTearDown(() => AppLanguage.restore(null));
      Future<void> switchTo(String code) async {
        AppLanguage.restore(code);
        await GStorage.setting.put(
          SettingBoxKey.showMobileFeatures,
          code == 'en',
        );
        await tester.pumpWidget(
          MaterialApp(
            locale: AppLanguage.current.locale,
            supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const SettingPage(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('WebDAV', skipOffstage: false),
          findsNothing,
        );
      }

      await switchTo('zh');
      final original = tester.getRect(find.text('播放器设置'));
      final volume = tester.getRect(find.text('整体音量'));
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(
        Focus.of(tester.element(find.text('搜索设置'))).hasPrimaryFocus,
        isTrue,
      );
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await switchTo('en');
      expect(find.text('Master volume'), findsOneWidget);
      expect(find.text('整体音量'), findsNothing);
      await switchTo('zh');
      expect(tester.getRect(find.text('播放器设置')), original);
      expect(tester.getRect(find.text('整体音量')), volume);
      expect(
        Focus.of(tester.element(find.text('播放器设置'))).hasPrimaryFocus,
        isTrue,
      );
      expect(find.text('Master volume'), findsNothing);
    },
  );

  testWidgets(
    'TV settings return to the active category and skip inner switches',
    (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: SettingPage()));
      await tester.pumpAndSettle();
      bool focused(String title) =>
          Focus.of(tester.element(find.text(title))).hasPrimaryFocus;
      expect(focused('播放器设置'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused('整体音量'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused('多声道补偿'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused('HDR 与杜比视界'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused('播放器设置'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused('弹幕开关'), isTrue);
      final original = Pref.enableShowDanmaku;
      await _press(tester, LogicalKeyboardKey.select);
      expect(Pref.enableShowDanmaku, !original);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused('弹幕设置'), isTrue);
    },
  );

  testWidgets(
    'TV seek interval recovers from zero and preserves custom steps',
    (
      tester,
    ) async {
      await GStorage.setting.put(SettingBoxKey.fastForBackwardDuration, 0);
      expect(Pref.fastForBackwardDuration, 10);
      await GStorage.setting.put(SettingBoxKey.fastForBackwardDuration, 12);
      final entry = playSettings.singleWhere((item) => item.title == '左右键快进快退');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: entry.widget)));
      Focus.of(tester.element(find.text('左右键快进快退'))).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      expect(find.text('12 秒'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(Pref.fastForBackwardDuration, 12);
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(Pref.fastForBackwardDuration, 15);
    },
  );

  test('TV hold speed defaults to 2 and honors saved speeds', () async {
    expect(Pref.longPressSpeedDefault, 2);
    isTelevision = false;
    expect(Pref.longPressSpeedDefault, 3);
    isTelevision = true;
    for (final speed in [3, 2.5]) {
      await GStorage.video.put(VideoBoxKey.longPressSpeedDefault, speed);
      expect(Pref.longPressSpeedDefault, speed);
    }
  });

  testWidgets(
    'remote edits hold speed independently and backs out of playback speed',
    (
      tester,
    ) async {
      await GStorage.video.putAll({
        VideoBoxKey.speedsList: [0, 1, 1.5, 2, 2, 3],
        VideoBoxKey.playSpeedDefault: 0,
        VideoBoxKey.longPressSpeedDefault: 2.5,
      });
      expect(Pref.speedList, [1, 1.5, 2, 3]);
      expect(Pref.playSpeedDefault, 1);
      await tester.pumpWidget(const MaterialApp(home: PlaySpeedPage()));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      expect(find.text('2.5×'), findsOneWidget);
      expect(find.byType(SimpleDialog), findsNothing);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      await _press(tester, LogicalKeyboardKey.select);
      expect(Pref.longPressSpeedDefault, 2);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(Pref.playSpeedDefault, 1);
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(Pref.playSpeedDefault, 1.5);
      expect(Pref.longPressSpeedDefault, 2);
    },
  );

  testWidgets('remote saves individual frame rates and cancels without edits', (
    tester,
  ) async {
    await _openSettings(tester);
    final entry = Focus.of(tester.element(find.text('分辨率与编码')))..requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('4K'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('HDR'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.select);
    expect(entry.hasFocus, isTrue);
    const saved = {
      (TvResolution.uhd4k, 60, TvDynamicRange.hdr): VideoDecodeFormatType.HEVC,
      (TvResolution.uhd4k, 30, TvDynamicRange.hdr): VideoDecodeFormatType.AV1,
    };
    expect(Pref.tvResolutionCodecs, saved);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('1440P'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Pref.tvResolutionCodecs, saved);
    expect(entry.hasFocus, isTrue);
  });

  testWidgets('confirm saves both preferences to disk and restores focus', (
    tester,
  ) async {
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('50%'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('45%'), findsOneWidget);
    expect(GStorage.setting.containsKey(SettingBoxKey.playerVolume), isFalse);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.select);
    expect(Pref.playerVolume, 45.0);
    expect(Pref.audioNormalization, '0');

    await GStorage.setting.flush();
    final bytes = await File(GStorage.setting.path!).readAsBytes();
    final restored = await Hive.openBox('restored', bytes: bytes);
    expect(restored.get('playerVolume'), 45.0);
    expect(restored.get('audioNormalization'), '0');
    await tester.pumpAndSettle();
    expect(find.textContaining('45%'), findsOneWidget);
    expect(find.text('关闭 · 减少音量忽大忽小'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(find.text('45%'), findsOneWidget);
  });

  testWidgets('remote and system back discard edits including custom mode', (
    tester,
  ) async {
    const custom = 'dynaudnorm=g=7';
    await GStorage.setting.putAll({
      SettingBoxKey.playerVolume: 5,
      SettingBoxKey.audioNormalization: custom,
    });
    await _openSettings(tester);
    expect(find.textContaining('自定义'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('静音'), findsOneWidget);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.goBack,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(Pref.playerVolume, 5.0);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('自定义'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(Pref.audioNormalization, custom);
  });

  testWidgets('normalization presets save without changing the fallback', (
    tester,
  ) async {
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(Pref.audioNormalization, '2');
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.select);
    expect(Pref.audioNormalization, '1');
    expect(
      GStorage.setting.containsKey(SettingBoxKey.fallbackNormalization),
      isFalse,
    );
  });

  testWidgets('muted volume can be edited after leaving TV mode', (
    tester,
  ) async {
    await GStorage.setting.put(SettingBoxKey.playerVolume, 5.0);
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(Pref.playerVolume, 0.0);
    isTelevision = false;
    final item = playSettings.singleWhere((item) => item.title == '播放器音量');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: item.widget)));
    await tester.tap(find.text('播放器音量'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);
  });

  testWidgets('legacy boosted volume respects the upper bound', (tester) async {
    await GStorage.setting.put(SettingBoxKey.playerVolume, 295.0);
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('300%'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.numpadEnter);
    expect(Pref.playerVolume, 300.0);
  });
}
