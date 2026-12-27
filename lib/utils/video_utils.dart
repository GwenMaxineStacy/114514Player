import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart'
    as live;
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

typedef TvLiveSelection = ({int stream, int format, int codec, int url});

typedef TvVideoQuality = ({
  int id,
  int width,
  int height,
  TvDynamicRange range,
});

extension TvVideoTrack on VideoItem {
  TvVideoQuality get tvQuality => (
    id: id,
    width: width ?? 0,
    height: height ?? 0,
    range: TvDynamicRange.of(id, codecs!),
  );

  String get tvQualityLabel {
    final track = tvQuality;
    final size = TvResolution.of(width, height, quality: id);
    final fps = VideoUtils._videoFps(this);
    final rate = fps.isFinite ? fps.round() : 0;
    return [
      if (size != null) size.label,
      if (track.range != .sdr) id == 129 ? 'HDR Vivid' : track.range.label,
      if (rate > 0) '${rate}帧',
    ].join(' ');
  }
}

class TvQualitySession {
  int? _videoId;
  TvVideoQuality? _quality;
  int? _audioId;
  VideoDecodeFormatType? _codec;
  int? _playingAudioId;

  void change({
    required VideoItem playing,
    required int videoId,
    required int? audioId,
    required VideoDecodeFormatType codec,
    TvVideoQuality? quality,
  }) {
    if (quality != null || videoId != playing.id) {
      _videoId = videoId;
      _quality = quality;
      _codec = null;
    } else if (!codec.codes.any(playing.codecs!.startsWith)) {
      _videoId = playing.id;
      _quality = playing.tvQuality;
      _codec = codec;
    }
    if (audioId != _playingAudioId) _audioId = audioId;
  }

  VideoItem selectVideo(List<VideoItem> videos, {int? quality}) {
    final target = quality ?? _videoId;
    final matches = videos.where((video) => video.id == target);
    final selected = matches.where((video) => video.tvQuality == _quality);
    if (selected.isEmpty) {
      return matches.firstOrNull ?? videos.firstWhere(VideoUtils._automatic);
    }
    final codec = _codec;
    if (codec == null) return selected.first;
    return selected.firstWhere(
      (video) => tvBaseCodec(video.codecs!) == codec,
      orElse: () => selected.first,
    );
  }

  AudioItem? selectAudio(List<AudioItem>? audios, {bool preferDolby = false}) {
    final audio =
        audios?.where((item) => item.id == _audioId).firstOrNull ??
        (preferDolby ? audios?.where(isDolby).firstOrNull : null) ??
        audios?.firstOrNull;
    _playingAudioId = audio?.id;
    return audio;
  }

  static bool isDolby(AudioItem item) =>
      item.id == AudioQuality.dolby_30250.code ||
      item.id == AudioQuality.dolby_30255.code;

  static AudioItem? fallbackAudio(List<AudioItem>? tracks, int? selected) {
    if (tracks == null ||
        !tracks.any((item) => item.id == selected && isDolby(item))) {
      return null;
    }
    return tracks
        .where((item) => const {30280, 30232, 30216}.contains(item.id))
        .firstOrNull;
  }
}

