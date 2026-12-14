import 'dart:ffi' show Abi;

import 'package:PiliPlus/utils/tv_update.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'automatic fallback tries custom, official and preferred mirror once',
    () async {
      const url = 'https://github.com/example/release.apk';
      const address = 'https://custom.example';
      const source = TvUpdateSource.proxy;
      final urls = source.urls(url, automatic: true, address: address);
      expect(urls.take(3), ['$address/$url', url, source.downloadUrl(url)]);
      expect(urls.toSet().length, urls.length);
      expect(source.urls(url, automatic: false, address: address), [
        source.downloadUrl(url),
      ]);
      expect(source.urls(url, automatic: true, address: '').first, url);
      final tried = <String>[];
      final result = await TvUpdate.trySources(urls, CancelToken(), (
        link,
      ) async {
        tried.add(link);
        if (tried.length == 1) {
          throw DioException(requestOptions: RequestOptions(path: link));
        }
        if (tried.length == 2) throw const FormatException();
        return link;
      });
      expect(result, source.downloadUrl(url));
      expect(tried, urls.take(3));
      final token = CancelToken();
      await expectLater(
        TvUpdate.trySources(urls, token, (link) {
          token.cancel();
          throw token.cancelError!;
        }),
        throwsA(isA<DioException>()),
      );
    },
  );

  test('proxy stays on official GitHub requests across fallback', () async {
    const url =
        'https://github.com/GwenMaxineStacy/pilitv/releases/download/v1.0.0/PiliTV-1.0.0-arm32.apk';
    final urls = TvUpdateSource.direct.urls(url, automatic: true, address: '');
    expect(TvUpdateProxy.official(urls.first), isTrue);
    expect(urls.skip(1).any(TvUpdateProxy.official), isFalse);
    expect(TvUpdateProxy.official('https://custom.example/$url'), isFalse);
    final result = await TvUpdate.trySources(urls, CancelToken(), (link) async {
      if (TvUpdateProxy.official(link)) {
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 1),
          requestOptions: RequestOptions(path: link),
        );
      }
      return link;
    });
    expect(result, urls[1]);
  });

  test('update proxies accept host and port, with HTTP as shorthand', () {
    expect(TvUpdateProxy.parse('192.168.1.2:7890')?.scheme, 'http');
    for (final scheme in ['http', 'https', 'socks5']) {
      final proxy = TvUpdateProxy.parse('$scheme://192.168.1.2:1080');
      expect(proxy?.scheme, scheme);
      expect(proxy?.port, 1080);
    }
    for (final invalid in [
      'host',
      'host:0',
      'host:65536',
      'ftp://host:21',
      'host:80/path',
    ]) {
      expect(TvUpdateProxy.parse(invalid), isNull);
    }
    expect(TvUpdateSource.validAddress('http://192.168.1.2:8080'), isTrue);
  });

  test('TV updates compare stable releases numerically', () {
    expect(TvUpdate.newer('v1.10.0', '1.9.9'), isTrue);
    expect(TvUpdate.newer('v1.0.0', '1.0.0'), isFalse);
    expect(TvUpdate.newer('v1.0.1-beta', '1.0.0'), isFalse);
    expect(TvUpdate.newer('v1.0.9', '1.1.0'), isFalse);
  });

  test('TV mirrors only wrap verified release URLs for the device ABI', () {
    const url =
        'https://github.com/GwenMaxineStacy/pilitv/releases/download/'
        'v1.0.0/PiliTV-1.0.0-arm32.apk';
    final arm32 = TvUpdate.assetName('v1.0.0', Abi.androidArm)!;
    final arm64 = TvUpdate.assetName('v1.0.0', Abi.androidArm64)!;
    expect(arm32, 'PiliTV-1.0.0-arm32.apk');
    expect(arm64, 'PiliTV-1.0.0-arm64.apk');
    expect(TvUpdate.assetName('v1.0.0', Abi.androidX64), isNull);
    final sums = '${'a' * 64}  $arm64\n${'b' * 64}  $arm32\n';
    expect(TvUpdate.digestFor(sums, arm32), 'b' * 64);
    expect(TvUpdate.digestFor(sums, arm64), 'a' * 64);
    expect(TvUpdate.digestFor('${'a' * 64}  $arm64', arm32), isNull);
    expect(TvUpdateSource.direct.downloadUrl(url), url);
    for (final source
        in TvUpdateSource.values
            .skip(1)
            .where((s) => s != TvUpdateSource.custom)) {
      expect(source.downloadUrl(url), 'https://${source.label}/$url');
    }
    expect(
      TvUpdateSource.custom.downloadUrl(
        url,
        address: 'https://example.org/proxy/',
      ),
      'https://example.org/proxy/$url',
    );
    for (final address in [
      'ftp://example.org',
      'https://u:p@example.org',
      'https://example.org?a=1',
      '',
    ]) {
      expect(TvUpdateSource.validAddress(address), isFalse);
    }
  });

  testWidgets('only a completed TV download has a focusable install action', (
    tester,
  ) async {
    final progress = TvUpdate.instance.progress;
    addTearDown(() => progress.value = null);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TvUpdateButton())),
    );
    expect(find.byType(TextButton), findsNothing);
    progress.value = 99;
    await tester.pump();
    expect(find.text('99%'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    progress.value = 100;
    await tester.pump();
    expect(find.widgetWithText(TextButton, '安装'), findsOneWidget);
    TvUpdate.instance.disable();
    await tester.pump();
    expect(find.byType(TextButton), findsNothing);
  });
}
