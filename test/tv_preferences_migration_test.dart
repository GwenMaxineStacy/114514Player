import 'dart:io';

import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/pages/setting/pages/tv_diagnostics.dart';
import 'package:PiliPlus/pages/setting/view.dart';
import 'package:PiliPlus/pages/setting/widgets/normal_item.dart';
import 'package:PiliPlus/pages/settings_search/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/path_utils.dart' show downloadPath;
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:dio/dio.dart' show InterceptorsWrapper, Response;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetNavigation;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_device_orientation/native_device_orientation.dart';

class _OrientationProbe extends NativeDeviceOrientationPlatform {
  int requests = 0;
  int subscriptions = 0;

  @override
  Stream<OrientationParams> onOrientationChanged({
    int? angleDegrees,
    bool checkIsAutoRotate = true,
  }) {
    requests++;
    return Stream.multi((controller) {
      subscriptions++;
      controller.close();
    });
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}
}

// Keep historical on-disk keys and enum indices independent of current constants.
const oldSettings = {
  'appRcmd': false,
  'recommendCardWidth': 235.0,
  'autoPlayEnable': false,
  'enableAutoExit': true,
  'playerVolume': 85,
  'fastForBackwardDuration': 0,
  'preferCodecs': ['HEVC', 'AVC'],
  'tvResolutionCodecs': {'1080': 'HEVC', '720': 'AVC'},
  'horizontalScreen': false,
  'useSideBar': false,
  'autoPiP': true,
  'continuePlayInBackground': true,
  'mineTabs': [0],
};
const oldVideo = {
  'playRepeat': 3,
  'longPressSpeedDefault': 3,
  'playSpeedDefault': 1.25,
  'speedsList': [2, 1.25, 2.0, 0, -1],
};

Future<Box<dynamic>> reopen(String name, Map<String, Object> data) async {
  final box = await Hive.openBox(name);
  await box.putAll(data);
  await box.close();
  return Hive.openBox(name);
}

