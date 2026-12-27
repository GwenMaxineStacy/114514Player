import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/services.dart';

/// A single Android mpv player shares its DASH session across seeks and PiP.
class MobileDash {
  static const channel = MethodChannel('piliplus/mobile_dash');
  bool _active = false;
  int _generation = 0;
  int? _lastBufferSecond;

  Future<Map<String, String>> open(NetworkSource source) async {
    final tracks = VideoUtils.tvDashBackups(
      source.dashBackupUrls,
      primaryVideo: source.videoSource,
    );
    if (tracks.isEmpty) {
      await close();
      return const {};
    }
    // mpv applies one network timeout to both tracks in an EDL. Keep a
    // single-source DASH audio track on the same transport as the video.
    final audio = source.audioSource;
    if (tracks.containsKey(source.videoSource) &&
        audio != null &&
        source.dashBackupUrls.containsKey(audio) &&
        VideoUtils.isStreamUrl(audio)) {
      tracks.putIfAbsent(audio, () => const []);
    }
    final generation = ++_generation;
    _active = true;
    _lastBufferSecond = null;
    Map<String, String>? urls;
    try {
      urls = await channel.invokeMapMethod<String, String>('open', {
        'tracks': tracks,
        'video': source.videoSource,
        'audio': audio,
        'bandwidth': source.videoBandwidth,
        'ua': BrowserUa.pc,
        'referer': HttpString.baseUrl,
      });
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    } finally {
      if (generation == _generation) _active = urls?.isNotEmpty ?? false;
    }
    if (generation != _generation) return const {};
    return urls ?? const {};
  }

  void updateBuffer(Duration remaining) {
    if (!_active || _lastBufferSecond == remaining.inSeconds) return;
    _lastBufferSecond = remaining.inSeconds;
    channel.invokeMethod<void>('buffer', {
      'ms': remaining.isNegative ? 0 : remaining.inMilliseconds,
    }).ignore();
  }

  Future<void> close() async {
    if (!_active) return;
    ++_generation;
    _active = false;
    try {
      await channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // The engine has detached and already closed the listener.
    }
  }
}
