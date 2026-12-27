import 'dart:io' show Platform;

import 'package:PiliPlus/pages/setting/models/extra_settings.dart'
    show skipSettings;

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/subtitle_pref_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/pages/setting/pages/fullscreen_sc.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/tv_codec_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/tv_volume_dialog.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get playSettings => [
  if (isTelevision) ...[
    NormalModel(
      title: trUi('整体音量', 'Master volume'),
      leading: const Icon(Icons.volume_up),
      getSubtitle: () => trUi(
        '${Pref.playerVolume.toStringAsFixed(0)}% · 所有视频共用',
        '${Pref.playerVolume.toStringAsFixed(0)}% · Applies to all videos',
      ),
      onTap: (context, refresh) => _editTvSetting<double>(
        context,
        refresh,
        SettingBoxKey.playerVolume,
        TvVolumeDialog(value: Pref.playerVolume, max: kMaxVolume),
      ),
    ),
    NormalModel(
      title: trUi('响度均衡', 'Loudness normalization'),
      leading: const Icon(Icons.multitrack_audio),
      getSubtitle: () => trUi(
        '${TvNormalizationDialog.label(Pref.audioNormalization)} · 减少音量忽大忽小',
        '${settingLabel(TvNormalizationDialog.label(Pref.audioNormalization))} · Smooth out sudden volume changes',
      ),
      onTap: (context, refresh) => _editTvSetting<String>(
        context,
        refresh,
        SettingBoxKey.audioNormalization,
        TvNormalizationDialog(value: Pref.audioNormalization),
      ),
    ),
    NormalModel(
      title: trUi('多声道补偿', 'Multichannel gain'),
      leading: const Icon(Icons.equalizer),
      getSubtitle: () => trUi(
        '${TvVolumeDialog.dbLabel(Pref.tvMultichannelDb)} · 仅多声道 PCM 自动均衡时生效',
        '${TvVolumeDialog.dbLabel(Pref.tvMultichannelDb)} · Only applies to automatic multichannel PCM normalization',
      ),
      onTap: (context, refresh) => _editTvSetting<int>(
        context,
        refresh,
        SettingBoxKey.tvMultichannelDb,
        TvVolumeDialog.multichannel(Pref.tvMultichannelDb),
      ),
    ),
    SwitchModel(
      title: trUi('HDR 与杜比视界', 'HDR and Dolby Vision'),
      leading: const Icon(Icons.hdr_on_outlined),
      subtitle: trUi(
        '根据当前显示设备和解码能力自动选择，关闭后使用 SDR',
        'Choose automatically based on display and decoder support. Turn off to use SDR.',
      ),
      setKey: SettingBoxKey.tvEnableHdr,
      defaultVal: true,
    ),
    NormalModel(
      title: trUi('分辨率与编码', 'Resolution and codec'),
      leading: const Icon(Icons.video_settings_outlined),
      getSubtitle: () => TvCodecDialog.summary(Pref.tvResolutionCodecs),
      onTap: (context, refresh) => _editTvSetting<Map<String, String>>(
        context,
        refresh,
        SettingBoxKey.tvResolutionCodecs,
        TvCodecDialog(value: Pref.tvResolutionCodecs),
      ),
    ),
    SwitchModel(
      title: trUi('多声道优先', 'Prefer multichannel audio'),
      leading: const Icon(Icons.speaker_group_outlined),
      subtitle: trUi(
        '下次播放优先杜比全景声，关闭后优先 Hi-Res 无损。可在播放菜单手动选音轨。',
        'Prefer Dolby Atmos for the next video. Turn off to prefer Hi-Res lossless audio. You can select a track in the playback menu.',
      ),
      setKey: SettingBoxKey.tvPreferSurround,
      defaultVal: true,
    ),
    SwitchModel(
      title: trUi('音频直通', 'Audio passthrough'),
      leading: const Icon(Icons.surround_sound),
      subtitle: trUi(
        '下次播放生效。直通时请用功放调音量，响度均衡暂停。不兼容时回到 PCM。',
        'Applies to the next video. Use the receiver to adjust volume. Normalization pauses during passthrough. Falls back to PCM if incompatible.',
      ),
      setKey: SettingBoxKey.tvPassthrough,
      defaultVal: false,
    ),
    NormalModel(
      title: trUi('左右键快进快退', 'Left/right seek interval'),
      leading: const Icon(Icons.fast_forward_outlined),
      getSubtitle: () => trUi(
        '每次 ${Pref.fastForBackwardDuration} 秒 · 进度条展开时可长按预览',
        '${Pref.fastForBackwardDuration} seconds per press · Hold to preview with the seek bar open',
      ),
      onTap: (context, refresh) {
        final current = Pref.fastForBackwardDuration;
        final steps = {5, 10, 15, 30, 60, current}.toList()..sort();
        _editTvSetting<int>(
          context,
          refresh,
          SettingBoxKey.fastForBackwardDuration,
          SimpleDialog(
            title: Text(trUi('左右键快进快退', 'Left/right seek interval')),
            children: [
              for (final seconds in steps)
                ListTile(
                  autofocus: seconds == current,
                  selected: seconds == current,
                  title: Text(trUi('$seconds 秒', '$seconds s')),
                  trailing: seconds == current ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, seconds),
                ),
            ],
          ),
        );
      },
    ),
  ],
  if (isTelevision || Platform.isAndroid)
    SwitchModel(
      title: trUi('智能防挡弹幕', 'Keep danmaku clear of subjects'),
      leading: const Icon(Icons.face_outlined),
      subtitle: trUi(
        '播放有官方蒙版的视频时，让弹幕避开画面主体。下次打开视频生效',
        'Use official video masks to keep comments off the subject when available. Applies to the next video.',
      ),
      setKey: SettingBoxKey.tvSmartMask,
      defaultVal: true,
    ),
  NormalModel(
    onTap: (context, setState) => Get.toNamed('/playSpeedSet'),
    leading: const Icon(Icons.speed_outlined),
    title: trUi('倍速设置', 'Playback speed'),
    subtitle: isTelevision
        ? trUi(
            '选择默认播放速度和长按确认键时的速度',
            'Choose the default speed and the speed while holding OK',
          )
        : trUi('设置视频播放速度', 'Set video playback speed'),
  ),
  if (isTelevision) ...skipSettings,
  if (!isTelevision && (kDebugMode || Platform.isAndroid))
    NormalModel(
      onTap: _showAngleDegreesDialog,
      leading: const Icon(MdiIcons.angleAcute),
      title: trUi('倾斜角度阈值', 'Tilt angle threshold'),
      getSubtitle: () =>
          trUi('当前:「${Pref.angleDegrees}°」', 'Current: ${Pref.angleDegrees}°'),
    ),
  if (!isTelevision && (kDebugMode || Platform.isAndroid))
    NormalModel(
      title: trUi('音量均衡', 'Volume normalization'),
      leading: const Icon(Icons.multitrack_audio),
      getSubtitle: () {
        final audioNormalization = AudioNormalization.getTitleFromConfig(
          Pref.audioNormalization,
        );
        String fallback = Pref.fallbackNormalization;
        if (fallback == '0') {
          fallback = '';
        } else {
          fallback = trUi(
            '，无参数时:「${AudioNormalization.getTitleFromConfig(fallback)}」',
            ', fallback: ${settingLabel(AudioNormalization.getTitleFromConfig(fallback))}',
          );
        }
        return trUi(
          '当前:「$audioNormalization」$fallback',
          'Current: ${settingLabel(audioNormalization)}$fallback',
        );
      },
      onTap: audioNormalization,
    ),
  if (!isTelevision)
    NormalModel(
      title: trUi('超分辨率', 'Super resolution'),
      leading: const Icon(Icons.stay_current_landscape_outlined),
      getSubtitle: () => trUi(
        '当前:「${Pref.superResolutionType.label}」\n默认设置对番剧生效, 其他视频默认关闭\n超分辨率需要启用硬件解码, 若启用硬件解码后仍然不生效, 尝试切换硬件解码器为 auto-copy',
        'Current: ${settingLabel(Pref.superResolutionType.label)}\nEnabled by default for anime only.\nRequires hardware decoding. If it still has no effect, try setting the hardware decoder to auto-copy.',
      ),
      onTap: _showSuperResolutionDialog,
    ),
  if (!isTelevision)
    SwitchModel(
      title: trUi('自动播放', 'Autoplay'),
      subtitle: trUi(
        '进入详情页自动播放',
        'Play automatically when opening video details',
      ),
      leading: const Icon(Icons.motion_photos_auto_outlined),
      setKey: SettingBoxKey.autoPlayEnable,
      defaultVal: isTelevision,
    ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('全屏显示锁定按钮', 'Show lock button in full screen'),
      leading: const Icon(Icons.lock_outline),
      setKey: SettingBoxKey.showFsLockBtn,
      defaultVal: true,
    ),
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: trUi('全屏显示截图按钮', 'Show screenshot button in full screen'),
      leading: const Icon(Icons.photo_camera_outlined),
      setKey: SettingBoxKey.showFsScreenshotBtn,
      defaultVal: true,
    ),
    SwitchModel(
      title: trUi('全屏显示电池电量', 'Show battery level in full screen'),
      leading: const Icon(Icons.battery_3_bar),
      setKey: SettingBoxKey.showBatteryLevel,
      defaultVal: PlatformUtils.isMobile,
    ),
    SwitchModel(
      title: trUi('双击快退/快进', 'Double-tap to seek'),
      subtitle: trUi(
        '左侧双击快退/右侧双击快进，关闭则双击均为暂停/播放',
        'Double-tap the left side to rewind or the right side to skip ahead. When off, double-tap anywhere to play or pause.',
      ),
      leading: const Icon(Icons.touch_app_outlined),
      setKey: SettingBoxKey.enableQuickDouble,
      defaultVal: true,
    ),
    SwitchModel(
      title: trUi(
        '左右侧滑动调节亮度/音量',
        'Swipe on the left for brightness or right for volume',
      ),
      leading: const Icon(MdiIcons.tuneVerticalVariant),
      setKey: SettingBoxKey.enableSlideVolumeBrightness,
      defaultVal: true,
    ),
    SwitchModel(
      title: trUi('滚轮调节音量', 'Adjust volume with the scroll wheel'),
      leading: const Icon(Icons.mouse_outlined),
      setKey: SettingBoxKey.enableScrollVolume,
      defaultVal: true,
    ),
    if (Platform.isAndroid)
      SwitchModel(
        title: trUi('调节系统亮度', 'Adjust system brightness'),
        leading: const Icon(Icons.brightness_6_outlined),
        setKey: SettingBoxKey.setSystemBrightness,
        defaultVal: false,
      ),
    SwitchModel(
      title: trUi('中间滑动进入/退出全屏', 'Swipe in the center to toggle full screen'),
      leading: const Icon(MdiIcons.panVertical),
      setKey: SettingBoxKey.enableSlideFS,
      defaultVal: true,
    ),
  ],
  if (!isTelevision)
    SwitchModel(
      title: trUi('提前初始化播放器', 'Initialize player early'),
      subtitle: trUi(
        '相对减少手动播放加载时间',
        'Reduce loading time when starting playback manually',
      ),
      leading: const Icon(Icons.play_circle_outlined),
      setKey: SettingBoxKey.preInitPlayer,
      defaultVal: false,
    ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('滑动跳转预览视频缩略图', 'Preview thumbnails while seeking'),
      leading: const Icon(Icons.preview_outlined),
      setKey: SettingBoxKey.showSeekPreview,
      defaultVal: true,
    ),
  SwitchModel(
    title: trUi('显示高能进度条', 'Show danmaku activity graph'),
    subtitle: trUi(
      '高能进度条反应了在时域上，单位时间内弹幕发送量的变化趋势',
      'Show how many comments were posted at each point in the video',
    ),
    leading: const Icon(Icons.show_chart),
    setKey: SettingBoxKey.showDmChart,
    defaultVal: false,
  ),
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: trUi('启用双指缩小视频', 'Pinch to zoom out'),
      leading: const Icon(Icons.pinch),
      setKey: SettingBoxKey.enableShrinkVideoSize,
      defaultVal: true,
    ),
    SwitchModel(
      title: trUi('启用拖拽字幕调整底部边距', 'Drag subtitles to adjust bottom spacing'),
      leading: const Icon(MdiIcons.dragVariant),
      setKey: SettingBoxKey.enableDragSubtitle,
      defaultVal: false,
    ),
  ],
  SwitchModel(
    title: trUi('视频页显示相关视频', 'Show related videos on the video page'),
    leading: const Icon(MdiIcons.motionPlayOutline),
    setKey: SettingBoxKey.showRelatedVideo,
    defaultVal: true,
  ),
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: trUi('默认展开视频简介', 'Expand video descriptions by default'),
      leading: const Icon(Icons.expand_more),
      setKey: SettingBoxKey.alwaysExpandIntroPanel,
      defaultVal: false,
    ),
    SwitchModel(
      title: trUi('横屏自动展开视频简介', 'Expand video descriptions in landscape'),
      leading: const Icon(Icons.expand_more),
      setKey: SettingBoxKey.expandIntroPanelH,
      defaultVal: false,
    ),
    SwitchModel(
      title: trUi(
        '横屏分P/合集列表显示在Tab栏',
        'Show parts and collections as tabs in landscape',
      ),
      leading: const Icon(Icons.format_list_numbered_rtl_sharp),
      setKey: SettingBoxKey.horizontalSeasonPanel,
      defaultVal: Pref.horizontalScreen,
    ),
    SwitchModel(
      title: trUi(
        '横屏播放页在侧栏打开UP主页',
        'Open creator profiles in the sidebar in landscape',
      ),
      leading: const Icon(Icons.account_circle_outlined),
      setKey: SettingBoxKey.horizontalMemberPage,
      defaultVal: Pref.horizontalScreen,
    ),
    SwitchModel(
      title: trUi('横屏在侧栏打开图片预览', 'Preview images in the sidebar in landscape'),
      leading: const Icon(Icons.photo_outlined),
      setKey: SettingBoxKey.horizontalPreview,
      defaultVal: false,
      onChanged: (value) => ImageGridView.horizontalPreview = value,
    ),
  ],
  SwitchModel(
    title: trUi(
      '横屏分P/合集列表显示在Tab栏',
      'Show parts and collections as tabs in landscape',
    ),
    leading: const Icon(Icons.format_list_numbered_rtl_sharp),
    setKey: SettingBoxKey.horizontalSeasonPanel,
    defaultVal: GlobalData().horizontalScreen,
  ),
  SwitchModel(
    title: trUi(
      '横屏播放页在侧栏打开UP主页',
      'Open creator profiles in the sidebar in landscape',
    ),
    leading: const Icon(Icons.account_circle_outlined),
    setKey: SettingBoxKey.horizontalMemberPage,
    defaultVal: GlobalData().horizontalScreen,
  ),
  SwitchModel(
    title: trUi('横屏在侧栏打开图片预览', 'Preview images in the sidebar in landscape'),
    leading: const Icon(Icons.photo_outlined),
    setKey: SettingBoxKey.horizontalPreview,
    defaultVal: false,
    onChanged: (value) => ImageGridView.horizontalPreview = value,
  ),
  SwitchModel(
    title: trUi('显示视频警告/争议信息', 'Show video warnings and controversy notices'),
    leading: Icon(Icons.warning_amber_rounded),
    setKey: SettingBoxKey.showArgueMsg,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('显示视频分段信息', 'Show video chapters'),
    leading: const Icon(CustomIcons.view_headline_rotate_90),
    setKey: SettingBoxKey.showViewPoints,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('显示继续播放分P提示', 'Prompt to resume multipart videos'),
    leading: const Icon(Icons.local_parking),
    setKey: SettingBoxKey.continuePlayingPart,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi(
      '分P/合集：倒序播放从首集开始播放',
      'Start at the first item in reverse order',
    ),
    subtitle: trUi(
      '开启则自动切换为倒序首集，否则保持当前集',
      'For multipart videos and collections, jump to the first item in reverse order. When off, keep playing the current item.',
    ),
    leading: const Icon(MdiIcons.sort),
    setKey: SettingBoxKey.reverseFromFirst,
    defaultVal: true,
  ),
  if (!isTelevision && (kDebugMode || PlatformUtils.isMobile))
    NormalModel(
      title: trUi('播放器音量', 'Player volume'),
      leading: const Icon(Icons.volume_up),
      getSubtitle: () => trUi(
        '当前:「${Pref.playerVolume.toStringAsFixed(0)}%」',
        'Current: ${Pref.playerVolume.toStringAsFixed(0)}%',
      ),
      onTap: showPlayerVolumeDialog,
    )
  else if (!isTelevision)
    NormalModel(
      title: trUi('最高音量', 'Maximum volume'),
      leading: const Icon(Icons.volume_up),
      getSubtitle: () => trUi(
        '当前:「${(Pref.maxVolume * 100).toStringAsFixed(0)}%」',
        'Current: ${(Pref.maxVolume * 100).toStringAsFixed(0)}%',
      ),
      onTap: _showMaxVolumeDialog,
    ),
  if (Pref.showMobileFeatures) ...[
    getVideoFilterSelectModel(
      title: trUi('双击快进/快退时长', 'Double-tap seek interval'),
      suffix: 's',
      key: SettingBoxKey.fastForBackwardDuration,
      values: [5, 10, 15],
      defaultValue: 10,
      isFilter: false,
    ),
    SwitchModel(
      title: trUi(
        '滑动快进/快退使用相对时长',
        'Seek by a fraction of the video when swiping',
      ),
      leading: const Icon(Icons.swap_horiz_outlined),
      setKey: SettingBoxKey.useRelativeSlide,
      defaultVal: false,
    ),
    getVideoFilterSelectModel(
      title: trUi('滑动快进/快退时长', 'Swipe seek interval'),
      subtitle: trUi(
        '从播放器一端滑到另一端的快进/快退时长',
        'Time skipped by swiping across the entire player',
      ),
      suffix: Pref.useRelativeSlide ? '%' : 's',
      key: SettingBoxKey.sliderDuration,
      values: [25, 50, 90, 100],
      defaultValue: 90,
      isFilter: false,
    ),
  ],
  NormalModel(
    title: trUi('自动启用字幕', 'Enable subtitles automatically'),
    leading: const Icon(Icons.closed_caption_outlined),
    getSubtitle: () => trUi(
      '当前选择偏好：${Pref.subtitlePreferenceV2.desc}',
      'Current preference: ${settingLabel(Pref.subtitlePreferenceV2.desc)}',
    ),
    onTap: _showSubtitleDialog,
  ),
  if (PlatformUtils.isDesktop)
    SwitchModel(
      title: trUi(
        '最小化时暂停/还原时播放',
        'Pause when minimized and resume when restored',
      ),
      leading: const Icon(Icons.pause_circle_outline),
      setKey: SettingBoxKey.pauseOnMinimize,
      defaultVal: false,
      onChanged: (value) => WindowController.instance.pauseOnMinimize = value,
    ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('启用键盘控制', 'Enable keyboard controls'),
      leading: const Icon(Icons.keyboard_alt_outlined),
      setKey: SettingBoxKey.keyboardControl,
      defaultVal: true,
    ),
  SwitchModel(
    title: trUi('自动佩戴直播间粉丝牌', 'Automatically wear the live room fan badge'),
    leading: const Icon(MdiIcons.medalOutline),
    setKey: SettingBoxKey.autoWearMedal,
    defaultVal: false,
  ),
  PopupModel(
    title: trUi('SuperChat (醒目留言) 显示类型', 'Super Chat display'),
    leading: const Icon(Icons.live_tv),
    value: () => Pref.superChatType,
    items: SuperChatType.values,
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.superChatType, value.index)
        .whenComplete(setState),
  ),
  NormalModel(
    title: trUi('全屏 SuperChat 设置', 'Full-screen Super Chat'),
    subtitle: trUi(
      '全屏 SuperChat (醒目留言) 大小、不透明度、缩放设置',
      'Adjust full-screen Super Chat size, opacity and scale',
    ),
    leading: const Icon(Icons.open_in_full),
    onTap: (_, _) => Get.to(const FullScreenSc()),
  ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('竖屏扩大展示', 'Enlarge portrait videos'),
      subtitle: trUi(
        '小屏竖屏视频宽高比由16:9扩大至1:1（不支持收起）；横屏适配时，扩大至9:16',
        'Expand the compact portrait player from 16:9 to 1:1 without a collapse option. In landscape layout, expand to 9:16.',
      ),
      leading: const Icon(Icons.expand_outlined),
      setKey: SettingBoxKey.enableVerticalExpand,
      defaultVal: false,
    ),
  if (!isTelevision)
    SwitchModel(
      title: trUi('自动全屏', 'Enter full screen automatically'),
      subtitle: trUi('视频开始播放时进入全屏', 'Enter full screen when playback starts'),
      leading: const Icon(Icons.fullscreen_outlined),
      setKey: SettingBoxKey.enableAutoEnter,
      defaultVal: false,
    ),
  if (!isTelevision)
    SwitchModel(
      title: trUi('自动退出全屏', 'Exit full screen automatically'),
      subtitle: trUi('视频结束播放时退出全屏', 'Exit full screen when playback ends'),
      leading: const Icon(Icons.fullscreen_exit_outlined),
      setKey: SettingBoxKey.enableAutoExit,
      defaultVal: true,
    ),
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: trUi('延长播放控件显示时间', 'Keep playback controls visible longer'),
      subtitle: trUi(
        '开启后延长至30秒，便于屏幕阅读器滑动切换控件焦点',
        'Show controls for 30 seconds so screen reader users have time to move between controls',
      ),
      leading: const Icon(Icons.timer_outlined),
      setKey: SettingBoxKey.enableLongShowControl,
      defaultVal: false,
    ),
  ],
  if (Pref.showMobileFeatures && PlatformUtils.isMobile)
    SwitchModel(
      title: trUi('后台播放', 'Background playback'),
      subtitle: trUi('进入后台时继续播放', 'Keep playing in the background'),
      leading: const Icon(Icons.motion_photos_pause_outlined),
      setKey: SettingBoxKey.continuePlayInBackground,
      defaultVal: false,
    ),
  if (Pref.showMobileFeatures &&
      ((Platform.isAndroid && PiliAndroidHelper.isPipAvailable) ||
          (Platform.isIOS && IOSPipHelper.isAvailable)))
    SwitchModel(
      title: trUi('后台画中画', 'Picture-in-picture in background'),
      subtitle: trUi(
        '进入后台时以小窗形式（PiP）播放',
        'Switch to picture-in-picture when leaving the app',
      ),
      leading: const Icon(Icons.picture_in_picture_outlined),
      setKey: SettingBoxKey.autoPiP,
      defaultVal: false,
      onChanged: Platform.isAndroid
          ? (val) {
              if (val && !videoPlayerServiceHandler!.enableBackgroundPlay) {
                SmartDialog.showToast(
                  trUi(
                    '建议开启后台音频服务',
                    'Consider enabling the background audio service',
                  ),
                );
              }
            }
          : null,
    ),
  // PiP on iOS only shows the video frames, without danmaku.
  if (Pref.showMobileFeatures && Platform.isAndroid)
    SwitchModel(
      title: trUi('画中画不加载弹幕', 'Hide danmaku in picture-in-picture'),
      subtitle: trUi(
        '当弹幕开关开启时，小窗屏蔽弹幕以获得较好的体验',
        'Keep the small player clear even when danmaku is enabled',
      ),
      leading: const Icon(CustomIcons.dm_off),
      setKey: SettingBoxKey.pipNoDanmaku,
      defaultVal: false,
    ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('全屏手势反向', 'Reverse full-screen gestures'),
      subtitle: trUi(
        '默认播放器中部向上滑动进入全屏，向下退出\n开启后向下全屏，向上退出',
        'By default, swipe up in the center to enter full screen and down to exit.\nEnable to swipe down to enter and up to exit.',
      ),
      leading: const Icon(Icons.swap_vert),
      setKey: SettingBoxKey.fullScreenGestureReverse,
      defaultVal: false,
    ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi(
        '全屏展示点赞/投币/收藏等操作按钮',
        'Show Like, Coin and Favorite actions in full screen',
      ),
      leading: const Icon(MdiIcons.dotsHorizontalCircleOutline),
      setKey: SettingBoxKey.showFSActionItem,
      defaultVal: true,
    ),
  SwitchModel(
    title: trUi('观看人数', 'Viewer count'),
    subtitle: trUi('展示同时在看人数', 'Show how many people are watching now'),
    leading: const Icon(Icons.people_outlined),
    setKey: SettingBoxKey.enableOnlineTotal,
    defaultVal: false,
  ),
  if (!isTelevision)
    NormalModel(
      title: trUi('默认全屏方向', 'Default full-screen orientation'),
      leading: const Icon(Icons.open_with_outlined),
      getSubtitle: () => trUi(
        '当前全屏方向：${Pref.fullScreenMode.desc}',
        'Current orientation: ${Pref.fullScreenMode.desc}',
      ),
      onTap: _showFullScreenModeDialog,
    ),
  if (Pref.showMobileFeatures) ...[
    PopupModel(
      title: trUi('底部进度条展示', 'Bottom progress bar'),
      leading: const Icon(Icons.border_bottom_outlined),
      value: () => Pref.btmProgressBehavior,
      items: BtmProgressBehavior.values,
      onSelected: (value, setState) => GStorage.setting
          .put(SettingBoxKey.btmProgressBehavior, value.index)
          .whenComplete(setState),
    ),
  ],
  if (!isTelevision && PlatformUtils.isMobile)
    SwitchModel(
      title: trUi('后台音频服务', 'Background audio service'),
      subtitle: trUi(
        '避免画中画没有播放暂停功能',
        'Keep play and pause controls available in picture-in-picture',
      ),
      leading: const Icon(Icons.volume_up_outlined),
      setKey: SettingBoxKey.enableBackgroundPlay,
      defaultVal: true,
      onChanged: (value) =>
          videoPlayerServiceHandler!.enableBackgroundPlay = value,
    ),
  PopupModel(
    title: trUi('播放顺序', 'Playback order'),
    leading: const Icon(Icons.repeat),
    value: () => Pref.playRepeat,
    items: PlayRepeat.values,
    onSelected: (value, setState) => GStorage.video
        .put(VideoBoxKey.playRepeat, value.index)
        .whenComplete(setState),
  ),
  SwitchModel(
    title: trUi('播放器设置仅对当前生效', 'Apply player settings to this session only'),
    subtitle: trUi(
      '弹幕、字幕及部分设置中没有的设置除外',
      'Excludes danmaku, subtitles and some options available only in the player',
    ),
    leading: const Icon(Icons.video_settings_outlined),
    setKey: SettingBoxKey.tempPlayerConf,
    defaultVal: false,
  ),
];

