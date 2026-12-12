import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/playurl.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('a 60 fps tier fills missing frame rate metadata', () {
    final data = _prepare([
      _video(112, 1080, 30),
      _video(116, 1080, 60, codec: 'hev1')..remove('frame_rate'),
    ]);
    expect(data.dash!.video!.first.id, 116);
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
