import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
        video: [signed, mirror, peer, relay],
        dub: [audio],
      },
    );
  });
}
