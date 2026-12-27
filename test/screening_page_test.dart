import 'dart:convert';

import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/setting/pages/screening_page.dart';
import 'package:PiliPlus/services/screening/screening.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _customUrl = 'https://custom.example/list.txt';
const _newUrl = 'https://new.example/rules.txt';

class _OtherAccount extends Fake implements LoginAccount {
  @override
  int get mid => 42;
}

Map<String, dynamic> _defaultConfig() => {
  'ai': false,
  'vision': false,
  'autoSync': false,
  'threshold': 40,
  'interestThreshold': 20,
  'base': '',
  'model': '',
  'key': '',
  'prompt': '',
  'provider': 'github',
  'repo': '',
  'path': '114514Player',
  'url': '',
  'username': '',
  'token': '',
};

String? _requestHeader(RequestOptions options, String name) {
  for (final entry in options.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value?.toString();
    }
  }
  return null;
}

String _requestText(Object? data) {
  if (data is String) return data;
  if (data is List<int>) return utf8.decode(data);
  throw StateError('Unsupported request body: ${data.runtimeType}');
}

/// Minimal in-memory WebDAV endpoint used by the screening page test.
///
/// Keeping the adapter synchronous (no sockets or real timers) avoids
/// fakeAsync stalls while still exercising read/write validators, snapshots
/// and the page's cloud action states.
class _MockWebDavAdapter implements HttpClientAdapter {
  Map<String, dynamic>? remote;
  int _revision = 0;
  final List<String> methods = [];

  String get _etag => '"rev-$_revision"';
  String get _lastModified => 'Wed, 21 Oct 2015 07:28:00 GMT';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    methods.add(options.method);
    if (options.method == 'GET') {
      final current = remote;
      if (current == null) {
        return ResponseBody.fromString('', 404);
      }
      return ResponseBody.fromString(
        jsonEncode(current),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'etag': [_etag],
          'last-modified': [_lastModified],
        },
      );
    }
    if (options.method == 'PUT') {
      if (remote != null) {
        final ifMatch = _requestHeader(options, 'if-match');
        final ifUnmodifiedSince = _requestHeader(
          options,
          'if-unmodified-since',
        );
        if (ifMatch != _etag && ifUnmodifiedSince != _lastModified) {
          return ResponseBody.fromString('', 412);
        }
      } else if (_requestHeader(options, 'if-none-match') != '*') {
        return ResponseBody.fromString('', 412);
      }
      final decoded = jsonDecode(_requestText(options.data));
      remote = Map<String, dynamic>.from(decoded as Map);
      _revision++;
      return ResponseBody.fromString(
        '{}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'etag': [_etag],
          'last-modified': [_lastModified],
        },
      );
    }
    if (options.method == 'MKCOL') {
      return ResponseBody.fromString('', 201);
    }
    return ResponseBody.fromString('', 405);
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _localCacheFixture() => {
  'communityScreening.settings.v1': {
    'enabled': true,
    'exemptFollowed': true,
    'categoryEnabled': {'spam': true, 'sales': false},
    'blacklist': [1004],
    'whitelist': [1001],
    'followedUids': [1005],
    'subscriptions': [
      {'url': _customUrl, 'name': '我的订阅', 'enabled': true},
    ],
  },
  'communityScreening.meta.v1': {
    'categories': [
      {
        'code': 'spam',
        'name': '垃圾内容',
        'description': '流水线垃圾账号',
        'recommended': true,
        'uidCount': 2,
      },
      {
        'code': 'sales',
        'name': '推销带货',
        'description': '广告引流',
        'recommended': false,
        'uidCount': 1,
      },
    ],
    'definitionsUpdatedAt': 1700000000000,
    'lastRefreshAt': 1700000000000,
  },
  'communityScreening.rule.v1.spam': {
    'uids': [1001, 1002],
  },
  'communityScreening.rule.v1.sales': {
    'uids': [2001],
  },
  'screening.ratings.0': {
    'BV1HIST0001': {
      'bvid': 'BV1HIST0001',
      'title': '低质标题党',
      'uid': 4004,
      'quality': 12,
      'interest': 20,
      'reason': '标题党',
      'updated': 2000,
    },
    'BV1HIST0002': {
      'bvid': 'BV1HIST0002',
      'title': '普通视频',
      'uid': 4005,
      'quality': 70,
      'interest': 60,
      'reason': '质量正常',
      'updated': 1000,
    },
  },
};

