import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart'
    as live;
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

class TvQualitySession {
  int? _videoId;
  int? _audioId;
  VideoDecodeFormatType? _codec;
  int? _playingAudioId;

  void change({
    required VideoItem playing,
    required int videoId,
    required int? audioId,
    required VideoDecodeFormatType codec,
  }) {
    if (videoId != playing.id) _videoId = videoId;
    if (audioId != _playingAudioId) _audioId = audioId;
    if (!codec.codes.any(playing.codecs!.startsWith)) _codec = codec;
  }

  VideoItem selectVideo(List<VideoItem> videos, {int? quality}) {
    final target = quality ?? _videoId;
    final matches = videos.where((video) => video.id == target);
    final candidates = matches.isEmpty ? videos : matches;
    final codec = _codec;
    if (codec == null) return candidates.first;
    return candidates.firstWhere(
      (video) =>
          video.id == candidates.first.id &&
          codec.codes.any(video.codecs!.startsWith),
      orElse: () => candidates.first,
    );
  }

  AudioItem? selectAudio(List<AudioItem>? audios) {
    final audio =
        audios?.where((item) => item.id == _audioId).firstOrNull ??
        audios?.firstOrNull;
    _playingAudioId = audio?.id;
    return audio;
  }
}

abstract final class VideoUtils {
  static CDNService cdnService = Pref.defaultCDNService;
  static String? liveCdnUrl = Pref.liveCdnUrl;
  static bool disableAudioCDN = Pref.disableAudioCDN;

  static const _proxyTf = 'proxy-tf-all-ws.bilivideo.com';

  static final _mirrorRegex = RegExp(
    r'^https?://(?:upos-\w+-(?!302)\w+|(?:upos|proxy)-tf-[^/]+)\.(?:bilivideo|akamaized)\.(?:com|net)/upgcxcode',
  );

  static final _mCdnTfRegex = RegExp(
    r'^https?://(?:(?:(?:\d{1,3}\.){3}\d{1,3}|[^/]+\.mcdn\.bilivideo\.(?:com|cn|net))(?:\:\d{1,5})?/v\d/resource)',
  );

