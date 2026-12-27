import 'dart:io';

import 'package:PiliPlus/pages/setting/models/extra_settings.dart'
    show connectionSettings;

import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/ordered_multi_select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/plugin/pl_player/models/audio_output_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get videoSettings => [
  if (!isTelevision)
    SwitchModel(
      title: trUi('开启硬解', 'Hardware decoding'),
      subtitle: trUi(
        '以较低功耗播放视频，若异常卡死请关闭',
        'Reduce power use during playback. Turn off if videos freeze.',
      ),
      leading: const Icon(Icons.flash_on_outlined),
      setKey: SettingBoxKey.enableHA,
      defaultVal: true,
    ),
  SwitchModel(
    title: trUi('免登录1080P', '1080p without signing in'),
    subtitle: trUi('免登录查看1080P视频', 'Watch 1080p videos while signed out'),
    leading: const Icon(Icons.hd_outlined),
    setKey: SettingBoxKey.p1080,
    defaultVal: true,
  ),
  if (Pref.showMobileFeatures)
    NormalModel(
      title: trUi('B站定向流量支持', 'Bilibili data plan support'),
      subtitle: trUi(
        '若套餐含B站定向流量，则会自动使用。可查阅运营商的流量记录确认。',
        'Automatically use your Bilibili data allowance if included in your plan. Check usage with your carrier.',
      ),
      leading: const Icon(Icons.perm_data_setting_outlined),
      getTrailing: (theme) => IgnorePointer(
        child: Transform.scale(
          scale: 0.8,
          alignment: Alignment.centerRight,
          child: Switch(
            value: true,
            onChanged: (_) {},
            thumbIcon: WidgetStateProperty.all(
              const Icon(Icons.lock_outline_rounded),
            ),
          ),
        ),
      ),
    ),
  if (isTelevision || Platform.isAndroid)
    SwitchModel(
      title: trUi('多 CDN 并行加速', 'Parallel CDN downloads'),
      subtitle: trUi(
        '下次点播时，按设备资源和线路速度动态使用可用的直连节点。只有一个节点时尝试双路下载。',
        'Adapt parallel downloads to available direct servers, device resources and connection speeds. Try two ranges on a single server.',
      ),
      leading: const Icon(Icons.hub_outlined),
      setKey: SettingBoxKey.tvParallelCdn,
      defaultVal: true,
    ),
  NormalModel(
    title: trUi('CDN 设置', 'CDN settings'),
    leading: const Icon(MdiIcons.cloudPlusOutline),
    getSubtitle: () => trUi(
      '当前使用：${VideoUtils.cdnService.desc}，部分 CDN 可能失效，如无法播放请尝试切换',
      'Current: ${settingLabel(VideoUtils.cdnService.desc)}. Some CDNs may be unavailable. Try another if playback fails.',
    ),
    onTap: _showCDNDialog,
  ),
  NormalModel(
    title: trUi('直播 CDN 设置', 'Live CDN settings'),
    leading: const Icon(MdiIcons.cloudPlusOutline),
    getSubtitle: () => trUi(
      '当前使用：${Pref.liveCdnUrl ?? "默认"}',
      'Current: ${Pref.liveCdnUrl ?? "Default"}',
    ),
    onTap: _showLiveCDNDialog,
  ),
  SwitchModel(
    title: trUi('CDN 测速', 'CDN speed test'),
    leading: const Icon(Icons.speed),
    subtitle: trUi(
      '测速通过模拟加载视频实现，注意流量消耗，结果仅供参考',
      'Simulates video loading and consumes data. Results are estimates.',
    ),
    setKey: SettingBoxKey.cdnSpeedTest,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('音频不跟随 CDN 设置', 'Bypass CDN settings for audio'),
    subtitle: trUi(
      '直接采用备用 URL，可解决部分视频无声',
      'Use the backup URL directly to restore sound on some videos',
    ),
    leading: const Icon(MdiIcons.musicNotePlus),
    setKey: SettingBoxKey.disableAudioCDN,
    defaultVal: false,
    onChanged: (value) => VideoUtils.disableAudioCDN = value,
  ),
  if (isTelevision) ...connectionSettings,
  if (!isTelevision) ...[
    NormalModel(
      title: trUi('默认画质', 'Default video quality'),
      leading: const Icon(Icons.video_settings_outlined),
      getSubtitle: () => trUi(
        '当前画质：${VideoQuality.fromCode(Pref.defaultVideoQa).desc}',
        'Current quality: ${settingLabel(VideoQuality.fromCode(Pref.defaultVideoQa).desc)}',
      ),
      onTap: _showVideoQaDialog,
    ),
    NormalModel(
      title: trUi('蜂窝网络画质', 'Video quality on mobile data'),
      leading: const Icon(Icons.video_settings_outlined),
      getSubtitle: () => trUi(
        '当前画质：${VideoQuality.fromCode(Pref.defaultVideoQaCellular).desc}',
        'Current quality: ${settingLabel(VideoQuality.fromCode(Pref.defaultVideoQaCellular).desc)}',
      ),
      onTap: _showVideoCellularQaDialog,
    ),
    NormalModel(
      title: trUi('默认音质', 'Default audio quality'),
      leading: const Icon(Icons.music_video_outlined),
      getSubtitle: () => trUi(
        '当前音质：${AudioQuality.fromCode(Pref.defaultAudioQa).desc}',
        'Current quality: ${settingLabel(AudioQuality.fromCode(Pref.defaultAudioQa).desc)}',
      ),
      onTap: _showAudioQaDialog,
    ),
    NormalModel(
      title: trUi('蜂窝网络音质', 'Audio quality on mobile data'),
      leading: const Icon(Icons.music_video_outlined),
      getSubtitle: () => trUi(
        '当前音质：${AudioQuality.fromCode(Pref.defaultAudioQaCellular).desc}',
        'Current quality: ${settingLabel(AudioQuality.fromCode(Pref.defaultAudioQaCellular).desc)}',
      ),
      onTap: _showAudioCellularQaDialog,
    ),
    NormalModel(
      title: trUi('直播默认画质', 'Default live quality'),
      leading: const Icon(Icons.video_settings_outlined),
      getSubtitle: () => trUi(
        '当前画质：${LiveQuality.fromCode(Pref.liveQuality).desc}',
        'Current quality: ${settingLabel(LiveQuality.fromCode(Pref.liveQuality).desc)}',
      ),
      onTap: _showLiveQaDialog,
    ),
    NormalModel(
      title: trUi('蜂窝网络直播默认画质', 'Live quality on mobile data'),
      leading: const Icon(Icons.video_settings_outlined),
      getSubtitle: () => trUi(
        '当前画质：${LiveQuality.fromCode(Pref.liveQualityCellular).desc}',
        'Current quality: ${settingLabel(LiveQuality.fromCode(Pref.liveQualityCellular).desc)}',
      ),
      onTap: _showLiveCellularQaDialog,
    ),
    NormalModel(
      title: trUi('首选解码格式', 'Preferred video codecs'),
      leading: const Icon(Icons.movie_creation_outlined),
      getSubtitle: () => trUi(
        '首选解码格式：${(Pref.preferCodecs.map((i) => i.name).join(","))}，请根据设备支持情况与需求调整',
        'Preferred codecs: ${(Pref.preferCodecs.map((i) => i.name).join(","))}. Choose according to device support and your preferences.',
      ),
      onTap: _showCodecsDialog,
    ),
    NormalModel(
      title: trUi('蜂窝网络首选解码格式', 'Preferred codecs on mobile data'),
      leading: const Icon(Icons.movie_creation_outlined),
      getSubtitle: () => trUi(
        '首选解码格式：${(Pref.preferCodecsCellular.map((i) => i.name).join(","))}，请根据设备支持情况与需求调整',
        'Preferred codecs: ${(Pref.preferCodecsCellular.map((i) => i.name).join(","))}. Choose according to device support and your preferences.',
      ),
      onTap: _showCellularCodecsDialog,
    ),
    if (kDebugMode || Platform.isAndroid)
      NormalModel(
        title: trUi('音频输出设备', 'Audio output device'),
        leading: const Icon(Icons.speaker_outlined),
        getSubtitle: () =>
            trUi('当前：${Pref.audioOutput}', 'Current: ${Pref.audioOutput}'),
        onTap: _showAudioOutputDialog,
      ),
    NormalModel(
      title: trUi('缓冲大小', 'Buffer size'),
      leading: const Icon(Icons.storage_outlined),
      getSubtitle: () => trUi(
        '当前：${Pref.bufferSize}MB。点播视频的前向和后向缓冲区大小（此选项即mpv的--demuxer-max-bytes，--demuxer-max-back-bytes）。直播流请设置下方的直播缓冲大小',
        'Current: ${Pref.bufferSize} MB. Sets the forward and backward buffers for on-demand video (mpv --demuxer-max-bytes and --demuxer-max-back-bytes). For live streams, use Live buffer size below.',
      ),
      onTap: _showBufferSizeDialog,
    ),
    NormalModel(
      title: trUi('缓冲时长', 'Buffer duration'),
      leading: const Icon(Icons.av_timer),
      getSubtitle: () => trUi(
        '当前：${Pref.bufferSec}s。点播视频的实际缓冲为大小与时长二者的最小值（此选项即mpv的--cache-secs）。直播流该选项无效，请设置下方的直播缓冲时长',
        'Current: ${Pref.bufferSec} s. On-demand buffering stops at the size or duration limit, whichever comes first (mpv --cache-secs). For live streams, use Live buffer duration below.',
      ),
      onTap: _showBufferSecDialog,
    ),
    NormalModel(
      title: trUi('直播缓冲大小', 'Live buffer size'),
      leading: const Icon(Icons.storage_outlined),
      getSubtitle: () => trUi(
        '当前：${Pref.liveBufferSize > 0 ? '${Pref.liveBufferSize}MB' : '跟随缓冲大小（${(Pref.bufferSize * 2).toStringAsFixed(0)}MB）'}。仅对直播流生效，小于等于0时使用缓冲大小的2倍（此选项即mpv的--demuxer-max-bytes）',
        'Current: ${Pref.liveBufferSize > 0 ? '${Pref.liveBufferSize} MB' : 'Twice the video buffer (${(Pref.bufferSize * 2).toStringAsFixed(0)} MB)'}. For live streams only. Zero or less uses twice the video buffer size (mpv --demuxer-max-bytes).',
      ),
      onTap: _showLiveBufferSizeDialog,
    ),
    NormalModel(
      title: trUi('直播缓冲时长', 'Live buffer duration'),
      leading: const Icon(Icons.av_timer),
      getSubtitle: () => trUi(
        '当前：${Pref.liveBufferSec > 0 ? '${Pref.liveBufferSec}s' : '不限制'}。仅对直播流生效，大于0时可限制直播缓冲时长以降低延迟（此选项即mpv的--cache-secs）',
        'Current: ${Pref.liveBufferSec > 0 ? '${Pref.liveBufferSec} s' : 'Unlimited'}. For live streams only. Set a positive duration to limit buffering and reduce latency (mpv --cache-secs).',
      ),
      onTap: _showLiveBufferSecDialog,
    ),
    NormalModel(
      title: trUi('自动同步', 'Automatic sync'),
      leading: const Icon(Icons.sync_rounded),
      getSubtitle: () => trUi(
        '当前：${Pref.autosync}（此项即mpv的--autosync）',
        'Current: ${Pref.autosync} (mpv --autosync)',
      ),
      onTap: _showAutoSyncDialog,
    ),
    NormalModel(
      title: trUi('视频同步', 'Video sync'),
      leading: const Icon(Icons.view_timeline_outlined),
      getSubtitle: () => trUi(
        '当前：${Pref.videoSync}（此项即mpv的--video-sync）',
        'Current: ${Pref.videoSync} (mpv --video-sync)',
      ),
      onTap: _showVideoSyncDialog,
    ),
    NormalModel(
      title: trUi('硬解模式', 'Hardware decoder'),
      leading: const Icon(Icons.memory_outlined),
      getSubtitle: () => trUi(
        '当前：${Pref.hardwareDecoding}（此项即mpv的--hwdec）',
        'Current: ${Pref.hardwareDecoding} (mpv --hwdec)',
      ),
      onTap: _showHwDecDialog,
    ),
  ],
];