void main() {
  final previousTv = isTelevision;

  setUpAll(() async {
    // Memory-backed boxes avoid real file I/O inside widget-test fakeAsync.
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox(
      'localCache',
      bytes: Uint8List(0),
    );
  });

  setUp(() async {
    isTelevision = true;
    AppLanguage.restore('zh');
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
    await GStorage.localCache.putAll(_localCacheFixture());
    await Screening.save(_defaultConfig());
    final community = Screening.community;
    await community.setEnabled(true);
    await community.setExemptFollowed(true);
    await community.setCategoryEnabled('spam', true);
    await community.setCategoryEnabled('sales', false);
    await community.setBlacklist(<int>[1004]);
    await community.setWhitelist(<int>[1001]);
    if (!community.subscriptions.any((item) => item.url == _customUrl)) {
      await community.addSubscription(url: _customUrl, name: '我的订阅');
    }
    await community.removeSubscription(_newUrl);
    await community.setSubscriptionEnabled(_customUrl, true);
  });

  tearDown(() async {
    isTelevision = previousTv;
    AppLanguage.restore(null);
    Screening.lastError = null;
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
  });

  tearDownAll(() async {
    await Hive.close();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            navigationMode: NavigationMode.directional,
          ),
          child: child!,
        ),
        home: const ScreeningPage(),
      ),
    );
    await settle(tester);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    expect(finder, findsOneWidget, reason: key);
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    expect(finder, findsOneWidget);
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> editField(
    WidgetTester tester,
    String key,
    String value, {
    bool expectObscure = false,
  }) async {
    await tapKey(tester, key);
    final field = find.byType(TextFormField);
    expect(field, findsOneWidget);
    if (expectObscure) {
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
    }
    await tester.enterText(field, value);
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
  }

  testWidgets('TV remote focus and Chinese labels toggle community master', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('筛查设置'), findsOneWidget);
    expect(find.text('启用社区筛查'), findsOneWidget);
    expect(find.text('垃圾内容'), findsOneWidget);
    expect(find.text('推销带货'), findsOneWidget);

    final first = FocusManager.instance.primaryFocus;
    expect(first, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(Screening.community.enabled, isFalse);
    expect(find.text('已关闭社区筛查'), findsOneWidget);

    final oldFocus = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);
    expect(FocusManager.instance.primaryFocus, isNot(equals(oldFocus)));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);
    expect(FocusManager.instance.primaryFocus, oldFocus);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(Screening.community.enabled, isTrue);
  });

  testWidgets('community categories, subscriptions, lists and history allow', (
    tester,
  ) async {
    await pumpPage(tester);

    await tapKey(tester, 'screening.category.spam');
    expect(Screening.community.isCategoryEnabled('spam'), isFalse);
    expect(Screening.community.reason(1001), isNull);
    await tapKey(tester, 'screening.category.sales');
    expect(Screening.community.isCategoryEnabled('sales'), isTrue);
    expect(Screening.community.reason(2001), '推销带货');

    await tapKey(tester, 'screening.exemptFollowed');
    expect(Screening.community.exemptFollowed, isFalse);

    await tapKey(tester, 'screening.subscription.$_customUrl');
    expect(Screening.community.isSubscriptionEnabled(_customUrl), isFalse);
    await tapKey(tester, 'screening.subscription.$_customUrl');
    expect(Screening.community.isSubscriptionEnabled(_customUrl), isTrue);

    await tapKey(tester, 'screening.subscription.add');
    await tester.enterText(find.byType(TextFormField), _newUrl);
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
    expect(
      Screening.community.subscriptions.any((item) => item.url == _newUrl),
      isTrue,
    );
    final removeNew = find.descendant(
      of: find.byKey(const ValueKey('screening.subscription.$_newUrl')),
      matching: find.byIcon(Icons.delete_outline),
    );
    await tapVisible(tester, removeNew);
    expect(
      Screening.community.subscriptions.any((item) => item.url == _newUrl),
      isFalse,
    );

    await tapKey(tester, 'screening.blacklist.add');
    await tester.enterText(find.byType(TextFormField), '3003');
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
    expect(Screening.community.blacklist.contains(3003), isTrue);
    final removeBlack = find.descendant(
      of: find.byKey(const ValueKey('screening.blacklist.3003')),
      matching: find.text('移除'),
    );
    await tapVisible(tester, removeBlack);
    expect(Screening.community.blacklist.contains(3003), isFalse);

    await tapKey(tester, 'screening.whitelist.add');
    await tester.enterText(find.byType(TextFormField), '3004');
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
    expect(Screening.community.whitelist.contains(3004), isTrue);
    final removeWhite = find.descendant(
      of: find.byKey(const ValueKey('screening.whitelist.3004')),
      matching: find.text('移除'),
    );
    await tapVisible(tester, removeWhite);
    expect(Screening.community.whitelist.contains(3004), isFalse);

    expect(find.text('低质标题党'), findsOneWidget);
    expect(find.textContaining('BV1HIST0001'), findsOneWidget);
    expect(find.textContaining('质量 12'), findsOneWidget);
    expect(find.textContaining('兴趣 20'), findsOneWidget);
    expect(find.textContaining('原因：标题党'), findsOneWidget);
    await tapKey(tester, 'screening.history.0');
    expect(Screening.community.whitelist.contains(4004), isTrue);
    expect(
      Screening.history.any((item) => item['bvid'] == 'BV1HIST0001'),
      isTrue,
    );
    expect(find.text('已解除'), findsWidgets);
  });

  testWidgets('a stale toggle cannot enable AI for a new account', (tester) async {
    await pumpPage(tester);
    final original = Accounts.main;
    final slot = AccountType.main.index;
    addTearDown(() => Accounts.accountMode[slot] = original);
    Accounts.accountMode[slot] = _OtherAccount();
    await tapKey(tester, 'screening.ai');
    expect(Screening.config['ai'], isFalse);
    expect(find.textContaining('账号或设置已变更'), findsWidgets);
  });

  testWidgets('AI and sync settings save incremental config values', (
    tester,
  ) async {
    await pumpPage(tester);

    await tapKey(tester, 'screening.ai');
    expect(Screening.config['ai'], isTrue);
    await tapKey(tester, 'screening.autoSync');
    expect(Screening.config['autoSync'], isTrue);

    await tapKey(tester, 'screening.threshold');
    await tester.enterText(find.byType(TextFormField), '62');
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
    expect(Screening.config['threshold'], 62);
    await tapKey(tester, 'screening.interestThreshold');
    await tester.enterText(find.byType(TextFormField), '0');
    await settle(tester);
    await tapVisible(tester, find.text('保存'));
    expect(Screening.config['interestThreshold'], 0);
    expect(Screening.config['threshold'], 62);

    await editField(tester, 'screening.base', 'https://api.example.test/v1');
    await editField(tester, 'screening.model', 'test-model');
    await editField(
      tester,
      'screening.key',
      'sk-secret-value',
      expectObscure: true,
    );
    await editField(tester, 'screening.prompt', '自定义提示词');

    await Screening.save({'username': 'old-user', 'token': 'old-token'});
    await tapKey(tester, 'screening.provider');
    await tapVisible(tester, find.text('webdav'));
    expect(Screening.config['provider'], 'webdav');
    expect(Screening.config['username'], '');
    expect(Screening.config['token'], '');
    expect(Screening.config['autoSync'], isFalse);

    await editField(tester, 'screening.repo', 'owner/repo');
    await editField(tester, 'screening.path', 'backup-dir');
    await editField(tester, 'screening.url', 'https://dav.example.test');
    await editField(tester, 'screening.username', 'alice');
    await editField(
      tester,
      'screening.token',
      'tok-secret-value',
      expectObscure: true,
    );
    await tapKey(tester, 'screening.autoSync');
    expect(Screening.config['autoSync'], isTrue);

    expect(Screening.config, {
      ..._defaultConfig(),
      'ai': true,
      'autoSync': true,
      'threshold': 62,
      'interestThreshold': 0,
      'base': 'https://api.example.test/v1',
      'model': 'test-model',
      'key': 'sk-secret-value',
      'prompt': '自定义提示词',
      'provider': 'webdav',
      'repo': 'owner/repo',
      'path': 'backup-dir',
      'url': 'https://dav.example.test',
      'username': 'alice',
      'token': 'tok-secret-value',
    });
  });

  testWidgets('sensitive values are masked and never rendered in clear', (
    tester,
  ) async {
    await Screening.save({
      'key': 'sk-very-secret',
      'token': 'tok-very-secret',
    });
    await pumpPage(tester);

    expect(find.textContaining('sk-very-secret'), findsNothing);
    expect(find.textContaining('tok-very-secret'), findsNothing);
    expect(find.text('已设置（••••••••）'), findsNWidgets(2));

    await tapKey(tester, 'screening.key');
    final keyField = tester.widget<TextField>(find.byType(TextField));
    expect(keyField.obscureText, isTrue);
    expect(keyField.controller?.text, 'sk-very-secret');
    await tester.binding.handlePopRoute();
    await settle(tester);

    await tapKey(tester, 'screening.token');
    final tokenField = tester.widget<TextField>(find.byType(TextField));
    expect(tokenField.obscureText, isTrue);
    await tester.binding.handlePopRoute();
    await settle(tester);
  });

  testWidgets('English labels and external sharing notice are visible', (
    tester,
  ) async {
    AppLanguage.restore('en');
    await pumpPage(tester);

    expect(find.text('Screening settings'), findsOneWidget);
    expect(find.text('Community screening'), findsOneWidget);
    expect(find.text('Enable community screening'), findsOneWidget);
    expect(find.text('Community categories'), findsOneWidget);
    expect(find.text('AI screening'), findsOneWidget);
    expect(find.text('Sync and cloud backup'), findsOneWidget);
    expect(find.text('External sharing and privacy'), findsOneWidget);
    expect(find.textContaining('without account cookies'), findsOneWidget);
    expect(
      find.textContaining('AI key is sent only'),
      findsOneWidget,
    );
    expect(find.textContaining('screening.json'), findsOneWidget);
    expect(find.textContaining('stored remotely'), findsOneWidget);
    expect(find.text('启用社区筛查'), findsNothing);
  });

  testWidgets('nullable Screening.lastError is shown when present', (
    tester,
  ) async {
    Screening.lastError = '请检查 AI 配置';
    await pumpPage(tester);
    expect(find.textContaining('请检查 AI 配置'), findsOneWidget);
    expect(find.textContaining('上次筛查错误'), findsOneWidget);
  });

  testWidgets('sync, backup, snapshot selection and restore actions', (
    tester,
  ) async {
    final adapter = _MockWebDavAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    await tester.runAsync(() async {
      await Screening.save({
        'provider': 'webdav',
        'url': 'https://dav.example.test',
        'token': 'test-token',
      });
      final box = GStorage.localCache;
      final configKey = box.keys.cast<String>().firstWhere(
        (key) => key.startsWith('screening.config.'),
      );
      final config = Map<String, dynamic>.from(box.get(configKey) as Map);
      config['dio'] = dio;
      await box.put(configKey, config);
    });
    await pumpPage(tester);

    final backup = find.byKey(const ValueKey('screening.backup'));
    await tester.ensureVisible(backup);
    await settle(tester);
    await tester.tap(backup);
    await settle(tester);
    expect(find.text('已创建云端备份'), findsOneWidget);
    expect(adapter.remote, isNotNull);
    final devices = adapter.remote!['devices'] as Map;
    final device = devices.values.first as Map;
    final snapshotId = (device['snapshots'] as List).first['id'] as String;

    final snapshots = find.byKey(const ValueKey('screening.snapshots'));
    await tester.ensureVisible(snapshots);
    await settle(tester);
    await tester.tap(snapshots);
    await settle(tester);
    expect(find.text(snapshotId), findsOneWidget);
    await tester.tap(find.text(snapshotId));
    await settle(tester);
    expect(find.text('已恢复所选快照'), findsOneWidget);

    final restoreLatest = find.byKey(const ValueKey('screening.restore'));
    await tester.ensureVisible(restoreLatest);
    await settle(tester);
    await tester.tap(restoreLatest);
    await settle(tester);
    expect(find.text('已从最近备份恢复'), findsOneWidget);

    final sync = find.byKey(const ValueKey('screening.sync'));
    await tester.ensureVisible(sync);
    await settle(tester);
    await tester.tap(sync);
    await settle(tester);
    expect(find.text('已双向同步'), findsOneWidget);
    expect(adapter.methods, containsAll(<String>['GET', 'PUT']));

    await tester.ensureVisible(snapshots);
    await settle(tester);
    await tester.tap(snapshots);
    await settle(tester);
    final requests = adapter.methods.length;
    await tester.runAsync(() => Screening.save({'path': 'different-folder'}));
    await tester.tap(find.text(snapshotId));
    await settle(tester);
    expect(find.text('账号或设置已变更，请重新选择'), findsOneWidget);
    expect(adapter.methods, hasLength(requests));
  });
}