Future<void> _showSubtitleDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<SubtitlePrefType>(
    context: context,
    builder: (context) => SelectDialog<SubtitlePrefType>(
      title: trUi('字幕选择偏好', 'Subtitle preference'),
      value: Pref.subtitlePreferenceV2,
      values: SubtitlePrefType.values
          .map((e) => (e, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.subtitlePreferenceV2,
      res.index,
    );
    setState();
  }
}

Future<void> _showFullScreenModeDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<FullScreenMode>(
    context: context,
    builder: (context) => SelectDialog<FullScreenMode>(
      title: trUi('默认全屏方向', 'Default full-screen orientation'),
      value: Pref.fullScreenMode,
      values: FullScreenMode.values
          .map((e) => (e, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.fullScreenMode, res.index);
    setState();
  }
}

Future<void> _showAngleDegreesDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: Text(trUi('倾斜角度阈值', 'Tilt angle threshold')),
      min: 10.0,
      max: 90.0,
      divisions: 90,
      precise: 0,
      value: Pref.angleDegrees.toDouble(),
      suffix: '°',
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.angleDegrees, res.toInt());
    setState();
  }
}

Future<void> _editTvSetting<T>(
  BuildContext context,
  VoidCallback refresh,
  String key,
  Widget dialog,
) async {
  const back = SingleActivator(
    LogicalKeyboardKey.goBack,
    includeRepeats: false,
  );
  final result = await showDialog<T>(
    context: context,
    builder: (context) => CallbackShortcuts(
      bindings: {back: Navigator.of(context).pop},
      child: dialog,
    ),
  );
  if (result == null) return;
  await GStorage.setting.put(key, result);
  if (context.mounted) refresh();
}