Future<void> _showCDNDialog(BuildContext context, VoidCallback setState) async {
  final res = await showDialog<CDNService>(
    context: context,
    builder: (context) => const CdnSelectDialog(),
  );
  if (res != null) {
    VideoUtils.cdnService = res;
    await GStorage.setting.put(SettingBoxKey.CDNService, res.name);
    setState();
  }
}

Future<void> _showLiveCDNDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  String host = Pref.liveCdnUrl ?? '';
  String? res = isTelevision
      ? await TvSettingPage.edit<String>(
          context,
          title: trUi('直播 CDN 设置', 'Live CDN settings'),
          readValue: () => host.trim(),
          clearValue: '',
          fields: TextFormField(
            initialValue: host,
            autofocus: true,
            onChanged: (value) => host = value,
            decoration: const InputDecoration(hintText: 'https://…'),
          ),
        )
      : await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(trUi('输入CDN host', 'Enter CDN host')),
            content: TextFormField(
              initialValue: host,
              autofocus: true,
              onChanged: (value) => host = value,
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
                onPressed: () => Get.back(result: host),
                child: Text(trUi('确定', 'OK')),
              ),
            ],
          ),
        );
  if (res != null) {
    if (res.isEmpty) {
      res = null;
      await GStorage.setting.delete(SettingBoxKey.liveCdnUrl);
    } else {
      if (!res.startsWith('http')) {
        res = 'https://$res';
      }
      await GStorage.setting.put(SettingBoxKey.liveCdnUrl, res);
    }
    VideoUtils.liveCdnUrl = res;
    setState();
  }
}

