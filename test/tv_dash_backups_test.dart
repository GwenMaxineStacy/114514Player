import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the direct video retains an empty mirror list for ranges', () {
    const video = 'https://cdn.test/video';
    const peer = 'https://x.mcdn.bilivideo.cn/v1/resource/a';
    final tracks = {
      video: [video],
      peer: [peer],
      'https://cdn.test/audio': <String>[],
    };
    expect(VideoUtils.tvDashBackups(tracks, primaryVideo: video), {
      video: <String>[],
    });
    expect(VideoUtils.tvDashBackups(tracks, primaryVideo: peer), isEmpty);
  });

  test('DASH keeps distinct signed CDN hosts ahead of repeats and peers', () {
    const peer = 'https://a.mcdn.bilivideo.cn:1234/v1/resource/x';
    const ali = 'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/x?a=%2b';
    const cos = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/x?b=%3D';
    const other = 'https://upos-sz-mirrorhw.bilivideo.com/upgcxcode/y';
    const repeat = '$ali&retry=1';
    final data = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          for (final url in [ali, cos, other])
            {
              'id': 80,
              'codecs': 'avc1',
              'bandwidth': 4500000,
              'base_url': url,
              if (url == ali) 'backup_url': [peer, repeat, ali],
            },
        ],
      },
    });
    VideoUtils.prepareTvDash(data, [.AVC]);
    final video = data.dash!.video!.single;
    expect(video.bandWidth, 4500000);
    expect(VideoUtils.tvDashVideoUrl(video.playUrls, CDNService.cos), cos);
    expect(VideoUtils.tvDashVideoUrl([peer, ali], CDNService.hw), ali);
    expect(
      VideoUtils.tvDashVideoUrl([peer, 'https://cdn.test/x'], CDNService.baseUrl),
      'https://cdn.test/x',
    );
    expect(VideoUtils.tvDashBackups({ali: video.playUrls.toList()}), {
      ali: [cos, repeat, peer],
    });
  });

  test('TV backup mode prefers direct CDN and retains peer-only fallback', () {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    isTelevision = true;
    const peer = 'https://a.mcdn.bilivideo.cn:1234/v1/resource/x';
    const relay = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/x?os=mcdn';
    const direct = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/x';
    String primary(List<String> urls) => VideoUtils.getCdnUrl(
      urls,
      defaultCDNService: CDNService.backupUrl,
    );
    expect(primary([peer, relay, direct]), direct);
    expect(primary([peer, relay]), peer);
    expect(VideoUtils.tvDashBackups({peer: [peer, relay]}), {
      peer: [relay],
    });
  });

  test('DASH keeps signed mirrors in order per track and defers peers', () {
    const video = 'https://cdn.example/video';
    const dub = 'https://cdn.example/dub';
    const peer = 'https://a.mcdn.bilivideo.cn:1234/v1/resource/x';
    const relay = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/x?os=mcdn';
    const signed = 'https://cdn.example/x?a=1%2b2&b=3%3D&a=4';
    const mirror = 'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/x';
    const audio = 'https://cdn.example/audio';

    expect(
      VideoUtils.tvDashBackups({
        video: [peer, video, signed, relay, signed, mirror, peer],
        dub: [audio, dub],
        audio: ['', 'file:///x', 'https://bad host/x', audio],
        '/local': [video],
      }),
      {
        video: [mirror, signed, peer, relay],
        dub: [audio],
      },
    );
  });
}
