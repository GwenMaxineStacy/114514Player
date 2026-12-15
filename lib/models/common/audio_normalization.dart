import 'package:PiliPlus/plugin/pl_player/legacy_playback.dart';
import 'package:PiliPlus/plugin/pl_player/playback.dart';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';


enum AudioNormalization {
  disable('禁用'),
  // ref https://github.com/KRTirtho/spotube/commit/da10ab2e291d4ba4d3082b9a6ae535639fb8f1b7
  dynaudnorm('预设 dynaudnorm', 'dynaudnorm=g=5:f=250:r=0.9:p=0.5'),
  loudnorm('预设 loudnorm', 'loudnorm=I=-16:LRA=11:TP=-1.5'),
  custom('自定义参数'),
  ;

  final String title;
  final String param;
  const AudioNormalization(this.title, [this.param = '']);

  static String getTitleFromConfig(String config) => switch (config) {
    '0' => disable.title,
    '1' => dynaudnorm.title,
    '2' => loudnorm.title,
    _ => config,
  };

  static String getParamFromConfig(String config) => switch (config) {
    '0' => disable.param,
    '1' => dynaudnorm.param,
    '2' => loudnorm.param,
    _ => config,
  };

  static final loudnormRegExp = RegExp('loudnorm=([^,]+)');

  static bool validMeasurements(Volume volume) =>
      volume.measuredI >= -99 &&
      volume.measuredI < 0 &&
      volume.measuredTp >= -99 &&
      volume.measuredTp <= 99 &&
      volume.measuredLra >= 0 &&
      volume.measuredLra <= 50 &&
      volume.measuredThreshold >= -99 &&
      volume.measuredThreshold < 0;

  static String parse(Volume? volume, String param) {
    if (volume != null && volume.isNotEmpty) {
      return param.replaceFirstMapped(
        loudnormRegExp,
        (match) {
          final config = <String, num>{};
          for (final item in match.group(1)!.split(':')) {
            final parts = item.split('=');
            final value = parts.length == 2 ? num.tryParse(parts[1]) : null;
            if (value == null) return match.group(0)!;
            config[parts.first.toLowerCase()] = value;
          }
          return 'loudnorm=${volume.format(config)}';
        },
      );
    } else {
      return param.replaceFirst(
        loudnormRegExp,
        AudioNormalization.getParamFromConfig(Pref.fallbackNormalization),
      );
    }
  }
}

mixin TvAudioSettings on PlaybackPublisher implements Playback {
  Volume? measurements;
  void Function()? onAudioSettingsChanged;

  void watchTvAudioSettings() {
    final subscription = GStorage.setting.watch().listen((event) {
      switch (event.key) {
        case SettingBoxKey.playerVolume:
        case SettingBoxKey.tvMultichannelDb:
        case SettingBoxKey.audioNormalization:
        case SettingBoxKey.fallbackNormalization:
          (onAudioSettingsChanged ?? refreshTvAudio)();
      }
    });
    release.add(subscription.cancel);
    refreshTvAudio();
  }

  void refreshTvAudio() {
    final percent = Pref.playerVolume;
    final volume = percent.isFinite ? percent.clamp(0, 300) / 100 : 0.0;
    var gain = volume * volume * volume;
    final mode = Pref.audioNormalization;
    final measurement = measurements;
    var leveling = false;
    double? measuredGain;
    if (mode == '1') {
      leveling = true;
      if (measurement != null && AudioNormalization.validMeasurements(measurement)) {
        measuredGain = math.pow(10, (-18 - measurement.measuredI) / 20).toDouble();
      }
    } else if (mode != '0') {
      if (measurement != null &&
          AudioNormalization.validMeasurements(measurement)) {
        final target = mode == '2' ? -16 : -18;
        final db = math.min(
          target - measurement.measuredI,
          -2 - measurement.measuredTp,
        );
        gain *= math.pow(10, db / 20);
      } else {
        leveling = Pref.fallbackNormalization != '0';
      }
    }
    updateTvAudio(gain, leveling: leveling, measuredGain: measuredGain);
  }

  void updateTvAudio(double gain, {required bool leveling, double? measuredGain});
}