Future<void> showPlayerVolumeDialog(
  BuildContext context,
  VoidCallback setState, {
  ValueChanged<double>? onChanged,
}) {
  return showVolumeDialog(
    context,
    title: Text(trUi('播放器音量', 'Player volume')),
    value: Pref.playerVolume,
    onChanged: (value) => GStorage.setting
        .put(SettingBoxKey.playerVolume, value)
        .whenComplete(() {
          setState();
          onChanged?.call(value);
        }),
  );
}

Future<void> _showMaxVolumeDialog(
  BuildContext context,
  VoidCallback setState,
) {
  return showVolumeDialog(
    context,
    title: Text(trUi('最高音量', 'Maximum volume')),
    value: Pref.maxVolume * 100,
    onChanged: (rawValue) {
      final maxVolume = (rawValue / 100).toPrecision(2);
      if (Pref.desktopVolume > maxVolume) {
        GStorage.setting.put(SettingBoxKey.desktopVolume, maxVolume);
      }
      GStorage.setting
          .put(SettingBoxKey.maxVolume, maxVolume)
          .whenComplete(setState);
    },
  );
}

const kMinVolume = 100.0;
const kMaxVolume = 300.0;

Future<void> showVolumeDialog(
  BuildContext context, {
  required Widget title,
  required double value,
  required ValueChanged<double> onChanged,
}) async {
  final min = value < kMinVolume ? 0.0 : kMinVolume;
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: title,
      min: min,
      max: kMaxVolume,
      divisions: (kMaxVolume - min) ~/ 5,
      precise: 0,
      value: value,
      suffix: '%',
    ),
  );
  if (res != null) {
    onChanged(res);
  }
}