Future<void> _showVideoQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('默认画质', 'Default video quality'),
      value: Pref.defaultVideoQa,
      values: VideoQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.defaultVideoQa, res);
    setState();
  }
}

Future<void> _showVideoCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('蜂窝网络画质', 'Video quality on mobile data'),
      value: Pref.defaultVideoQaCellular,
      values: VideoQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.defaultVideoQaCellular,
      res,
    );
    setState();
  }
}

Future<void> _showAudioQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('默认音质', 'Default audio quality'),
      value: Pref.defaultAudioQa,
      values: AudioQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.defaultAudioQa, res);
    setState();
  }
}

Future<void> _showAudioCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('蜂窝网络音质', 'Audio quality on mobile data'),
      value: Pref.defaultAudioQaCellular,
      values: AudioQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.defaultAudioQaCellular,
      res,
    );
    setState();
  }
}

Future<void> _showLiveQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('直播默认画质', 'Default live quality'),
      value: Pref.liveQuality,
      values: LiveQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.liveQuality, res);
    setState();
  }
}

Future<void> _showLiveCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: trUi('蜂窝网络直播默认画质', 'Live quality on mobile data'),
      value: Pref.liveQualityCellular,
      values: LiveQuality.values
          .map((e) => (e.code, settingLabel(e.desc)))
          .toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.liveQualityCellular, res);
    setState();
  }
}

