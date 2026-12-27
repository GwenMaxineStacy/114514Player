import 'dart:ffi' show Abi;

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/utils/tv_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Shared releases only offer checksummed assets for the selected app and ABI', () {
    expect(
      Api.latestApp,
      'https://api.github.com/repos/GwenMaxineStacy/114514Player/releases',
    );
    Map<String, Object> release(String tag, String name, {bool sums = true}) => {
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'assets': [
        {'name': name},
        if (sums) {'name': 'SHA256SUMS'},
      ],
    };
    const pkg = 'io.github.gwenmaxinestacy.player114514';
    final releases = [
      release('v1.0.9', '$pkg.tv-114514-1.0.9-arm64.apk'),
      release('v1.0.8', '$pkg.mobile-114514-1.0.8-arm64.apk'),
      release('v1.0.7', '$pkg.mobile-114514-1.0.7-arm64.apk'),
      release('v1.0.6', '$pkg.mobile-114514-1.0.6-arm64.apk'),
      release('v1.1.0', '$pkg.mobile-114514-1.1.0-arm32.apk'),
      release('v1.1.1', '$pkg.mobile-1-1.1.1-arm64.apk'),
      release('v1.1.2', '$pkg.mobile-114514-1.1.1-arm64.apk'),
      release('v1.1.3', '$pkg.mobile-114514-1.1.3-arm64.apk', sums: false),
    ];
    List<String> select(bool mobile, {bool history = false}) =>
        TvUpdate.compatibleTags(
          releases,
          Abi.androidArm64,
          '1.0.7',
          history: history,
          mobile: mobile,
        );
    expect(select(true), ['v1.0.8']);
    expect(select(true, history: true), ['v1.0.6']);
    expect(select(false), ['v1.0.9']);
    expect(select(false, history: true), isEmpty);
  });
}