Future<void> _showSuperResolutionDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<SuperResolutionType>(
    context: context,
    builder: (context) => SelectDialog<SuperResolutionType>(
      title: trUi('超分辨率', 'Super resolution'),
      value: Pref.superResolutionType,
      values: SuperResolutionType.values
          .map((e) => (e, settingLabel(e.label)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.superResolutionType,
      res.index,
    );
    setState();
  }
}

Future<void> audioNormalization(
  BuildContext context,
  VoidCallback setState, {
  bool fallback = false,
}) async {
  final key = fallback
      ? SettingBoxKey.fallbackNormalization
      : SettingBoxKey.audioNormalization;
  final res = await showDialog<String>(
    context: context,
    builder: (context) {
      String audioNormalization = fallback
          ? Pref.fallbackNormalization
          : Pref.audioNormalization;
      Set<String> values = {
        '0',
        '1',
        if (!fallback) '2',
        audioNormalization,
        '3',
      };
      return SelectDialog<String>(
        title: fallback
            ? trUi(
                '服务器无loudnorm配置时使用',
                'Fallback when the server provides no loudnorm settings',
              )
            : trUi('音量均衡', 'Volume normalization'),
        toggleable: true,
        value: audioNormalization,
        values: values
            .map(
              (e) => (
                e,
                switch (e) {
                  '0' => settingLabel(AudioNormalization.disable.title),
                  '1' => settingLabel(AudioNormalization.dynaudnorm.title),
                  '2' => settingLabel(AudioNormalization.loudnorm.title),
                  '3' => settingLabel(AudioNormalization.custom.title),
                  _ => e,
                },
              ),
            )
            .toList(),
      );
    },
  );
  if (res != null && context.mounted) {
    if (res == '3') {
      String param = '';
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(trUi('自定义参数', 'Custom parameters')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(
                trUi(
                  '等同于 --lavfi-complex="[aid1] 参数 [ao]"',
                  'Equivalent to --lavfi-complex="[aid1] parameters [ao]"',
                ),
              ),
              TextField(
                autofocus: true,
                onChanged: (value) => param = value,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                trUi('取消', 'Cancel'),
                style: TextStyle(color: ColorScheme.of(context).outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Get.back();
                GStorage.setting.put(key, param);
                if (!fallback &&
                    AudioNormalization.loudnormRegExp.hasMatch(param)) {
                  audioNormalization(context, setState, fallback: true);
                }
                setState();
              },
              child: Text(trUi('确定', 'OK')),
            ),
          ],
        ),
      );
    } else {
      GStorage.setting.put(key, res);
      if (res == '2') {
        audioNormalization(context, setState, fallback: true);
      }
      setState();
    }
  }
}
