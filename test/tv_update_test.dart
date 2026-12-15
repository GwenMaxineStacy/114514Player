import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_update.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' as ui;

void main() {
  test('stable history and updates share package, build and architecture filters', () {
    Map<String, dynamic> release(String tag, {String? file}) => {
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'assets': [
        {'name': file ?? TvUpdate.assetName(tag, Abi.androidArm)},
        {'name': 'SHA256SUMS'},
      ],
    };
    final entries = [
      release('v1.0.0', file: 'PiliTV-1.0.0-arm32.apk'),
      release('v1.0.1', file: 'PiliTV-1.0.1-arm32.apk'),
      release('v1.0.2'),
      release('v1.0.3'),
      release('v1.0.10'),
      release('v1.0.11'),
      release('v1.0.12', file: TvUpdate.assetName('v1.0.12', Abi.androidArm64)),
      release(
        'v1.0.13',
        file: 'io.github.gwenmaxinestacy.player114514.mobile-114514-1.0.13-arm32.apk',
      ),
      release(
        'v1.0.14',
        file:
            'io.github.gwenmaxinestacy.player114514.tv-114515-1.0.14-arm32.apk',
      ),
      release('v1.0.15')..['prerelease'] = true,
      release('v1.0.16')..['draft'] = true,
    ];
    List<String> select(bool history) => TvUpdate.compatibleTags(
      entries,
      Abi.androidArm,
      '1.0.10',
      history: history,
    );
    expect(select(true), ['v1.0.3', 'v1.0.2']);
    expect(select(false), ['v1.0.11']);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  group('TV update defaults', () {
    const channel = MethodChannel('piliplus/tv');
    const key = SettingBoxKey.autoUpdate;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object?>? source;

    setUpAll(() async {
      GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    });
    setUp(() {
      isTelevision = true;
      source = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'updateInstallSource');
        return source;
      });
    });
    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      isTelevision = false;
      await initializeTvUpdateDefault();
      await GStorage.setting.delete(key);
    });

    test(
      'store hints and explicit file sources never persist defaults',
      () async {
        for (final (info, enabled) in [
          (null, true),
          ({'installer': 'com.android.shell'}, true),
          ({'installer': 'com.android.packageinstaller'}, true),
          ({'installer': 'unknown.store'}, true),
          ({'installer': 'org.fdroid.fdroid'}, false),
          ({'installer': 'com.android.vending'}, false),
          ({'initiator': 'org.fdroid.basic'}, false),
          ({'store': true, 'installer': 'unknown.store'}, false),
          ({'store': false, 'installer': 'org.fdroid.fdroid'}, true),
        ]) {
          source = info;
          await initializeTvUpdateDefault();
          expect(Pref.autoUpdate, enabled, reason: '$info');
          expect(GStorage.setting.containsKey(key), isFalse);
        }
      },
    );

    test(
      'saved choices override store and unavailable channel defaults',
      () async {
        source = {'store': true};
        await GStorage.setting.put(key, true);
        await initializeTvUpdateDefault();
        expect(autoUpdateDefault, isFalse);
        expect(Pref.autoUpdate, isTrue);
        await GStorage.setting.put(key, false);
        messenger.setMockMethodCallHandler(channel, null);
        await initializeTvUpdateDefault();
        expect(autoUpdateDefault, isTrue);
        expect(Pref.autoUpdate, isFalse);
      },
    );

    test(
      'recovery discards partial data and rechecks completed data',
      () async {
        final folder = await Directory.systemTemp.createTemp('update-test-');
        addTearDown(() => folder.delete(recursive: true));
        final partial = File('${folder.path}/partial.txt');
        final ready = File('${folder.path}/ready.txt');
        var accepted = false;
        var checks = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'verifyUpdate');
          checks++;
          return accepted;
        });
        final update = TvUpdate();
        await partial.writeAsString('interrupted');
        expect(await update.recoverDownload(partial, ready), isFalse);
        expect(partial.existsSync(), isFalse);
        expect(checks, 0);
        await ready.writeAsString('invalid');
        expect(await update.recoverDownload(partial, ready), isFalse);
        expect(ready.existsSync(), isFalse);
        accepted = true;
        await ready.writeAsString('complete');
        await partial.writeAsString('stale');
        await GStorage.setting.put(SettingBoxKey.tvUpdateFailures, 2);
        expect(await update.recoverDownload(partial, ready), isTrue);
        expect(partial.existsSync(), isFalse);
        expect(await ready.readAsString(), 'complete');
        expect(checks, 2);
        expect(
          GStorage.setting.containsKey(SettingBoxKey.tvUpdateFailures),
          isFalse,
        );
      },
    );

    test(
      'malformed API success falls back without forwarding credentials',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'updateToken');
          return 'test-only';
        });
        const releases = '${Constants.sourceCodeUrl}/releases';
        for (final data in [
          null,
          {},
          {'tag_name': 42},
          {'tag_name': ''},
        ]) {
          final client = Dio();
          addTearDown(client.close);
          final requests = <RequestOptions>[];
          client.interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                requests.add(request);
                final api = request.method == 'GET';
                handler.resolve(
                  Response<dynamic>(
                    requestOptions: request,
                    statusCode: api ? 200 : 302,
                    data: api ? data : null,
                    headers: Headers.fromMap({
                      'location': ['$releases/tag/v2.0.0'],
                    }),
                  ),
                );
              },
            ),
          );
          expect(
            await TvUpdate.latestTag(client, CancelToken(), true),
            'v2.0.0',
          );
          expect(requests.map((r) => r.path), [
            '${Api.latestApp}/latest',
            '$releases/latest',
          ]);
          expect(requests.every((r) => !r.followRedirects), isTrue);
          expect(requests.first.headers['Authorization'], 'Bearer test-only');
          expect(requests.last.headers.containsKey('Authorization'), isFalse);
        }
      },
    );

    testWidgets('enable requires confirmation before saving and checking', (
      tester,
    ) async {
      source = {'store': true};
      await initializeTvUpdateDefault();
      final changes = <bool>[];
      await tester.pumpWidget(
        ui.MaterialApp(
          navigatorKey: Get.key,
          home: ui.Scaffold(
            body: SetSwitchItem(
              title: '检查更新',
              setKey: key,
              defaultVal: autoUpdateDefault,
              onChanged: changes.add,
            ),
          ),
        ),
      );
      for (final action in ['取消', '确认']) {
        await tester.tap(find.text('检查更新'));
        await tester.pumpAndSettle();
        expect(find.textContaining('GitHub'), findsOneWidget);
        expect(GStorage.setting.containsKey(key), isFalse);
        expect(changes, isEmpty);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(Pref.autoUpdate, isTrue);
      expect(changes, [true]);
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      expect(Pref.autoUpdate, isFalse);
      expect(changes, [true, false]);
    });
  });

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

  test('cancellation and local write failures stop source fallback', () async {
    final options = RequestOptions(path: 'first');
    for (final error in [
      DioException(requestOptions: options, type: DioExceptionType.cancel),
      DioException(requestOptions: options, error: const FileSystemException()),
    ]) {
      final tried = <String>[];
      await expectLater(
        TvUpdate.trySources(['first', 'second'], CancelToken(), (url) {
          tried.add(url);
          throw error;
        }),
        throwsA(same(error)),
      );
      expect(tried, ['first']);
    }
  });

  test('proxy stays on official GitHub requests across fallback', () async {
    const url =
        'https://github.com/GwenMaxineStacy/114514Player/releases/download/v1.0.0/io.github.gwenmaxinestacy.player114514.tv-114514-1.0.0-arm32.apk';
    final urls = TvUpdateSource.direct.urls(url, automatic: true, address: '');
    expect(TvUpdateProxy.official(urls.first), isTrue);
    expect(urls.skip(1).any(TvUpdateProxy.official), isFalse);
    expect(TvUpdateProxy.official('https://custom.example/$url'), isFalse);
    expect(TvUpdateProxy.official('${Api.latestApp}/latest'), isTrue);
    expect(
      TvUpdateProxy.official('${Constants.sourceCodeUrl}/releases/latest'),
      isTrue,
    );
    for (final prefix in [
      '${Constants.sourceCodeUrl}/releases/download/v1',
      Api.latestApp,
    ]) {
      final wrapped = TvUpdateSource.custom.downloadUrl(url, address: prefix);
      expect(TvUpdateProxy.official(wrapped), isFalse);
    }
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

  test('proxy routing checks each redirect including SOCKS targets', () {
    for (final scheme in ['http', 'https', 'socks5']) {
      final proxy = Uri.parse('$scheme://127.0.0.1:7890');
      String route(String url) => TvUpdateProxy.route(proxy, Uri.parse(url));
      for (final url in [
        '${Constants.sourceCodeUrl}/releases/download/v1.0.1/SHA256SUMS',
        'https://release-assets.githubusercontent.com/path?signature=fake',
        'https://objects.githubusercontent.com/path',
      ]) {
        expect(
          route(url),
          scheme == 'socks5' ? 'DIRECT' : 'PROXY 127.0.0.1:7890',
        );
      }
      for (final url in [
        'https://release-assets.githubusercontent.com.example/path',
        'http://release-assets.githubusercontent.com/path',
        'https://objects.githubusercontent.com:1234/path',
        'https://github.com/another/project/releases/latest',
      ]) {
        expect(() => route(url), throwsA(isA<HttpException>()));
      }
    }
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
        'https://github.com/GwenMaxineStacy/114514Player/releases/download/'
        'v1.0.0/io.github.gwenmaxinestacy.player114514.tv-114514-1.0.0-arm32.apk';
    final arm32 = TvUpdate.assetName('v1.0.0', Abi.androidArm)!;
    final arm64 = TvUpdate.assetName('v1.0.0', Abi.androidArm64)!;
    expect(
      arm32,
      'io.github.gwenmaxinestacy.player114514.tv-114514-1.0.0-arm32.apk',
    );
    expect(
      arm64,
      'io.github.gwenmaxinestacy.player114514.tv-114514-1.0.0-arm64.apk',
    );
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
      const ui.MaterialApp(home: ui.Scaffold(body: TvUpdateButton())),
    );
    expect(find.byType(ui.TextButton), findsNothing);
    progress.value = 99;
    await tester.pump();
    expect(find.text('99%'), findsOneWidget);
    expect(find.byType(ui.TextButton), findsNothing);
    progress.value = 100;
    await tester.pump();
    expect(find.widgetWithText(ui.TextButton, '安装'), findsOneWidget);
    TvUpdate.instance.disable();
    await tester.pump();
    expect(find.byType(ui.TextButton), findsNothing);
  });
}