mixin AudioNormalizationMixin {
  bool get enableAudioNormalization =>
      (isTelevision || Platform.isAndroid) && Pref.audioNormalization != '0';

  String _normalizationFilter(Volume? volume) {
    if (!enableAudioNormalization) return '';
    final param = AudioNormalization.getParamFromConfig(
      Pref.audioNormalization,
    );
    return AudioNormalization.parse(volume, param);
  }

  TvAudioSettings? _tvPlayer;

  void applyTvAudioSettings() {
    _tvPlayer?.refreshTvAudio();
  }

  static const _kNormalizationKey = 'lavfi-complex';

  Map<String, String>? audioFilterExtras(
    Volume? volume, {
    Map<String, String>? map,
  }) {
    if (isTelevision) {
      _tvPlayer?.measurements = volume;
      applyTvAudioSettings();
      return map;
    }
    var audioNormalization = _normalizationFilter(volume);
    if (audioNormalization.isEmpty) return map;
    audioNormalization = '"[aid1] $audioNormalization [ao]"';
    if (map != null) {
      map[_kNormalizationKey] = audioNormalization;
      return map;
    }
    return {_kNormalizationKey: audioNormalization};
  }

  String? _alimiter;

  /// mpv 的 volume 属性是三次方曲线（`gain = (volume / 100) ^ 3`），且这层
  /// 增益直接乘在 PCM 样值上：200% 就是 8 倍（+18dB），300% 是 27 倍
  /// （+28.6dB）。B 站音频峰值本就接近满刻度，放大后越过 0dBFS 被硬削波，
  /// 听感就是粗糙、发闷、带毛刺。
  ///
  /// 这里让 mpv 的 volume 恒 <= 100，把 >100% 的增益挪进 af 滤镜链，用
  /// alimiter 自身的 level_in 放大、再限幅在 0dBFS 以内。增益按 mpv 原来的
  /// 三次方曲线换算，听感响度与旧版一致，只是不再破音。
  ///
  /// 只用 alimiter 是因为 Android 版 media_kit 自带的 libmpv 只编进了
  /// alimiter / aresample / equalizer / dynaudnorm / loudnorm 几个音频滤镜，
  /// 没有 libavfilter 的 volume 滤镜，用它会导致整条音频链初始化失败（静音）。
  ///
  /// mpv 的 af 链作用在 lavfi-complex（音频归一化）之后、实际输出之前
  /// （见 mpv 手册 --lavfi-complex 一节），两层互不冲突。
  ///
  /// [volume] 为线性倍数，1.0 即 100%
  Future<void>? setVolumeCapped(Playback? player, double volume) {
    assert(volume >= 0);
    if (player == null) return null;
    if (isTelevision) {
      if (player is! TvAudioSettings) return null;
      if (!identical(_tvPlayer, player)) {
        _tvPlayer?.onAudioSettingsChanged = null;
        _tvPlayer = player;
        player.onAudioSettingsChanged = applyTvAudioSettings;
        player.release.add(() async {
          player.onAudioSettingsChanged = null;
          if (identical(_tvPlayer, player)) _tvPlayer = null;
        });
      }
      applyTvAudioSettings();
      return null;
    }
    if (tvBuild || player is! LegacyPlayback) return null;
    final boost = _boostAf(volume);
    if (boost == null) {
      if (_alimiter != null) {
        player.native.setProperty('af', '');
        _alimiter = null;
      }
      return player.setVolume(volume * 100);
    } else {
      // 拖动音量时增益连续变化，重建滤镜链开销偏大，
      // 增益按 0.5dB 取整，值未变化时跳过
      if (_alimiter != boost) {
        player.native.setProperty('af', boost);
        _alimiter = boost;
      }
      return player.setVolume(100);
    }
  }

  /// [volume] > 1.0 时返回防削波的增益滤镜串，否则返回 null。
  ///
  /// level=0 关闭 alimiter 的自动电平（不做归一化），limit=1 即 0dBFS。
  static String? _boostAf(double volume) {
    if (volume <= 1.0) return null;
    // mpv 的音量是三次方曲线：gain = v^3
    final db = (60 * math.log(volume) / math.ln10 * 2).round() / 2;
    final gain = math.pow(10, db / 20).toDouble();
    return 'alimiter=level_in=${gain.toStringAsFixed(3)}:limit=1:level=0';
  }
}
