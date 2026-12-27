import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/playurl.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

class _QualityPlayer extends Fake implements PlPlayerController {
  @override
  final showControls = RxBool(false);

  @override
  bool get darkVideoPage => false;
}

class _QualityIntro extends Fake implements UgcIntroController {
  @override
  final onStart = InternalFinalCallback<void>(callback: () {});
  @override
  final onDelete = InternalFinalCallback<void>(callback: () {});
}

class _QualityDetail extends Fake implements VideoDetailController {
  @override
  VoidCallback? onShowSettingSheet;

  @override
  bool get isFileSource => false;
  @override
  bool get isUgc => true;
  @override
  final data = _prepare([
    _video(126, 2160, 60, codec: 'dvh1'),
    _video(126, 1080, 24, codec: 'dvh1'),
    _video(129, 2160, 50, codec: 'hev1'),
  ]);
  @override
  VideoItem get firstVideo => data.dash!.video!.first;
  @override
  final currentVideoQa = Rxn<VideoQuality>(VideoQuality.dolbyVision);
}

Map<String, dynamic> _video(
  int id,
  int height,
  Object fps, {
  String codec = 'avc1',
  String url = 'https://video.test/play',
}) => {
  'id': id,
  'height': height,
  'width': height * 16 ~/ 9,
  'frame_rate': fps,
  'codecs': codec,
  'base_url': url,
};

Map<String, dynamic> _audio(int id, {int bandwidth = 0}) => {
  'id': id,
  'baseUrl': 'https://audio.test/$id',
  'bandwidth': bandwidth,
};

PlayUrlModel _prepare(
  List<Map<String, dynamic>> videos, {
  Map<String, dynamic> extra = const {},
  Dash? supplement,
}) {
  final data = PlayUrlModel.fromJson({
    'dash': {'video': videos, ...extra},
    'accept_quality': [129, 127, 116],
    'support_formats': [
      {
        'quality': 129,
        'codecs': ['av01'],
      },
    ],
  });
  VideoUtils.prepareTvDash(data, [.AVC, .HEVC], supplement: supplement);
  return data;
}

Map<String, dynamic> _live(
  int quality, {
  String codec = 'avc',
  Object fps = 30,
  List<String> hosts = const ['https://live.test'],
}) => {
  'current_qn': quality,
  'accept_qn': [30000, 10000, 400],
  'codec_name': codec,
  'fps': fps,
  'base_url': '/play',
  'url_info': [
    for (final host in hosts) {'host': host, 'extra': '?token=abc'},
  ],
};