List<String> endActions() => [
  for (final queue in TvQueue.values)
    queue
        .resolve(
          GStorage.video.get(queue.key),
          Pref.playRepeat,
          Pref.autoExitFullscreen,
        )
        .name,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previousTv = isTelevision;
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_prefs_');
    Hive.init(directory.path);
    GStorage.setting = await reopen('setting', oldSettings);
    GStorage.video = await reopen('video', oldVideo);
    isTelevision = true;
  });
  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  // Pref caches both boxes. Restore their contents for shuffled test runs.
  tearDown(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
    await GStorage.setting.putAll(oldSettings);
    await GStorage.video.putAll(oldVideo);
  });

  test(
    '467 legacy reads preserve both boxes and mask mobile choices',
    () async {
      for (var pass = 0; pass < 2; pass++) {
        expect(Pref.autoPlayEnable, isFalse);
        expect(Pref.autoExitFullscreen, isTrue);
        expect(endActions(), ['loop', 'loop', 'replay']);
        expect(Pref.playerVolume, 85.0);
        expect(Pref.longPressSpeedDefault, 3);
        expect(Pref.playSpeedDefault, 1.25);
        expect(Pref.speedList, [2.0, 1.25]);
        expect(Pref.fastForBackwardDuration, 10);
        expect(Pref.mineTabs, {MineTabType.values.first});
        expect(Pref.preferCodecs.map((codec) => codec.name), ['HEVC', 'AVC']);
        expect(Pref.horizontalScreen, isTrue);
        expect(Pref.useSideBar, isTrue);
        expect(Pref.autoPiP, isFalse);
        expect(Pref.continuePlayInBackground, isFalse);
        expect(GStorage.setting.toMap(), oldSettings);
        expect(GStorage.video.toMap(), oldVideo);
      }
      await GStorage.setting.put('showMobileFeatures', true);
      expect(Pref.autoPiP, isTrue);
      expect(Pref.continuePlayInBackground, isTrue);
      expect(Pref.horizontalScreen, isTrue);
      expect(Pref.useSideBar, isTrue);
    },
  );

  test('466 empty TV boxes use playback, layout and sound defaults', () async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
    expect(Pref.tvFeedColumns, 4);
    expect(Pref.recommendCardWidth, 300);
    expect(Pref.rcmdSource, RcmdSource.app);
    expect(Pref.mineTabs, MineTabType.values.toSet());
    expect(Pref.horizontalScreen, isTrue);
    expect(Pref.fullScreenMode.name, 'horizontal');
    expect(Pref.useSideBar, isTrue);
    expect(Pref.btmProgressBehavior.name, 'onlyHideFullScreen');
    expect(Pref.showMobileFeatures, isFalse);
    expect(Pref.autoPiP, isFalse);
    expect(Pref.continuePlayInBackground, isFalse);
    expect(Pref.enableBackgroundPlay, isTrue);
    expect(Pref.autoPlayEnable, isTrue);
    expect(Pref.autoExitFullscreen, isFalse);
    expect(endActions(), ['stay', 'stay', 'stay']);
    expect(Pref.fastForBackwardDuration, 10);
    expect(Pref.playSpeedDefault, 1);
    expect(Pref.longPressSpeedDefault, 2);
    expect(Pref.playerVolume, 50);
    expect(Pref.audioNormalization, '1');
    expect(Pref.fallbackNormalization, '1');
    expect(Pref.tvPassthrough, isFalse);
    expect(Pref.tvPreferSurround, isTrue);
    expect(Pref.tvMultichannelDb, 0);
    expect(Pref.tvEnableHdr, isTrue);
    expect(Pref.tvSmartMask, isTrue);
    expect(Pref.preferCodecs.map((codec) => codec.name), [
      'AVC',
      'HEVC',
      'AV1',
    ]);
    expect(Pref.tvResolutionCodecs, isEmpty);
    expect(Pref.enableSponsorBlock, isTrue);
    expect(Pref.enableOnlineTotal, isTrue);
    expect(Pref.enableCommAntifraud, isTrue);
    expect(Pref.antiGoodsDyn, isTrue);
    expect(Pref.antiGoodsReply, isTrue);
    expect(GStorage.setting.isEmpty, isTrue);
    expect(GStorage.video.isEmpty, isTrue);
  });

  group('418 rotation', () {
    final offline = InterceptorsWrapper(
      onRequest: (options, handler) {
        expect(options.path, endsWith('/x/frontend/finger/spi'));
        handler.resolve(Response(requestOptions: options, data: {'code': -1}));
      },
    );
    setUpAll(() async {
      downloadPath = directory.path;
      GStorage.localCache = await Hive.openBox('localCache');
      GStorage.reply = null;
      await Accounts.init();
      Request();
      Request.dio.interceptors.insert(0, offline);
    });
    tearDownAll(() => Request.dio.interceptors.remove(offline));

    testWidgets('diagnostics search returns to the selected TV category', (
      tester,
    ) async {
      const channel = MethodChannel('piliplus/tv_diagnostics');
      var calls = 0;
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          channel,
          (_) async => {'model': 'TV ${++calls}'},
        );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Get.key,
          home: const SettingPage(),
          routes: {'/settingsSearch': (_) => const SettingsSearchPage()},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('搜索设置'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'diagnostics');
      await tester.pumpAndSettle();
      final tab = find.text('设备诊断');
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSearchPage), findsNothing);
      expect(
        tester.getRect(find.byType(TvDiagnostics)).left,
        greaterThan(tester.getRect(tab).right),
      );
      expect(Focus.of(tester.element(tab)).hasPrimaryFocus, isTrue);
      expect(find.text('TV 1'), findsOneWidget);
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowLeft,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(find.text('TV 2'), findsOneWidget);
      expect(Focus.of(tester.element(tab)).hasPrimaryFocus, isTrue);
      await tester.tap(find.text('播放器设置'));
      await tester.pumpAndSettle();
      expect(find.byType(TvDiagnostics), findsNothing);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.text('TV 3'), findsOneWidget);
    });

    for (final legacy in [false, true]) {
      final scenario = legacy ? 'saved gravity with mobile options' : 'fresh';
      group(scenario, () {
        setUp(() async {
          await GStorage.setting.clear();
          await GStorage.video.clear();
          await GStorage.setting.putAll({
            'autoPlayEnable': false,
            'preInitPlayer': true,
          });
          if (legacy) {
            await GStorage.setting.putAll({
              'showMobileFeatures': true,
              'fullScreenMode': FullScreenMode.gravity.index,
            });
          }
          expect(Pref.showMobileFeatures, legacy);
          expect(Pref.fullScreenMode, FullScreenMode.horizontal);
        });

        testWidgets('TV hides excluded entries in category and search', (
          tester,
        ) async {
          const hidden = [
            '默认全屏方向',
            '倾斜角度阈值',
            '自动播放',
            '提前初始化播放器',
            '遥控器指针',
            '显示手机专用设置',
            '显示隐藏功能',
            'autoplay',
          ];
          final titles = SettingType.playSetting.settings.map((s) => s.title);
          expect(titles, contains('倍速设置'));
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: Get.key,
              home: const SettingsSearchPage(),
            ),
          );
          for (final title in hidden) {
            expect(titles, isNot(contains(title)));
            for (final query in ['倍速设置', title]) {
              await tester.enterText(find.byType(TextField), query);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
              await tester.pumpAndSettle();
              expect(
                find.widgetWithText(NormalItem, '倍速设置'),
                query == title ? findsNothing : findsOneWidget,
              );
              expect(find.widgetWithText(NormalItem, title), findsNothing);
              expect(find.byType(HttpError), findsNothing, reason: query);
              expect(
                find.text('未找到匹配的设置'),
                query == title ? findsOneWidget : findsNothing,
                reason: query,
              );
            }
          }
          expect(Pref.autoPlayEnable, isFalse);
          expect(Pref.preInitPlayer, isTrue);
          expect(Pref.showMobileFeatures, legacy);
        });
      });
    }

    test('TV player skips orientation stream registration', () async {
      await GStorage.setting.clear();
      await GStorage.video.clear();
      final original = NativeDeviceOrientationPlatform.instance;
      final probe = _OrientationProbe();
      NativeDeviceOrientationPlatform.instance = probe;
      addTearDown(() => NativeDeviceOrientationPlatform.instance = original);
      final player = PlPlayerController.getInstance();
      expect(player.mode, FullScreenMode.horizontal);
      print(
        'TV mobile=${PlatformUtils.isMobile} requests=${probe.requests} '
        'subscriptions=${probe.subscriptions}',
      );
      expect(probe.requests, 0);
      expect(probe.subscriptions, 0);
    });
  });

  test('467 feed width and source fall back independently', () async {
    final settings = GStorage.setting;
    expect(Pref.tvFeedColumns, 0);
    expect(Pref.recommendCardWidth, 235);
    expect(Pref.rcmdSource, RcmdSource.web);
    expect(settings.toMap(), oldSettings);
    await settings.putAll({'tvFeedColumns': 6, 'rcmdSource': 2});
    expect(Pref.tvFeedColumns, 6);
    expect(Pref.rcmdSource, RcmdSource.desktop);
    await settings.putAll({'tvFeedColumns': 7, 'rcmdSource': -1});
    expect(Pref.tvFeedColumns, 0);
    expect(Pref.rcmdSource, RcmdSource.web);
    await settings.put('appRcmd', true);
    expect(Pref.rcmdSource, RcmdSource.app);
    await settings.delete('recommendCardWidth');
    expect(Pref.tvFeedColumns, 4);
    await settings.put('tvFeedColumns', 0);
    expect(Pref.tvFeedColumns, 0);
  });

  test(
    '467 resolution keys expand and exact codec overrides stay local',
    () async {
      final old = Pref.tvResolutionCodecs;
      expect(old.length, 54);
      expect(GStorage.setting.toMap(), oldSettings);
      await GStorage.setting.put('tvResolutionCodecs', {
        '1080': 'HEVC',
        '720': 'AVC',
        '1080/60/hdr': 'AV1',
        '2160': 'invalid',
      });
      final updated = Pref.tvResolutionCodecs;
      const profile = (TvResolution.fullHd, 60, TvDynamicRange.hdr);
      expect(old[profile], VideoDecodeFormatType.HEVC);
      expect(updated, {...old, profile: VideoDecodeFormatType.AV1});
      for (final fps in tvFrameRates) {
        for (final range in TvDynamicRange.values) {
          expect(old[(TvResolution.hd, fps, range)], VideoDecodeFormatType.AVC);
          expect(
            old[(TvResolution.fullHd, fps, range)],
            VideoDecodeFormatType.HEVC,
          );
        }
      }
    },
  );

  test(
    '467 all old repeat indices resolve for each queue and exit flag',
    () async {
      for (final exit in [false, true]) {
        await GStorage.setting.put('enableAutoExit', exit);
        final pause = exit ? 'exit' : 'stay';
        final expected = [
          [pause, pause, pause],
          ['next', 'next', pause],
          ['replay', 'replay', 'replay'],
          ['loop', 'loop', 'replay'],
          ['continueRelated', 'continueRelated', 'recommend'],
        ];
        for (final (index, actions) in expected.indexed) {
          await GStorage.video.put('playRepeat', index);
          expect(endActions(), actions, reason: 'index=$index exit=$exit');
        }
      }
      await GStorage.video.putAll({
        'tvEndAction.parts': 'stay',
        'tvEndAction.playlist': 'exit',
        'tvEndAction.related': 'loop',
      });
      expect(endActions(), ['stay', 'exit', 'recommend']);
      expect(GStorage.video.get('playRepeat'), 4);
    },
  );

  test('467 mixed codec names keep known entries in saved order', () async {
    final settings = GStorage.setting;
    final saved = {
      'preferCodecs': ['future', 'HEVC', null, 'DVH1', 3, 'AVC'],
      'preferCodecsCellular': [false, 'AV1', 'removed', 'HEVC'],
    };
    await settings.putAll(saved);
    expect(Pref.preferCodecs.map((c) => c.name), ['HEVC', 'DVH1', 'AVC']);
    expect(Pref.preferCodecsCellular.map((c) => c.name), ['AV1', 'HEVC']);
    for (final entry in saved.entries) {
      expect(settings.get(entry.key), entry.value);
    }
  });

  test('467 unknown codecs use network and platform fallbacks', () async {
    final settings = GStorage.setting;
    addTearDown(() => isTelevision = true);
    await settings.put('preferCodecsCellular', ['unknown']);
    expect(Pref.preferCodecsCellular.map((c) => c.name), ['HEVC', 'AVC']);
    await settings.put('preferCodecs', ['unknown', 1]);
    expect(Pref.preferCodecs, tvCodecOrder);
    expect(Pref.preferCodecsCellular, tvCodecOrder);
    isTelevision = false;
    expect(Pref.preferCodecs.map((c) => c.name), ['AVC', 'AV1']);
    expect(Pref.preferCodecsCellular, Pref.preferCodecs);
    expect(settings.get('preferCodecs'), ['unknown', 1]);
    expect(settings.get('preferCodecsCellular'), ['unknown']);
    await settings.put('preferCodecsCellular', []);
    expect(Pref.preferCodecsCellular, isEmpty);
    await settings.put('preferCodecs', []);
    expect(Pref.preferCodecs, isEmpty);
  });

  test(
    '467 invalid video repeat uses pause and respects queue choices',
    () async {
      await GStorage.video.put('tvEndAction.parts', 'loop');
      for (final raw in [-1, PlayRepeat.values.length, 999, '2', 1.5, false]) {
        await GStorage.video.put('playRepeat', raw);
        expect(Pref.playRepeat, PlayRepeat.pause);
        expect(endActions(), ['loop', 'exit', 'exit']);
        expect(GStorage.video.get('playRepeat'), raw);
      }
      await GStorage.setting.put('enableAutoExit', false);
      expect(endActions(), ['loop', 'stay', 'stay']);
    },
  );

  test('467 invalid audio repeat falls back to list order', () async {
    for (final raw in [PlayRepeat.values.length, -1, 999, '0', 1.5, true]) {
      await GStorage.setting.put('audioPlayMode', raw);
      expect(Pref.audioPlayMode, PlayRepeat.listOrder);
      expect(GStorage.setting.get('audioPlayMode'), raw);
    }
    for (final mode in PlayRepeat.values) {
      await GStorage.setting.put('audioPlayMode', mode.index);
      expect(Pref.audioPlayMode, mode);
    }
  });

  test(
    '467 invalid speeds and gain recover without rewriting values',
    () async {
      await GStorage.video.putAll({
        'longPressSpeedDefault': -1,
        'playSpeedDefault': 0,
      });
      expect(Pref.longPressSpeedDefault, 2);
      expect(Pref.playSpeedDefault, 1);
      for (final (raw, expected) in [(-7, -6), (25, 24), (8, 8), ('8', 0)]) {
        await GStorage.setting.put('tvMultichannelDb', raw);
        expect(Pref.tvMultichannelDb, expected);
        expect(GStorage.setting.get('tvMultichannelDb'), raw);
      }
      expect(GStorage.video.get('longPressSpeedDefault'), -1);
      expect(GStorage.video.get('playSpeedDefault'), 0);
    },
  );
}