  static bool isDirectCdn(String url) {
    if (!_mirrorRegex.hasMatch(url)) return false;
    final uri = Uri.tryParse(url);
    return uri != null && uri.host != _proxyTf &&
        uri.queryParameters['os'] != 'mcdn';
  }

  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
  }) {
    defaultCDNService ??= cdnService;
    if (isTelevision && defaultCDNService == CDNService.backupUrl) {
      return urls.firstWhere(isDirectCdn, orElse: () => urls.first);
    }

    if (defaultCDNService == CDNService.baseUrl) {
      return urls.first;
    }

    if (defaultCDNService == CDNService.akamai &&
        !(isAudio && disableAudioCDN)) {
      // Akamai URLs have their own signature (e.g. hdnts). Replacing another
      // CDN's host preserves the wrong signature and results in HTTP 403.
      // Keep the API-provided URL intact, including its encoded query string.
      return urls.firstWhere(
        (url) => Uri.tryParse(url)?.host == CDNService.akamai.host,
        orElse: () => urls.first,
      );
    }

    String? mcdnTf;
    String? mcdnUpgcxcode;

    String last = '';
    for (final url in urls) {
      last = url;
      if (_mirrorRegex.hasMatch(url)) {
        final uri = Uri.parse(url);
        if (uri.queryParameters['os'] == 'mcdn') {
          // upos-sz-mirrorcoso1.bilivideo.com os=mcdn
          mcdnUpgcxcode = url;
        } else {
          if (defaultCDNService == CDNService.backupUrl ||
              (isAudio && disableAudioCDN)) {
            return url;
          }
          return uri.replace(host: defaultCDNService.host).toString();
        }
      }

      if (_mCdnTfRegex.hasMatch(url)) {
        mcdnTf = url;
        continue;
      }

      // upos-\w*-302.* & bcache & mcdn host but upgcxcode path
      if (url.contains('/upgcxcode/')) {
        mcdnUpgcxcode = url;
        continue;
      }

      // may be deprecated
      if (url.contains('szbdyd.com')) {
        final uri = Uri.parse(url);
        final hostname =
            uri.queryParameters['xy_usource'] ?? defaultCDNService.host;
        return uri
            .replace(scheme: 'https', host: hostname, port: 443)
            .toString();
      }

      if (kDebugMode) {
        debugPrint('unknown cdn type: $url');
      }
    }

    return mcdnUpgcxcode == null
        ? mcdnTf == null
              ? last
              : Uri(
                  scheme: 'https',
                  host: _proxyTf,
                  queryParameters: {'url': mcdnTf},
                ).toString()
        : Uri.parse(mcdnUpgcxcode)
              .replace(host: defaultCDNService.host ?? CDNService.ali.host)
              .toString();
  }

  static String getLiveCdnUrl(CodecItem e, {int index = 0}) {
    final urlInfo = e.urlInfo.getOrFirst(index);
    return (liveCdnUrl ?? urlInfo.host) + e.baseUrl + urlInfo.extra;
  }

  static bool isStreamUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        !url.contains(RegExp(r'\s'));
  }

  static double _videoFps(VideoItem video) {
    final fps = _fps(video.frameRate);
    if (fps > 0) return fps;
    return video.quality == VideoQuality.high108060 ||
            video.quality == VideoQuality.high72060
        ? 60
        : 0;
  }

  static double _fps(String? raw) {
    if (raw == null) return 0;
    final parts = raw.split('/');
    if (parts.length > 2) return 0;
    final numerator = double.tryParse(parts.first) ?? 0;
    final denominator = parts.length == 1
        ? 1
        : double.tryParse(parts.last) ?? 0;
    if (numerator <= 0 || denominator <= 0) return 0;
    final fps = numerator / denominator;
    return fps.isFinite && fps > 0 ? fps : 0;
  }

  static int _pixels(VideoItem video) {
    final width = video.width ?? 0;
    final height = video.height ?? 0;
    if (width > 0 && height > 0) return width * height;
    if (height > 0) return height * height * 16 ~/ 9;
    if (width > 0) return width * width * 9 ~/ 16;
    return switch (video.id) {
      127 => 7680 * 4320,
      120 => 3840 * 2160,
      116 || 112 || 100 || 80 => 1920 * 1080,
      74 || 64 => 1280 * 720,
      32 => 854 * 480,
      16 => 640 * 360,
      6 => 426 * 240,
      _ => 0,
    };
  }

  static int _codecRank(String? name, List<VideoDecodeFormatType> preferred) {
    final codec = switch (name) {
      'av1' => 'av01',
      'hevc' => 'hev1',
      'avc' => 'avc1',
      _ => name ?? '',
    };
    final index = preferred.indexWhere(
      (type) => type.codes.any(codec.startsWith),
    );
    return index < 0 ? 0 : preferred.length - index;
  }

  static bool _hasSource(BaseItem track) {
    final urls = track.playUrls.where(isStreamUrl).toList();
    if (track.id <= 0 || urls.isEmpty) return false;
    track
      ..baseUrl = urls.first
      ..backupUrl = urls.skip(1).toList();
    return true;
  }

  static void prepareTvDurl(PlayUrlModel data) {
    final segments = data.durl;
    if (segments == null || segments.isEmpty) return;
    for (final segment in segments) {
      final urls = segment.playUrls.where(isStreamUrl).toList();
      if (urls.isEmpty || (segments.length > 1 && (segment.length ?? 0) <= 0)) {
        data.durl = null;
        return;
      }
      segment
        ..url = urls.first
        ..backupUrl = urls.skip(1).toList();
    }
    data.quality ??= 0;
  }

  static ({int stream, int format, int codec, int url})? selectTvLive(
    List<live.Stream> streams,
    List<VideoDecodeFormatType> preferred, {
    LiveQuality? requested,
  }) {
    CodecItem? best;
    ({int stream, int format, int codec, int url})? selection;
    for (final (streamIndex, stream) in streams.indexed) {
      for (final (formatIndex, format) in stream.format.indexed) {
        for (final (codecIndex, item) in format.codec.indexed) {
          if (item.currentQn.code <= 0 || item.baseUrl.trim().isEmpty) continue;
          final urlIndex = item.urlInfo.indexWhere(
            (url) =>
                isStreamUrl(url.host) &&
                isStreamUrl(url.host + item.baseUrl + url.extra),
          );
          if (urlIndex < 0) continue;
          if (best == null || _betterLive(item, best, preferred, requested)) {
            best = item;
            selection = (
              stream: streamIndex,
              format: formatIndex,
              codec: codecIndex,
              url: urlIndex,
            );
          }
        }
      }
    }
    return selection;
  }

  static bool _betterLive(
    CodecItem item,
    CodecItem best,
    List<VideoDecodeFormatType> preferred,
    LiveQuality? requested,
  ) {
    if (item.currentQn != best.currentQn) {
      if (item.currentQn == requested) return true;
      if (best.currentQn == requested) return false;
    }
    final pixels = (item.width ?? 0) * (item.height ?? 0);
    final bestPixels = (best.width ?? 0) * (best.height ?? 0);
    if (pixels > 0 && bestPixels > 0) {
      if (pixels != bestPixels) return pixels > bestPixels;
    } else if (item.currentQn != best.currentQn) {
      return item.currentQn.code > best.currentQn.code;
    }
    final fps = _fps(item.frameRate).compareTo(_fps(best.frameRate));
    if (fps != 0) return fps > 0;
    final codec = _codecRank(
      item.codecName,
      preferred,
    ).compareTo(_codecRank(best.codecName, preferred));
    if (codec != 0) return codec > 0;
    return item.currentQn.code > best.currentQn.code;
  }

  static void prepareTvDash(
    PlayUrlModel data,
    List<VideoDecodeFormatType> preferred, {
    Dash? supplement,
  }) {
    final dash = data.dash!;
    final videos =
        <VideoItem>[
            ...?dash.video,
            ...?supplement?.video,
          ]
          ..removeWhere((video) {
            final codec = video.codecs?.toLowerCase() ?? '';
            if (!VideoDecodeFormatType.values.any(
              (type) => type.codes.any(codec.startsWith),
            )) {
              return true;
            }
            video.codecs = codec;
            return !_hasSource(video);
          })
          ..sort((left, right) {
            final resolution = _pixels(right).compareTo(_pixels(left));
            if (resolution != 0) return resolution;
            final fps = _videoFps(right).compareTo(_videoFps(left));
            if (fps != 0) return fps;
            final codec = _codecRank(
              right.codecs,
              preferred,
            ).compareTo(_codecRank(left.codecs, preferred));
            if (codec != 0) return codec;
            final quality = right.id.compareTo(left.id);
            if (quality != 0) return quality;
            return (right.bandWidth ?? 0).compareTo(left.bandWidth ?? 0);
          });
    final seen = <(int, VideoDecodeFormatType)>{};
    dash.video = videos.where((video) {
      return seen.add((
        video.id,
        VideoDecodeFormatType.fromString(video.codecs!),
      ));
    }).toList();

    final formats = {
      for (final item in data.supportFormats ?? <FormatItem>[])
        if (item.quality != null) item.quality!: item,
    };
    for (final id in dash.video!.availableVideoQualities) {
      formats.putIfAbsent(id, () => FormatItem(quality: id)).codecs = [
        for (final video in dash.video!)
          if (video.id == id) video.codecs!,
      ];
    }
    for (final format in formats.values) {
      final quality = VideoQuality.fromCode(format.quality!);
      format
        ..newDesc ??= format.displayDesc ?? quality.desc
        ..format ??= quality.shortDesc;
    }
    data.supportFormats = formats.values.toList();

    final audios =
        <AudioItem>[
            ...?dash.audio,
            ...?supplement?.audio,
          ]
          ..removeWhere((track) => !_hasSource(track))
          ..sort((left, right) {
            final rank = AudioQuality.fromCode(right.id).rank
                .compareTo(AudioQuality.fromCode(left.id).rank);
            if (rank != 0) return rank;
            return (right.bandWidth ?? 0).compareTo(left.bandWidth ?? 0);
          });
    final audioIds = <int>{};
    dash.audio = [
      for (final audio in audios)
        if (audioIds.add(audio.id)) audio..codecs ??= '',
    ];
  }

  static VideoDecodeFormatType selectCodec(
    Iterable<String> codecs,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    if (preferCodecs.isNotEmpty) {
      int bestIndex = preferCodecs.length;
      for (final e in codecs) {
        for (int i = 0; i < bestIndex; i++) {
          if (preferCodecs[i].codes.any(e.startsWith)) {
            bestIndex = i;
            if (bestIndex == 0) {
              return preferCodecs[0];
            }
            break;
          }
        }
      }
      if (bestIndex < preferCodecs.length) {
        return preferCodecs[bestIndex];
      }
    }
    return VideoDecodeFormatType.fromString(codecs.first);
  }

  static int _findAvailableVideoQuality(
    List<VideoItem> videoList,
    List<int>? acceptQuality,
    int preferQuality,
  ) {
    final highestVideoQa = videoList.first.id;
    if (preferQuality >= highestVideoQa) {
      return highestVideoQa;
    }

    if (acceptQuality != null && acceptQuality.isNotEmpty) {
      return acceptQuality.findTargetMedia((e) => e, preferQuality);
    }

    return videoList.findTargetMedia((e) => e.id, preferQuality).quality.code;
  }

  static (
    int targetQuality,
    FormatItem targetFormat,
    VideoDecodeFormatType targetDecode,
    VideoItem targetVideo,
  )
  findTargetVideo(
    List<VideoItem> videoList,
    int preferQuality,
    List<int>? acceptQuality,
    List<FormatItem> supportFormats,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    assert(videoList.isNotEmpty);

    final targetQuality = _findAvailableVideoQuality(
      videoList,
      acceptQuality,
      preferQuality,
    );

    final targetFormat = supportFormats.firstWhere(
      (e) => e.quality == targetQuality,
      orElse: () => supportFormats.first,
    );

    final targetDecode = VideoUtils.selectCodec(
      targetFormat.codecs!,
      preferCodecs,
    );

    final targetQaVideoList = videoList
        .where((e) => e.id == targetQuality)
        .toList();

    final targetVideo = targetQaVideoList.firstWhere(
      (e) => targetDecode.codes.any(e.codecs!.startsWith),
      orElse: () => targetQaVideoList.first,
    );

    return (targetVideo.id, targetFormat, targetDecode, targetVideo);
  }

  static AudioItem findTargetAudio(
    List<AudioItem> audioList,
    int preferQuality,
  ) {
    assert(audioList.isNotEmpty);

    final preferredRank = AudioQuality.fromCode(preferQuality).rank;
    return audioList.findTargetMedia(
      (audio) => AudioQuality.fromCode(audio.id).rank,
      preferredRank,
    );
  }
}