Playurl _room(List<List<Map<String, dynamic>>> sources) => Playurl.fromJson({
  'stream': [
    for (final codecs in sources)
      {
        'format': [
          {'codec': codecs},
        ],
      },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TV rechecks Dolby tracks on output changes and fails closed', () async {
    const channel = MethodChannel('piliplus/media3');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var queries = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'hdrSupport');
      final tracks = call.arguments['tracks'] as List;
      expect(tracks, hasLength(2));
      expect(
        tracks.map((track) => track['mime']),
        everyElement('video/dolby-vision'),
      );
      expect(tracks.map((track) => track['width']), [3840, 1920]);
      expect(tracks.map((track) => track['height']), [2160, 1080]);
      expect(tracks.first['fps'], closeTo(60000 / 1001, 0.001));
      queries++;
      if (queries == 3) throw PlatformException(code: 'display_unavailable');
      return {
        'dolbyVision': true,
        'supported': [queries == 1 ? 1 : 0],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final expected in [1080, 2160, null]) {
      final data = _prepare([
        _video(126, 2160, '60000/1001', codec: 'dvh1.08.07'),
        _video(126, 1080, 24, codec: 'hvc1'),
        _video(80, 1080, 30),
      ]);
      await VideoUtils.filterTvHdr(data, TvMedia3.hdrSupport, enabled: true);
      final videos = data.dash!.video!;
      expect(videos.where((v) => v.id == 126).map((v) => v.height), [?expected]);
      expect(videos.where((video) => video.id == 80), hasLength(1));
    }
    expect(queries, 3);
  });

  test('TV distinguishes Vivid from identical HDR10 on legacy channels', () async {
    final data = _prepare([
      _video(129, 2160, 60, codec: 'hev1.2'),
      _video(125, 2160, 60, codec: 'hev1.2'),
    ]);
    await VideoUtils.filterTvHdr(data, (tracks) async {
      expect(tracks, hasLength(2));
      expect(tracks.first, {...tracks.last, 'qn': 129});
      expect(tracks.last['qn'], 125);
      expect(tracks.first['mime'], 'video/hevc');
      return const TvHdrSupport(hdr: true, supported: {0, 1});
    }, enabled: true);
    expect(
      data.dash!.video!.map((video) => video.id),
      [125, 129],
    );
    final videos = data.dash!.video!;
    await VideoUtils.checkTvDecoderRates(videos, (_, _) async => {'video/hevc': 0});
    final session = TvQualitySession();
    expect(session.selectVideo(videos).id, 125);
    expect(session.selectVideo(videos, quality: 129).id, 129);
  });

  test('Vivid rechecks output and keeps manual choice on channel failure', () async {
    const channel = MethodChannel('piliplus/media3');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final data = _prepare([
      _video(129, 2160, 60, codec: 'hev1'),
      _video(80, 1080, 30),
    ]);
    var available = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['tracks'].single['qn'], 129);
      if (!available) throw PlatformException(code: 'unavailable');
      return {'hdrVivid': true, 'supported': [0]};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final videos = data.dash!.video!;
    await VideoUtils.filterTvHdr(data, TvMedia3.hdrSupport, enabled: true);
    expect(TvQualitySession().selectVideo(videos).id, 129);
    available = false;
    await VideoUtils.filterTvHdr(data, TvMedia3.hdrSupport, enabled: true);
    expect(TvQualitySession().selectVideo(videos).id, 80);
    expect(TvQualitySession().selectVideo(videos, quality: 129).id, 129);
    await VideoUtils.filterTvHdr(data, TvMedia3.hdrSupport, enabled: false);
    expect(videos.single.id, 80);
  });

  test('Vivid alone without explicit approval triggers SDR fallback', () async {
    final data = _prepare([_video(129, 2160, 60, codec: 'hev1')]);
    await VideoUtils.filterTvHdr(
      data,
      (_) async => const TvHdrSupport(hdr: true, supported: {0}),
      enabled: true,
    );
    expect(data.dash!.video, isEmpty);
    expect(data.supportFormats!.any((item) => item.quality == 129), isFalse);
  });

  testWidgets('TV quality sheet shows complete Dolby and Vivid labels', (
    tester,
  ) async {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    isTelevision = true;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const tag = 'quality';
    Get.put<UgcIntroController>(_QualityIntro(), tag: tag);
    addTearDown(Get.reset);
    final header = GlobalKey<HeaderControlState>();
    await tester.pumpWidget(
      GetMaterialApp(
        home: HeaderControl(
          key: header,
          controller: _QualityPlayer(),
          videoDetailCtr: _QualityDetail(),
          heroTag: tag,
        ),
      ),
    );
    header.currentState!.showSetVideoQa();
    await tester.pumpAndSettle();
    for (final label in ['4K 杜比视界 60帧', '1080P 杜比视界 24帧', '4K HDR Vivid 50帧']) {
      final text = find.text(label);
      expect(text.hitTestable(), findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
    }
  });

  test('TV autoplay defaults on and respects an explicit opt-out', () async {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    isTelevision = true;
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    addTearDown(GStorage.setting.close);
    expect(Pref.autoPlayEnable, isTrue);
    await GStorage.setting.put(SettingBoxKey.autoPlayEnable, false);
    expect(Pref.autoPlayEnable, isFalse);
  });

  test('TV manual 1080p Dolby overrides automatic 4K Dolby at the same QN', () async {
    final data = _prepare([
      _video(126, 1080, '24000/1001', codec: 'dvh1.05.06'),
      _video(126, 2160, '60000/1001', codec: 'dvh1.05.09'),
    ]);
    await VideoUtils.filterTvHdr(data, (tracks) async {
      expect(tracks.map((track) => track['mime']), everyElement('video/dolby-vision'));
      expect(tracks.map((track) => track['width']), [3840, 1920]);
      expect(tracks.map((track) => track['fps']), [60000 / 1001, 24000 / 1001]);
      return const TvHdrSupport(dolbyVision: true, supported: {0, 1});
    }, enabled: true);
    final videos = data.dash!.video!;
    await VideoUtils.checkTvDecoderRates(
      videos,
      (_, _) async => fail('Dolby tracks already passed the profile check'),
    );
    final session = TvQualitySession();
    final automatic = session.selectVideo(videos);
    expect(automatic.tvQualityLabel, '4K 杜比视界 60帧');
    session.change(
      playing: automatic,
      videoId: 126,
      audioId: null,
      codec: .DVH1,
      quality: videos.singleWhere((track) => track.height == 1080).tvQuality,
    );
    expect(session.selectVideo(videos).tvQualityLabel, '1080P 杜比视界 24帧');
  });

  test('TV Vivid needs track approval even when HDR output is active', () async {
    for (final approved in [false, true]) {
      final data = _prepare([
        _video(129, 2160, 50, codec: 'hev1'),
        _video(125, 2160, 50, codec: 'hev1'),
        _video(120, 2160, 50),
      ]);
      await VideoUtils.filterTvHdr(data, (tracks) async {
        expect(tracks, hasLength(2));
        expect(tracks.first['mime'], 'video/hevc');
        return TvHdrSupport(hdr: true, hdrVivid: true, supported: {if (approved) 0, 1});
      }, enabled: true);
      expect(data.dash!.video!.map((track) => track.tvQualityLabel), [
        if (approved) '4K HDR Vivid 50帧',
        '4K HDR 50帧',
        '4K 50帧',
        if (!approved) '4K HDR Vivid 50帧',
      ]);
      expect(data.supportFormats!.any((item) => item.quality == 129), isTrue);
      final videos = data.dash!.video!;
      await VideoUtils.checkTvDecoderRates(videos, (_, _) async => {});
      final session = TvQualitySession();
      final playing = session.selectVideo(videos);
      expect(playing.id, approved ? 129 : 125);
      session.change(playing: playing, videoId: 129, audioId: null, codec: .HEVC);
      expect(session.selectVideo(videos).id, 129);
    }
  });

  test('TV labels omit only SDR and keep fractional frame rates', () {
    String label(int id, int height, Object fps) =>
        _prepare([_video(id, height, fps)]).dash!.video!.single.tvQualityLabel;
    expect(label(64, 720, 30), '720P 30帧');
    expect(label(80, 1080, '30000/1001'), '1080P 30帧');
    expect(label(80, 1080, 25), '1080P 25帧');
    expect(label(125, 2160, '60000/1001'), '4K HDR 60帧');
    expect(label(126, 1080, 30), '1080P 杜比视界 30帧');
    expect(label(129, 2160, 60), '4K HDR Vivid 60帧');
  });

  test('prefer supported Dolby Vision over Vivid at equal size and fps', () async {
    for (final vision in [true, false]) {
      final data = _prepare([
        _video(129, 2160, 60, codec: 'hev1'),
        _video(126, 2160, 60, codec: 'dvhe.05.06'),
      ]);
      await VideoUtils.filterTvHdr(data, (tracks) async {
        expect(tracks.first['mime'], 'video/dolby-vision');
        return TvHdrSupport(hdrVivid: true, supported: {if (vision) 0, 1});
      }, enabled: true);
      final videos = data.dash!.video!;
      await VideoUtils.checkTvDecoderRates(videos, (_, _) async => {});
      expect(TvQualitySession().selectVideo(videos).id, vision ? 126 : 129);
    }
  });

  test('TV filters each HDR and Dolby resolution independently', () async {
    for (final (id, codec) in [(126, 'dvhe.05.06'), (125, 'hev1')]) {
      final data = _prepare(
        [_video(id, 2160, 60, codec: codec)],
        supplement: Dash.fromJson({
          'video': [
            _video(id, 1080, 30, codec: codec),
            _video(id, 1080, 60, codec: codec),
          ],
        }, null),
      );
      await VideoUtils.filterTvHdr(data, (tracks) async {
        expect(tracks.map((track) => track['height']), [2160, 1080]);
        return const TvHdrSupport(supported: {1});
      }, enabled: true);
      final videos = data.dash!.video!;
      await VideoUtils.checkTvDecoderRates(videos, (_, _) async => {});
      expect(videos.single.frameRate, '60');
      expect(TvQualitySession().selectVideo(videos).height, 1080);
    }
  });

  test('TV manual quality and codec stay within resolution and range', () {
    final videos = _prepare([
      _video(120, 2160, 60, codec: 'dvhe'),
      _video(120, 1080, 60, codec: 'hev1'),
      _video(120, 1080, 60, codec: 'dvhe'),
      _video(120, 1080, 60, codec: 'dav1'),
    ]).dash!.video!;
    expect(videos.map((video) => video.tvQuality).toSet(), hasLength(3));
    final session = TvQualitySession();
    final target = videos.singleWhere(
      (video) => video.height == 1080 && video.codecs == 'dvhe',
    );
    expect(target.tvQualityLabel, '1080P 杜比视界 60帧');
    session.change(
      playing: videos.first,
      videoId: 120,
      audioId: null,
      codec: .DVH1,
      quality: target.tvQuality,
    );
    final playing = session.selectVideo(videos);
    expect(playing.tvQuality, target.tvQuality);
    session.change(playing: playing, videoId: 120, audioId: null, codec: .HEVC);
    expect(session.selectVideo(videos), target);
    session.change(playing: target, videoId: 120, audioId: null, codec: .AV1);
    expect(session.selectVideo(videos).codecs, 'dav1');
    expect(TvQualitySession().selectVideo(videos).height, 2160);
  });

  test('TV codec tiers use source dimensions and tolerate older settings', () {
    expect(TvResolution.of(1080, 1920), TvResolution.fullHd);
    expect(TvResolution.of(1928, 1080), TvResolution.fullHd);
    expect(TvResolution.of(5120, 2880), TvResolution.uhd4k);
    expect(TvResolution.of(5760, 3240), TvResolution.uhd4k);
    expect(TvResolution.of(6144, 3456), TvResolution.uhd8k);
    expect(TvResolution.of(3996, 2160), TvResolution.uhd4k);
    expect(TvResolution.of(2160, 4096), TvResolution.uhd4k);
    expect(TvResolution.of(7680, 4320), TvResolution.uhd8k);
    expect(TvResolution.of(3840, 1600), TvResolution.uhd4k);
    expect(TvResolution.of(2560, 1440), TvResolution.qhd);
    expect(TvResolution.of(null, null, quality: 116), TvResolution.fullHd);
    expect(readTvCodecs(null), isEmpty);
    final prefs = readTvCodecs({
      '2160': 'HEVC',
      '1080': 'AVC',
      '2160/60/hdr': 'AV1',
      '720': 'unknown',
      '360': 1,
      'bad': 'AV1',
    });
    expect(
      prefs.length,
      2 * tvFrameRates.length * TvDynamicRange.values.length,
    );
    expect(
      prefs[(TvResolution.uhd4k, 60, TvDynamicRange.hdr)],
      VideoDecodeFormatType.AV1,
    );
    expect(
      prefs[(TvResolution.uhd4k, 60, TvDynamicRange.sdr)],
      VideoDecodeFormatType.HEVC,
    );
    expect(
      prefs[(TvResolution.fullHd, 24, TvDynamicRange.sdr)],
      VideoDecodeFormatType.AVC,
    );
    expect(tvFrameRate(23.976), 24);
    expect(tvFrameRate(59.94), 60);
  });

  test('TV profiles keep SDR, HDR, Dolby Vision and fps independent', () async {
    final data = _prepare([
      for (final quality in [126, 125, 120, 116, 80]) ...[
        _video(
          quality,
          quality >= 120 ? 2160 : 1080,
          quality == 80 ? 30 : 59.94,
        ),
        _video(
          quality,
          quality >= 120 ? 2160 : 1080,
          quality == 80 ? 30 : 60,
          codec: quality == 126 ? 'dvhe.05.06' : 'hev1',
        ),
      ],
    ]);
    final videos = data.dash!.video!;
    await VideoUtils.checkTvDecoderRates(
      videos,
      (_, _) async => {},
      preferences: readTvCodecs({
        '2160/60/vision': 'HEVC',
        '1080/30/sdr': 'HEVC',
      }),
    );
    final session = TvQualitySession();
    expect(session.selectVideo(videos, quality: 126).codecs, 'dvhe.05.06');
    expect(session.selectVideo(videos, quality: 125).codecs, 'avc1');
    expect(session.selectVideo(videos, quality: 120).codecs, 'avc1');
    expect(session.selectVideo(videos, quality: 116).codecs, 'avc1');
    expect(session.selectVideo(videos, quality: 80).codecs, 'hev1');
  });

  test('TV only offers variants supported by the current HDR output', () async {
    final data = _prepare([
      _video(126, 2160, 60, codec: 'dvh1.08.07'),
      _video(125, 2160, 60, codec: 'hev1.2'),
      _video(125, 2160, 60, codec: 'av01'),
      _video(120, 2160, 60),
    ]);
    await VideoUtils.filterTvHdr(data, (tracks) async {
      expect(tracks.map((e) => e['mime']), [
        'video/dolby-vision',
        'video/hevc',
        'video/av01',
      ]);
      return const TvHdrSupport(hdr: true, supported: {1});
    }, enabled: true);
    expect(data.dash!.video!.map((item) => item.id), [125, 120]);
    expect(data.supportFormats!.any((entry) => entry.quality == 126), isFalse);
    expect(
      data.supportFormats!.firstWhere((entry) => entry.quality == 125).codecs,
      ['hev1.2'],
    );
    await VideoUtils.filterTvHdr(
      data,
      (_) async => fail('HDR disabled'),
      enabled: false,
    );
    expect(data.dash!.video!.single.id, 120);
  });

  test('HDR output detection failure retains SDR, including with unusual DV labels', () async {
    final data = _prepare([
      _video(129, 2160, 60, codec: 'hev1'),
      _video(126, 2160, 60, codec: 'hvc1'),
      _video(120, 2160, 60, codec: 'dav1.10'),
      _video(120, 2160, 60, codec: 'av01'),
    ]);
    await VideoUtils.filterTvHdr(
      data,
      (_) async => const TvHdrSupport(),
      enabled: true,
    );
    expect(data.dash!.video!.map((video) => video.id), [120, 129]);
    expect(data.dash!.video!.first.codecs, 'av01');
  });

  test('TV favors AVC, HEVC, AV1 at comparable source frame rates', () async {
    final videos = _prepare([
      _video(120, 2160, '60000/1001', codec: 'av01'),
      _video(120, 2160, 60, codec: 'hvc1'),
      _video(120, 2160, 59.937),
      _video(80, 1080, 30, codec: 'av01'),
      _video(80, 1080, '30000/1001', codec: 'hev1'),
    ]).dash!.video!;
    await VideoUtils.checkTvDecoderRates(
      videos,
      (_, _) async => {
        'video/avc': 60,
        'video/hevc': 120,
        'video/av01': 140,
      },
    );
    expect(videos.map((track) => track.codecs), [
      'avc1',
      'hvc1',
      'av01',
      'hev1',
      'av01',
    ]);
  });

  test(
    'resolution defaults survive manual changes and unavailable codecs',
    () async {
      final videos = _prepare([
        _video(120, 2160, 60),
        _video(120, 2160, 60, codec: 'hev1'),
        _video(116, 1080, 60),
        _video(116, 1080, 60, codec: 'hev1'),
        _video(64, 720, 30),
        _video(64, 720, 30, codec: 'hev1'),
      ]).dash!.video!;
      final calls = <int>[];
      await VideoUtils.checkTvDecoderRates(
        videos,
        (_, height) async {
          calls.add(height);
          return {'video/avc': 25, 'video/hevc': 120};
        },
        preferences: const {
          (TvResolution.uhd4k, 60, TvDynamicRange.sdr): .AVC,
          (TvResolution.hd, 30, TvDynamicRange.sdr): .AV1,
        },
      );
      expect(calls, [1080, 720]);
      final session = TvQualitySession();
      final first = session.selectVideo(videos);
      expect(first.codecs, 'avc1');
      expect(session.selectVideo(videos, quality: 116).codecs, 'hev1');
      expect(session.selectVideo(videos, quality: 64).codecs, 'hev1');
      session.change(playing: first, videoId: 120, audioId: null, codec: .HEVC);
      final manual = session.selectVideo(videos);
      expect(manual.codecs, 'hev1');
      session.change(
        playing: manual,
        videoId: 116,
        audioId: null,
        codec: .HEVC,
      );
      expect(session.selectVideo(videos, quality: 120).codecs, 'avc1');
      expect(TvQualitySession().selectVideo(videos).codecs, 'avc1');
    },
  );

  test(
    'live TV uses the same per-resolution detection and manual default',
    () async {
      final streams = _room([
        [
          _live(25000, codec: 'av1', fps: 60),
          _live(25000, codec: 'hevc', fps: '60000/1001'),
          _live(25000, fps: 60),
          _live(25000, codec: 'hevc', fps: 30),
        ],
      ]).stream;
      final auto = await VideoUtils.selectTvLiveForDevice(
        streams,
        (width, height) async {
          expect((width, height), (3840, 2160));
          return {'video/avc': 27, 'video/hevc': 120, 'video/av01': 120};
        },
        preferences: const {},
      );
      expect(auto!.codec, 1);
      final manual = await VideoUtils.selectTvLiveForDevice(
        streams,
        (_, _) async => fail('a manual default should take priority'),
        preferences: const {(TvResolution.uhd4k, 60, TvDynamicRange.sdr): .AVC},
      );
      expect(manual!.codec, 2);
    },
  );

  test('resolution, fractional fps, then codec outrank list order and QN', () {
    final data = _prepare([
      _video(129, 1080, 120),
      _video(120, 2160, '1/0'),
      _video(120, 2160, 30),
      _video(120, 2160, '60000/1001', codec: 'av01'),
      _video(120, 2160, '59.94005994005994', codec: 'hev1'),
    ]);
    final video = data.dash!.video!.first;
    expect(video.id, 120);
    expect(video.codecs, 'hev1');
    expect(data.supportFormats!.last.codecs, ['hev1', 'av01', 'avc1']);
    expect(data.dash!.video!.availableVideoQualities, {120, 129});
  });

  test('unsupported dimensions yield to an unmeasured decoder', () {
    const rates = {'video/avc': 0.0};
    expect(
      tvPreferredCodec(tvCodecOrder, rates, 60),
      VideoDecodeFormatType.HEVC,
    );
    expect(tvPreferredCodec([.AVC], rates, 60), VideoDecodeFormatType.AVC);
    expect(tvPreferredCodec([], rates, 60), isNull);
    expect(
      tvPreferredCodec(tvCodecOrder, rates, 60, override: .AVC),
      VideoDecodeFormatType.AVC,
    );
  });

  test('a 60 fps tier fills missing frame rate metadata', () {
    final data = _prepare([
      _video(112, 1080, 30),
      _video(116, 1080, 60, codec: 'hev1')..remove('frame_rate'),
    ]);
    expect(data.dash!.video!.first.id, 116);
  });

  test('4K60 uses a faster same-tier decoder and permits manual AVC', () async {
    final videos = _prepare([
      _video(120, 2160, 59.940),
      _video(120, 2160, 59.937, codec: 'hvc1'),
      _video(116, 1080, 60),
    ]).dash!.video!;
    await VideoUtils.checkTvDecoderRates(videos, (width, height) async {
      expect((width, height), (3840, 2160));
      return {'video/avc': 27, 'video/hevc': 124};
    });
    final session = TvQualitySession();
    expect(session.selectVideo(videos).codecs, 'hvc1');
    session.change(
      playing: videos.first,
      videoId: 120,
      audioId: null,
      codec: .AVC,
    );
    expect(session.selectVideo(videos).codecs, 'avc1');
  });

  test(
    'preserves preferred codec when rates are unknown or sufficient',
    () async {
      final videos = _prepare([
        _video(120, 2160, 60),
        _video(120, 2160, 60, codec: 'hev1'),
      ]).dash!.video!;
      for (final rates in <Map<String, double>>[
        {},
        {'video/avc': 60, 'video/hevc': 120},
        {'video/avc': 27},
        {'video/avc': 27, 'video/hevc': 40},
      ]) {
        await VideoUtils.checkTvDecoderRates(videos, (_, _) async => rates);
        expect(videos.first.codecs, 'avc1');
      }
    },
  );

  test(
    'an inconclusive benchmark cannot demote a single top-tier codec',
    () async {
      final videos = _prepare([
        _video(120, 2160, 60),
        _video(120, 2160, 30, codec: 'hev1'),
        _video(116, 1080, 60, codec: 'hev1'),
      ]).dash!.video!;
      await VideoUtils.checkTvDecoderRates(videos, (_, _) async => {});
      expect(videos.first.codecs, 'avc1');
    },
  );

  test(
    'auto skips unsupported tiers but keeps manual quality choices',
    () async {
      final videos = _prepare([
        _video(127, 4320, 60, codec: 'av01'),
        _video(120, 2160, 60),
        _video(120, 2160, 60, codec: 'hev1'),
        _video(116, 1080, 60),
        _video(64, 720, 30),
      ]).dash!.video!;
      final checked = <int>[];
      await VideoUtils.checkTvDecoderRates(videos, (_, height) async {
        checked.add(height);
        return height > 1080
            ? {'video/av01': 0, 'video/avc': 0, 'video/hevc': 0}
            : {};
      });
      expect(checked, [4320, 2160, 1080]);
      final session = TvQualitySession();
      expect(session.selectVideo(videos).id, 116);
      expect(session.selectVideo(videos, quality: 127).codecs, 'av01');
      expect(session.selectVideo(videos, quality: 120).codecs, 'avc1');
      expect(videos.length, 5);
    },
  );

  test(
    'a single explicit codec and an accepted DV profile stay first',
    () async {
      for (final quality in [120, 126]) {
        final videos = _prepare([
          _video(quality, 2160, 60, codec: quality == 126 ? 'dvh1' : 'hev1'),
          _video(116, 1080, 60),
        ]).dash!.video!;
        await VideoUtils.checkTvDecoderRates(
          videos,
          (_, _) async => fail('do not override the manual or Dolby decoder'),
          preferences: const {
            (TvResolution.uhd4k, 60, TvDynamicRange.sdr): .HEVC,
          },
        );
        expect(videos.first.id, quality);
      }
    },
  );

  test('auto keeps a last resort when every tier lacks hardware', () async {
    final videos = _prepare([
      _video(120, 2160, 60),
      _video(116, 1080, 60),
    ]).dash!.video!;
    await VideoUtils.checkTvDecoderRates(
      videos,
      (_, _) async => {'video/avc': 0},
    );
    expect(videos.first.id, 120);
  });

  test('live skips unsupported single-codec tiers unless requested', () async {
    final streams = _room([
      [
        _live(25000, codec: 'av1', fps: 60),
        _live(15000, codec: 'hevc', fps: 60),
        _live(10000)..addAll({'width': 1920, 'height': 1080}),
      ],
    ]).stream;
    Future<Map<String, double>> rates(int width, int height) async => {
      'video/av01': 0,
      'video/hevc': 0,
      'video/avc': 60,
    };
    final auto = await VideoUtils.selectTvLiveForDevice(
      streams,
      rates,
      preferences: const {},
    );
    expect(auto!.codec, 2);
    final manual = await VideoUtils.selectTvLiveForDevice(
      streams,
      rates,
      preferences: const {},
      requested: LiveQuality.origin4K,
    );
    expect(manual!.codec, 0);
    final lastResort = await VideoUtils.selectTvLiveForDevice(
      streams,
      (_, _) async => {'video/av01': 0, 'video/hevc': 0, 'video/avc': 0},
      preferences: const {},
    );
    expect(lastResort!.codec, 0);
  });

  test('backup-only, portrait, invalid and advertised-only sources', () {
    final data = _prepare([
      _video(127, 4320, '60', url: ' '),
      _video(129, 4320, '60', codec: 'unsupported'),
      _video(80, 1080, 30),
      _video(116, 1920, 60, url: 'invalid')
        ..['width'] = 1080
        ..['backup_url'] = ['', 'https://backup.test/play?a=%2F'],
    ]);
    final videos = data.dash!.video!;
    expect(videos.map((item) => item.id), [116, 80]);
    expect(videos.first.playUrls.single, 'https://backup.test/play?a=%2F');
    expect(TvQualitySession().selectAudio(data.dash!.audio), isNull);
  });

  test('supplement can improve fps and supply Hi-Res and Dolby', () {
    final supplement = Dash.fromJson({
      'video': [_video(120, 2160, 60)],
      'flac': {'audio': _audio(30251)},
      'dolby': {
        'audio': [_audio(30250), _audio(30255, bandwidth: 768000)],
      },
    }, null);
    final data = _prepare(
      [_video(120, 2160, 30)],
      extra: {
        'audio': [_audio(30216), _audio(30280), _audio(99999)],
      },
      supplement: supplement,
    );
    expect(data.dash!.video!.single.frameRate, '60');
    final session = TvQualitySession();
    final tracks = data.dash!.audio;
    expect(session.selectAudio(tracks)!.id, 30251);
    expect(session.selectAudio(tracks, preferDolby: true)!.id, 30255);
    expect(TvQualitySession.fallbackAudio(tracks, 30255)?.id, 30280);
    expect(TvQualitySession.fallbackAudio(tracks, 30251), isNull);
    session.change(
      playing: data.dash!.video!.single,
      videoId: 120,
      audioId: 30280,
      codec: .AVC,
    );
    expect(session.selectAudio(tracks, preferDolby: true)!.id, 30280);
    expect(data.dash!.audio!.map((audio) => audio.id), [
      30251,
      30255,
      30250,
      30280,
      30216,
      99999,
    ]);
  });

  test('missing Hi-Res falls back to valid Dolby, then AAC', () {
    final data = _prepare(
      [],
      extra: {
        'flac': {
          'audio': {'id': 30251},
        },
        'dolby': {
          'audio': [
            {'id': 30255, 'baseUrl': 'bad'},
            {
              'id': 30250,
              'backupUrl': ['https://audio.test/dolby'],
            },
          ],
        },
        'audio': [_audio(30280)],
      },
    );
    expect(data.dash!.video, isEmpty);
    expect(data.dash!.audio!.map((item) => item.id), [30250, 30280]);
  });

  test('empty track records leave valid audio backups playable', () {
    final data = _prepare(
      [_video(80, 1080, 30)],
      extra: {
        'flac': {'audio': <String, dynamic>{}},
        'dolby': {
          'audio': [null, <String, dynamic>{}],
        },
        'audio': [
          {
            'id': 30280,
            'backup_url': [null, 'https://audio.test/play'],
          },
        ],
      },
    );
    expect(data.dash!.audio!.single.baseUrl, 'https://audio.test/play');
  });

  test('manual settings survive reload and expire for the next episode', () {
    final dash = _prepare(
      [
        _video(120, 2160, 30),
        _video(80, 1080, 30),
        _video(80, 1080, 60, codec: 'hev1'),
      ],
      extra: {
        'audio': [_audio(30251), _audio(30216)],
      },
    ).dash!;
    final videos = dash.video!;
    final session = TvQualitySession();
    final first = session.selectVideo(videos);
    expect(session.selectAudio(dash.audio)!.id, 30251);
    session.change(playing: first, videoId: 80, audioId: 30216, codec: .AVC);
    final manual = session.selectVideo(videos);
    expect(manual.codecs, 'hev1');
    expect(session.selectAudio(dash.audio)!.id, 30216);
    session.change(playing: manual, videoId: 80, audioId: 30216, codec: .AVC);
    expect(session.selectVideo(videos).codecs, 'avc1');
    expect(session.selectVideo(videos).id, 80);
    expect(session.selectVideo([first]), first);
    final next = TvQualitySession();
    expect(next.selectVideo(videos).id, 120);
    expect(next.selectAudio(dash.audio)!.id, 30251);
  });

  test('live chooses the highest actual valid stream and usable host', () {
    final streams = _room([
      [_live(400), _live(30000, hosts: [])],
      [
        _live(10000),
        _live(25000, hosts: ['', 'https://second.test']),
      ],
    ]).stream;
    expect(VideoUtils.selectTvLive(streams, [.AVC]), (
      stream: 1,
      format: 0,
      codec: 1,
      url: 1,
    ));
    expect(
      VideoUtils.selectTvLive(streams, [.AVC], requested: LiveQuality.bluRay),
      (stream: 0, format: 0, codec: 0, url: 0),
    );
    expect(VideoUtils.selectTvLive([], []), isNull);
    expect(
      VideoUtils.selectTvLive(
        _room([
          [
            _live(400, hosts: ['']),
          ],
        ]).stream,
        [],
      ),
      isNull,
    );
  });

  test('live prefers reported resolution over a higher QN and fps', () {
    final streams = _room([
      [
        _live(30000, fps: 60)..addAll({'width': 1920, 'height': 1080}),
        _live(25000)..addAll({'width': 3840, 'height': 2160}),
      ],
    ]).stream;
    expect(VideoUtils.selectTvLive(streams, [.AVC])!.codec, 1);
  });

  test('live uses frame rate then codec within the same quality', () {
    final streams = _room([
      [
        _live(10000),
        _live(10000, codec: 'hevc', fps: '60000/1001'),
        _live(10000, codec: 'av1', fps: '60000/1001'),
      ],
    ]).stream;
    expect(VideoUtils.selectTvLive(streams, [.AVC, .AV1])!.codec, 2);
  });

  test('progress must match the current part and precede the end', () {
    final data = PlayUrlModel(timeLength: 5000, lastPlayCid: 23);
    expect(data.hasResumePosition(23), isFalse);
    data.lastPlayTime = 2500;
    expect(data.hasResumePosition(23), isTrue);
    expect(data.hasResumePosition(42), isFalse);
    expect(data.hasResumePosition(42, historyMs: 2500), isTrue);
    expect(data.hasResumePosition(23, historyMs: 0), isFalse);
    expect(data.hasResumePosition(23, historyMs: 4900), isFalse);
    data.lastPlayTime = 4700;
    expect(data.hasResumePosition(23), isFalse);
    data.lastPlayTime = 5000;
    expect(data.hasResumePosition(23), isFalse);
  });

  test('legacy segments require a valid source for every part', () {
    final data = PlayUrlModel()
      ..durl = [
        Durl(url: '', backupUrl: ['https://backup.test/video']),
      ];
    VideoUtils.prepareTvDurl(data);
    expect(data.durl!.single.url, 'https://backup.test/video');
    data.durl!.add(Durl(url: 'invalid'));
    VideoUtils.prepareTvDurl(data);
    expect(data.durl, isNull);
  });
}