Future<void> _showCodecsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<List<VideoDecodeFormatType>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<VideoDecodeFormatType>(
      title: Text(trUi('首选解码格式', 'Preferred video codecs')),
      initValues: Pref.preferCodecs,
      values: {for (final e in VideoDecodeFormatType.values) e: e.name},
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.preferCodecs,
      res.map((i) => i.name).toList(),
    );
    setState();
  }
}

Future<void> _showCellularCodecsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<List<VideoDecodeFormatType>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<VideoDecodeFormatType>(
      title: Text(trUi('蜂窝网络首选解码格式', 'Preferred codecs on mobile data')),
      initValues: Pref.preferCodecsCellular,
      values: {for (final e in VideoDecodeFormatType.values) e: e.name},
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.preferCodecsCellular,
      res.map((i) => i.name).toList(),
    );
    setState();
  }
}

Future<void> _showAudioOutputDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<List<String>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<String>(
      title: Text(trUi('音频输出设备', 'Audio output device')),
      initValues: Pref.audioOutput.split(','),
      values: {
        for (final e in AudioOutput.values) e.name: settingLabel(e.label),
      },
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.audioOutput,
      res.join(','),
    );
    setState();
  }
}

Future<void> _showVideoSyncDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<String>(
    context: context,
    builder: (context) => SelectDialog<String>(
      title: trUi('视频同步', 'Video sync'),
      value: Pref.videoSync,
      values: const [
        'audio',
        'display-resample',
        'display-resample-vdrop',
        'display-resample-desync',
        'display-tempo',
        'display-vdrop',
        'display-adrop',
        'display-desync',
        'desync',
      ].map((e) => (e, e)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.videoSync, res);
    setState();
  }
}

