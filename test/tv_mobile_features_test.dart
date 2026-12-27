import 'dart:io';

import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/dm_settings.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/recommend_settings.dart';
import 'package:PiliPlus/pages/setting/models/style_settings.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final previousTv = isTelevision;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_mobile_features');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
  });
  setUp(() async {
    isTelevision = true;
    await GStorage.setting.clear();
    await GStorage.video.clear();
    await GStorage.localCache.clear();
  });
  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('TV filter defaults match the menu and respect saved choices', () async {
    void check(int views, int ratio, int seconds) {
      expect(Pref.minPlayForRcmd, views);
      expect(Pref.minLikeRatioForRecommend, ratio);
      expect(Pref.minDurationForRcmd, seconds);
      final options = recommendSettings;
      for (final entry in {
        '播放量过滤': '$views',
        '点赞率过滤': '$ratio%',
        '视频时长过滤': '${seconds}s',
      }.entries) {
        final option = options.singleWhere((item) => item.title == entry.key);
        expect(option.effectiveSubtitle, contains('「${entry.value}」'));
      }
    }

    check(1000, 4, 120);
    isTelevision = false;
    check(0, 0, 0);
    isTelevision = true;
    await GStorage.setting.putAll({
      SettingBoxKey.minPlayForRcmd: 0,
      SettingBoxKey.minLikeRatioForRecommend: 2,
      SettingBoxKey.minDurationForRcmd: 45,
    });
    check(0, 2, 45);
  });

  test(
    'TV ignores saved mobile preferences and restores them on opt-in',
    () async {
      expect(Pref.showMobileFeatures, isFalse);
      expect(Pref.enableSlideFS, isFalse);
      expect(Pref.enableQuickDouble, isFalse);
      final switches = <String, bool Function()>{
        SettingBoxKey.enableSlideFS: () => Pref.enableSlideFS,
        SettingBoxKey.enableSlideVolumeBrightness: () =>
            Pref.enableSlideVolumeBrightness,
        SettingBoxKey.enableScrollVolume: () => Pref.enableScrollVolume,
        SettingBoxKey.enableQuickDouble: () => Pref.enableQuickDouble,
        SettingBoxKey.enableVerticalExpand: () => Pref.enableVerticalExpand,
        SettingBoxKey.enableShrinkVideoSize: () => Pref.enableShrinkVideoSize,
        SettingBoxKey.enableDragSubtitle: () => Pref.enableDragSubtitle,
        SettingBoxKey.enableAutoLongPressSpeed: () =>
            Pref.enableAutoLongPressSpeed,
        SettingBoxKey.enableTapDm: () => Pref.enableTapDm,
        SettingBoxKey.fullScreenGestureReverse: () =>
            Pref.fullScreenGestureReverse,
        SettingBoxKey.feedBackEnable: () => Pref.feedBackEnable,
        SettingBoxKey.slideDismissReplyPage: () => Pref.slideDismissReplyPage,
        SettingBoxKey.showBatteryLevel: () => Pref.showBatteryLevel,
        SettingBoxKey.autoPiP: () => Pref.autoPiP,
        SettingBoxKey.continuePlayInBackground: () =>
            Pref.continuePlayInBackground,
      };
      await GStorage.setting.putAll({
        for (final key in switches.keys) key: true,
      });
      await GStorage.video.put(
        VideoBoxKey.cacheVideoFit,
        VideoFitType.fill.index,
      );
      for (final enabled in [false, true, false]) {
        await GStorage.setting.put(SettingBoxKey.showMobileFeatures, enabled);
        for (final entry in switches.entries) {
          expect(entry.value(), enabled, reason: entry.key);
        }
        expect(
          Pref.cacheVideoFit,
          (enabled ? VideoFitType.fill : VideoFitType.contain).index,
        );
      }
      isTelevision = false;
      for (final entry in switches.entries) {
        expect(entry.value(), isTrue, reason: entry.key);
      }
      expect(Pref.cacheVideoFit, VideoFitType.fill.index);
    },
  );

  test(
    'TV keeps landscape, sidebar and media controls across opt-in',
    () async {
      await GStorage.setting.putAll({
        SettingBoxKey.horizontalScreen: false,
        SettingBoxKey.useSideBar: false,
        SettingBoxKey.fullScreenMode: FullScreenMode.vertical.index,
        SettingBoxKey.enableBackgroundPlay: false,
        SettingBoxKey.autoPlayEnable: false,
      });
      for (final enabled in [false, true]) {
        await GStorage.setting.put(SettingBoxKey.showMobileFeatures, enabled);
        expect(Pref.horizontalScreen, isTrue);
        expect(Pref.useSideBar, isTrue);
        expect(Pref.fullScreenMode, FullScreenMode.horizontal);
        expect(Pref.enableBackgroundPlay, isTrue);
        expect(Pref.autoPlayEnable, isFalse);
      }
      isTelevision = false;
      expect(Pref.horizontalScreen, isFalse);
      expect(Pref.useSideBar, isFalse);
      expect(Pref.fullScreenMode, FullScreenMode.vertical);
      expect(Pref.enableBackgroundPlay, isFalse);
    },
  );

  test(
    'settings categories and search models reflect the same toggle',
    () async {
      const mobile = [
        '竖屏扩大展示',
        '启用双指缩小视频',
        '双击快退/快进',
        '全屏手势反向',
        '滚轮调节音量',
        '左右侧滑动调节亮度/音量',
        '启用拖拽字幕调整底部边距',
        '全屏显示电池电量',
        '横向滑动阈值',
        '侧滑关闭二级页面',
        '震动反馈',
        '点击表情显示 Tooltip',
        '界面缩放',
        '动态页启用瀑布流',
        'Navbar编辑',
        '页面过渡动画',
      ];
      for (final enabled in [false, true, false]) {
        await GStorage.setting.put(SettingBoxKey.showMobileFeatures, enabled);
        final categories =
            [
                  SettingType.playSetting,
                  SettingType.styleSetting,
                  SettingType.extraSetting,
                  SettingType.dmSetting,
                ]
                .expand((category) => category.settings)
                .map((item) => item.title)
                .toList();
        final search = [
          ...playSettings,
          ...styleSettings,
          ...extraSettings,
          ...dmSettings,
        ].map((item) => item.title);
        expect(search, orderedEquals(categories));
        for (final title in mobile) {
          expect(categories.contains(title), enabled, reason: title);
        }
        for (final title in ['横屏适配', '改用侧边栏', '默认全屏方向', '后台音频服务', '悬浮底栏']) {
          expect(categories, isNot(contains(title)));
        }
        expect(categories, containsAll(['倍速设置', '整体音量', '弹幕开关', '主题模式']));
      }
    },
  );
}
