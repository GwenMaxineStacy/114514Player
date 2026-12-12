import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TV release channel selects a compatible APK', () {
    expect(
      Api.latestApp,
      'https://api.github.com/repos/GwenMaxineStacy/pilitv/releases',
    );
    final assets = [
      for (final abi in ['arm32', 'arm64'])
        {'name': 'PiliPlus-TV-$abi.apk', 'browser_download_url': abi},
    ];
    const abi64 =
        'arm64'
        '-v8a';
    const abi32 =
        'armeabi'
        '-v7a';
    expect(Update.androidAsset(assets, [abi64, abi32]), 'arm64');
    expect(Update.androidAsset(assets, [abi32]), 'arm32');
    expect(Update.androidAsset(assets, ['x86']), isNull);
  });

  test('automatic loudness validates measurements for every source', () {
    final data = {
      'measured_i': -23,
      'measured_tp': -8,
      'measured_lra': 12,
      'measured_threshold': -33,
    };
    final filter = AudioNormalization.tvAutomatic(Volume.fromJson(data));
    expect(filter, startsWith('loudnorm=I=-18:LRA=12:TP=-2'));
    expect(filter, contains('measured_I=-23'));
    final fallback = AudioNormalization.tvAutomatic(null);
    expect(fallback, startsWith('dynaudnorm='));
    expect(AudioNormalization.tvAutomatic(Volume.fromJson({})), fallback);
    expect(
      AudioNormalization.tvAutomatic(
        Volume.fromJson({...data, 'measured_i': double.nan}),
      ),
      fallback,
    );
  });
}