Future<void> _showHwDecDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<List<String>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<String>(
      title: Text(trUi('硬解模式', 'Hardware decoder')),
      initValues: Pref.hardwareDecoding.split(','),
      values: {
        for (final e in HwDecType.values)
          e.hwdec: '${e.hwdec}\n${settingLabel(e.desc)}',
      },
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.hardwareDecoding,
      res.join(','),
    );
    setState();
  }
}

void _showAutoSyncDialog(BuildContext context, VoidCallback setState) {
  String autosync = Pref.autosync.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(trUi('自动同步', 'Automatic sync')),
      content: TextFormField(
        autofocus: true,
        initialValue: autosync,
        keyboardType: TextInputType.number,
        onChanged: (value) => autosync = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
          onPressed: () async {
            try {
              // validate
              int.parse(autosync);
              Get.back();
              await GStorage.setting.put(SettingBoxKey.autosync, autosync);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}

void _showDecimalDialog(
  BuildContext context,
  VoidCallback setState, {
  required String key,
  required double defVal,
  required String title,
  required String? suffix,
}) {
  String value = (GStorage.setting.get(key) ?? defVal).toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        initialValue: value,
        keyboardType: const .numberWithOptions(decimal: true),
        onChanged: (val) => value = val,
        inputFormatters: FilteringText.decimal,
        decoration: suffix == null ? null : InputDecoration(suffixText: suffix),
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
          onPressed: () async {
            try {
              final val = double.parse(value);
              Get.back();
              await GStorage.setting.put(key, val);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}

void _showBufferSizeDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.bufferSize,
      defVal: Pref.bufferSize,
      title: trUi('缓冲大小', 'Buffer size'),
      suffix: 'MB',
    );

void _showBufferSecDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.bufferSec,
      defVal: Pref.bufferSec,
      title: trUi('缓冲时长', 'Buffer duration'),
      suffix: 's',
    );

void _showLiveBufferSizeDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.liveBufferSize,
      defVal: Pref.liveBufferSize,
      title: trUi('直播缓冲大小', 'Live buffer size'),
      suffix: 'MB',
    );

void _showLiveBufferSecDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.liveBufferSec,
      defVal: Pref.liveBufferSec,
      title: trUi('直播缓冲时长', 'Live buffer duration'),
      suffix: 's',
    );