(String userAgent, String? referer) playerHeaders(bool grpc) {
  if (grpc) return const (Constants.userAgentApp, null);
  return const (BrowserUa.pc, HttpString.baseUrl);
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
    return uri != null &&
        uri.host != _proxyTf &&
        uri.queryParameters['os'] != 'mcdn';
  }

  static bool _isPeer(String url) {
    final uri = Uri.parse(url);
    return uri.host == _proxyTf ||
        uri.host.contains('.mcdn.') ||
        uri.host.endsWith('.szbdyd.com') ||
        uri.queryParameters['os'] == 'mcdn' ||
        _mCdnTfRegex.hasMatch(url);
  }

  static String tvDashVideoUrl(Iterable<String> urls, CDNService service) {
    // Use the signed URL supplied for this host, including its original query.
    final direct = urls.where(isDirectCdn);
    return direct.firstWhere(
      (url) => Uri.parse(url).host == service.host,
      orElse: () =>
          direct.firstOrNull ??
          urls.firstWhere((url) => !_isPeer(url), orElse: () => urls.first),
    );
  }

  static Map<String, List<String>> tvDashBackups(
    Map<String, List<String>> tracks, {
    String? primaryVideo,
  }) {
    final result = <String, List<String>>{};
    for (final MapEntry(key: primary, value: urls) in tracks.entries) {
      if (!isStreamUrl(primary)) continue;
      final hosts = {if (!_isPeer(primary)) Uri.parse(primary).host};
      final preferred = <String>[];
      final sameHost = <String>[];
      final peers = <String>[];
      for (final url in urls.toSet()) {
        if (url == primary || !isStreamUrl(url)) continue;
        // Keep each signed URL byte-for-byte, including query escape casing.
        if (_isPeer(url)) {
          peers.add(url);
        } else if (hosts.add(Uri.parse(url).host)) {
          preferred.add(url);
        } else {
          sameHost.add(url);
        }
      }
      final backups = [...preferred, ...sameHost, ...peers];
      // A direct video can serve separate ranges even without a backup URL.
      if (backups.isNotEmpty ||
          (primary == primaryVideo && !_isPeer(primary))) {
        result[primary] = backups;
      }
    }
    return result;
  }

  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
  }) {
    defaultCDNService ??= cdnService;
    if (isTelevision && defaultCDNService == CDNService.backupUrl) {
      return tvDashVideoUrl(urls, defaultCDNService);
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
          return uri
              .replace(host: defaultCDNService.host, port: 443)
              .toString();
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
              .replace(
                host: defaultCDNService.host ?? CDNService.ali.host,
                port: 443,
              )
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
    final fps = parseFrameRate(video.frameRate);
    if (fps > 0) return fps;
    return video.quality == VideoQuality.high108060 ||
            video.quality == VideoQuality.high72060
        ? 60
        : 0;
  }

  // Treat 59.937, 60000/1001 and 60 as the same frame-rate class.
  static int _fpsClass(double fps) => fps.round();

  // Bind approval to the exact rendition, never to a QN or codec shared
  // across outputs. A fresh query replaces any previous decision.
  static final _vividApproved = Expando<bool>();

  static bool _automatic(VideoItem video) =>
      video.id != 129 || _vividApproved[video] == true;

  static Future<void> filterTvHdr(
    PlayUrlModel data,
    Future<TvHdrSupport> Function(List<Map<String, Object>>) query, {
    required bool enabled,
  }) async {
    final videos = data.dash!.video!;
    final candidates = <VideoItem>[];
    final tracks = <Map<String, Object>>[];
    for (final video in videos) {
      final codec = video.codecs!;
      final range = TvDynamicRange.of(video.id, codec);
      if (range == .sdr) continue;
      candidates.add(video);
      final mime = switch (VideoDecodeFormatType.fromString(codec)) {
        .AVC => 'video/avc',
        .HEVC => 'video/hevc',
        .AV1 => 'video/av01',
        .DVH1 => 'video/dolby-vision',
      };
      tracks.add({
        'qn': video.id,
        'mime': range == .vision ? 'video/dolby-vision' : mime,
        'codec': codec,
        'width': ?video.width,
        'height': ?video.height,
        'fps': _videoFps(video),
      });
    }
    if (tracks.isEmpty) return;
    final support = enabled ? await query(tracks) : const TvHdrSupport();
    final excluded = <VideoItem>{};
    final manual = <VideoItem>[];
    for (final (index, track) in candidates.indexed) {
      final approved = support.approves(index, track.id);
      if (track.id == 129) {
        _vividApproved[track] = approved;
        if (enabled && !approved) manual.add(track);
      }
      if (!approved) excluded.add(track);
    }
    if (excluded.isEmpty) return;
    videos.removeWhere(excluded.contains);
    // An empty list triggers the controller's SDR request for HDR-only
    // manifests. Never start an unverified Vivid stream as a last resort.
    if (videos.isNotEmpty) videos.addAll(manual);
    final changed = excluded.map((item) => item.id).toSet();
    data.supportFormats?.removeWhere((format) {
      if (!changed.contains(format.quality)) return false;
      final codecs = [
        for (final video in videos)
          if (video.id == format.quality) video.codecs!,
      ];
      format.codecs = codecs;
      return codecs.isEmpty;
    });
  }

  /// Prefer a codec within each quality, then start on the highest usable
  /// track. Keep every track available for the playback menu.
  static Future<void> checkTvDecoderRates(
    List<VideoItem> videos,
    Future<Map<String, double>> Function(int, int) readRates, {
    TvCodecPreferences preferences = const {},
  }) async {
    final groups = <(int, int, int, int, TvDynamicRange), List<int>>{};
    for (final (index, video) in videos.indexed) {
      if (!_automatic(video)) continue;
      final key = (
        video.id,
        video.width ?? 0,
        video.height ?? 0,
        _fpsClass(_videoFps(video)),
        TvDynamicRange.of(video.id, video.codecs!),
      );
      (groups[key] ??= []).add(index);
    }
    int? automaticIndex;
    for (final entry in groups.entries) {
      final indices = entry.value;
      if (indices.length == 1 &&
          (automaticIndex != null || videos.length == 1)) {
        continue;
      }
      final (id, width, height, fps, range) = entry.key;
      final tier = TvResolution.of(width, height, quality: id);
      final options = <VideoDecodeFormatType, int>{};
      for (final index in indices) {
        options[tvBaseCodec(videos[index].codecs!)] ??= index;
      }
      final selected = preferences[(tier, tvFrameRate(fps.toDouble()), range)];
      final rates =
          options.containsKey(selected) ||
              width <= 0 ||
              height <= 0 ||
              range == TvDynamicRange.vision
          ? const <String, double>{}
          : await readRates(width, height);
      final preferred = tvPreferredCodec(
        tvCodecOrder.where(options.containsKey),
        rates,
        _videoFps(videos[indices.first]),
        override: selected,
      );
      final index = options[preferred];
      if (index != null && index != indices.first) {
        final track = videos[index];
        videos[index] = videos[indices.first];
        videos[indices.first] = track;
      }
      // Dolby Vision has already passed the native profile and display check.
      // Its base codec may have different limits from the Dolby decoder.
      if (preferred != null && tvDecoderRate(preferred, rates) != 0) {
        automaticIndex ??= indices.first;
      }
    }
    if (automaticIndex != null && automaticIndex > 0) {
      videos.insert(0, videos.removeAt(automaticIndex));
    }
  }

  static double parseFrameRate(String? raw) {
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

  static VideoDecodeFormatType? _codecType(String? name) {
    final codec = switch (name?.toLowerCase()) {
      'av1' => 'av01',
      'hevc' => 'hev1',
      'avc' => 'avc1',
      final value => value ?? '',
    };
    return VideoDecodeFormatType.values
        .where(
          (type) => type.codes.any(codec.startsWith),
        )
        .firstOrNull;
  }

  static int _codecRank(String? name, List<VideoDecodeFormatType> preferred) {
    final codec = _codecType(name);
    if (codec == null) return 0;
    final index = preferred.indexOf(codec);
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

  static Iterable<(CodecItem, TvLiveSelection)> _liveSources(
    List<live.Stream> streams,
  ) sync* {
    for (final (i, stream) in streams.indexed) {
      for (final (j, format) in stream.format.indexed) {
        for (final (k, item) in format.codec.indexed) {
          if (item.currentQn.code <= 0 || item.baseUrl.trim().isEmpty) continue;
          final urlIndex = item.urlInfo.indexWhere(
            (url) =>
                isStreamUrl(url.host) &&
                isStreamUrl(url.host + item.baseUrl + url.extra),
          );
          if (urlIndex >= 0) {
            yield (item, (stream: i, format: j, codec: k, url: urlIndex));
          }
        }
      }
    }
  }

  static TvLiveSelection? selectTvLive(
    List<live.Stream> streams,
    List<VideoDecodeFormatType> preferred, {
    LiveQuality? requested,
  }) => _bestLive(_liveSources(streams), preferred, requested)?.$2;

  static (CodecItem, TvLiveSelection)? _bestLive(
    Iterable<(CodecItem, TvLiveSelection)> sources,
    List<VideoDecodeFormatType> preferred,
    LiveQuality? requested,
  ) {
    (CodecItem, TvLiveSelection)? best;
    for (final source in sources) {
      if (best == null ||
          _betterLive(source.$1, best.$1, preferred, requested)) {
        best = source;
      }
    }
    return best;
  }

  static Future<TvLiveSelection?> selectTvLiveForDevice(
    List<live.Stream> streams,
    Future<Map<String, double>> Function(int, int) readRates, {
    required TvCodecPreferences preferences,
    LiveQuality? requested,
  }) async {
    final sources = _liveSources(streams).toList();
    TvLiveSelection? fallback;
    while (sources.isNotEmpty) {
      final (track, best) = _bestLive(sources, tvCodecOrder, requested)!;
      fallback ??= best;
      final tier =
          TvResolution.of(track.width, track.height) ??
          switch (track.currentQn.code) {
            20000 || 25000 => TvResolution.uhd4k,
            15000 => TvResolution.qhd,
            _ => null,
          };
      if (tier == null) return best;
      final fps = parseFrameRate(track.frameRate);
      final options = <VideoDecodeFormatType, TvLiveSelection>{};
      bool sameTier(CodecItem item) =>
          item.currentQn == track.currentQn &&
          item.width == track.width &&
          item.height == track.height &&
          _fpsClass(parseFrameRate(item.frameRate)) == _fpsClass(fps);
      for (final (item, source) in sources) {
        if (!sameTier(item)) continue;
        final codec = _codecType(item.codecName);
        if (codec != null) options[codec] ??= source;
      }
      if (options.isEmpty) return best;
      final selected =
          preferences[(tier, tvFrameRate(fps), TvDynamicRange.sdr)];
      if (options.containsKey(selected)) return options[selected];
      final rates = await readRates(
        track.width ?? tier.width,
        track.height ?? tier.height,
      );
      final codec = tvPreferredCodec(
        tvCodecOrder.where(options.containsKey),
        rates,
        fps,
      );
      if (codec == null) return best;
      if (requested == track.currentQn || tvDecoderRate(codec, rates) != 0) {
        return options[codec];
      }
      sources.removeWhere((source) => sameTier(source.$1));
    }
    return fallback;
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
    final fps = _fpsClass(parseFrameRate(item.frameRate)).compareTo(
      _fpsClass(parseFrameRate(best.frameRate)),
    );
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
            final fps = _fpsClass(_videoFps(right)).compareTo(
              _fpsClass(_videoFps(left)),
            );
            if (fps != 0) return fps;
            // HDR filtering removes unsupported Dolby profiles before playback.
            final leftVision = left.tvQuality.range == .vision;
            final rightVision = right.tvQuality.range == .vision;
            if (leftVision != rightVision) return leftVision ? -1 : 1;
            final quality = right.id.compareTo(left.id);
            if (quality != 0) return quality;
            final codec = _codecRank(
              right.codecs,
              preferred,
            ).compareTo(_codecRank(left.codecs, preferred));
            if (codec != 0) return codec;
            return (right.bandWidth ?? 0).compareTo(left.bandWidth ?? 0);
          });
    final selected = <(TvVideoQuality, VideoDecodeFormatType), VideoItem>{};
    for (final video in videos) {
      final key = (video.tvQuality, tvBaseCodec(video.codecs!));
      final track = selected.putIfAbsent(key, () => video);
      if (identical(track, video) ||
          track.codecs != video.codecs ||
          track.bandWidth != video.bandWidth) {
        continue;
      }
      // A shared quality/codec alone does not guarantee identical media bytes.
      final paths = track.playUrls
          .where(isDirectCdn)
          .map((url) => Uri.parse(url).path)
          .toSet();
      if (video.playUrls
          .where(isDirectCdn)
          .any(
            (url) => paths.contains(Uri.parse(url).path),
          )) {
        track.backupUrl = {
          ...track.playUrls,
          ...video.playUrls,
        }.skip(1).toList();
      }
    }
    dash.video = selected.values.toList();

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
