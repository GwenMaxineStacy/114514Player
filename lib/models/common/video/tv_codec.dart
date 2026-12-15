import 'dart:math' as math;

import 'package:PiliPlus/models/common/video/video_decode_type.dart';

enum TvResolution {
  uhd8k(7680, 4320, '8K'),
  uhd4k(3840, 2160, '4K'),
  qhd(2560, 1440, '1440P'),
  fullHd(1920, 1080, '1080P'),
  hd(1280, 720, '720P'),
  sd(854, 480, '480P'),
  low(640, 360, '360P'),
  tiny(426, 240, '240P');

  const TvResolution(this.width, this.height, this.label);

  final int width;
  final int height;
  final String label;

  static TvResolution? of(int? width, int? height, {int? quality}) {
    final w = width ?? 0;
    final h = height ?? 0;
    if (w > 0 && h > 0) {
      // Use both axes, so portrait videos and cropped widescreen movies
      // share the preferences of their landscape counterparts.
      final short = math.min(w, h);
      final long = math.max(w, h);
      // Match the nearest standard frame, preserving the limiting axis
      // for cropped films and square videos. Ties use the lower tier.
      final extent = math.max(long * 9, short * 16);
      var nearest = tiny;
      var distance = (extent - nearest.height * 16).abs();
      for (final tier in values.reversed.skip(1)) {
        final delta = (extent - tier.height * 16).abs();
        if (delta >= distance) break;
        nearest = tier;
        distance = delta;
      }
      return nearest;
    }
    return switch (quality) {
      127 => uhd8k,
      120 => uhd4k,
      116 || 112 || 100 || 80 => fullHd,
      74 || 64 => hd,
      32 => sd,
      16 => low,
      6 => tiny,
      _ => null,
    };
  }
}

const tvCodecOrder = <VideoDecodeFormatType>[.AVC, .HEVC, .AV1];

enum TvDynamicRange {
  sdr('SDR'),
  hdr('HDR'),
  vision('杜比视界');

  const TvDynamicRange(this.label);
  final String label;

  static TvDynamicRange of(int quality, String codec) {
    if (quality == 126 ||
        VideoDecodeFormatType.DVH1.codes.any(codec.startsWith)) {
      return vision;
    }
    return quality == 125 || quality == 129 ? hdr : sdr;
  }
}

// The final row covers streams with no declared fps and unusual frame rates.
const tvFrameRates = [60, 30, 24, 25, 50, 48, 90, 120, 0];
typedef TvCodecProfile = (TvResolution, int, TvDynamicRange);
typedef TvCodecPreferences = Map<TvCodecProfile, VideoDecodeFormatType>;

int tvFrameRate(double fps) {
  final rounded = fps.round();
  return tvFrameRates.contains(rounded) ? rounded : 0;
}

String tvProfileKey(TvCodecProfile profile) {
  final (tier, fps, range) = profile;
  return '${tier.height}/$fps/${range.name}';
}

TvCodecPreferences readTvCodecs(Object? raw) {
  if (raw is! Map || raw.isEmpty) return {};
  final codecs = {for (final codec in tvCodecOrder) codec.name: codec};
  final result = <TvCodecProfile, VideoDecodeFormatType>{};
  for (final tier in TvResolution.values) {
    final previous = raw['${tier.height}'];
    for (final fps in tvFrameRates) {
      for (final range in TvDynamicRange.values) {
        final profile = (tier, fps, range);
        final codec = codecs[raw[tvProfileKey(profile)] ?? previous];
        if (codec != null) result[profile] = codec;
      }
    }
  }
  return result;
}

VideoDecodeFormatType tvBaseCodec(String name) {
  final codec = VideoDecodeFormatType.fromString(name);
  if (codec != .DVH1) return codec;
  if (name.startsWith('dav1')) return .AV1;
  if (name.startsWith('dva1') || name.startsWith('dvav')) return .AVC;
  return .HEVC;
}

class TvHdrSupport {
  const TvHdrSupport({
    this.hdr = false,
    this.hdrVivid = false,
    this.dolbyVision = false,
    this.supported = const {},
  });

  final bool hdr;
  final bool hdrVivid;
  final bool dolbyVision;
  final Set<int> supported;

  bool approves(int index, int qn) =>
      supported.contains(index) && (qn != 129 || hdrVivid);
}

/// Null means the device has no measurement for this codec. Zero means
/// the decoder explicitly does not support the requested dimensions.
double? tvDecoderRate(VideoDecodeFormatType codec, Map<String, double> rates) =>
    switch (codec) {
      .AVC => rates['video/avc'],
      .HEVC => rates['video/hevc'],
      .AV1 => rates['video/av01'],
      .DVH1 => rates['video/dolby-vision'],
    };

VideoDecodeFormatType? tvPreferredCodec(
  Iterable<VideoDecodeFormatType> available,
  Map<String, double> rates,
  double fps, {
  VideoDecodeFormatType? override,
}) {
  if (override != null && available.contains(override)) return override;
  // A missing benchmark can still mean a capable decoder. A reported zero
  // means no decoder accepts the dimensions, so try the remaining formats.
  final candidates = available.where((codec) => tvDecoderRate(codec, rates) != 0);
  final first = candidates.firstOrNull ?? available.firstOrNull;
  if (first == null) return null;
  final preferredRate = tvDecoderRate(first, rates);
  if (preferredRate == null ||
      preferredRate > 0 && preferredRate >= fps * 0.9) {
    return first;
  }
  for (final codec in candidates.skip(1)) {
    final speed = tvDecoderRate(codec, rates);
    if (speed != null && speed > 0 && speed >= fps) return codec;
  }
  return first;
}
