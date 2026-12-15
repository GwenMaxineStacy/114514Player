import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TV release channel selects a compatible APK', () {
    expect(
      Api.latestApp,
      'https://api.github.com/repos/GwenMaxineStacy/114514Player/releases',
    );
    final assets = [
      for (final abi in ['arm32', 'arm64'])
        {'name': 'pilitv-$abi.apk', 'browser_download_url': abi},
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

}
