import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/main/tv_resume_button.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:dio/dio.dart' show CancelToken, InterceptorsWrapper, Response;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart'
    show Get, GetMaterialApp, GetPage, GetResetExt, Inst, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Selections extends Fake implements MultiSelectBase {
  @override
  final enableMultiSelect = RxBool(false);
}

class _Settings extends Fake implements Box<dynamic> {
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => defaultValue;
}

class _Account extends Fake implements LoginAccount {
  @override
  bool get isLogin => true;

  @override
  int get mid => 42;
}

HistoryData _history(String title, {int progress = 42, int oid = 17}) =>
    HistoryData(
      list: [
        HistoryItemModel(
          title: title,
          history: History(business: 'archive', oid: oid, cid: 23),
          progress: progress,
        ),
      ],
    );

void main() {
  GStorage.setting = _Settings();
  group('resume sessions', () {
    final requests = <Completer<HistoryData?>>[];
    final opened = <String?>[];
    final progress = <int?>[];
    final slot = AccountType.heartbeat.index;
    late Account original;

    setUpAll(() async {
      GStorage.userInfo = await Hive.openBox<UserInfoData>(
        'userInfo',
        bytes: Uint8List(0),
      );
      // Creating the anonymous account can request a device ID.
      Request();
      final offline = InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, endsWith('/x/frontend/finger/spi'));
          handler.resolve(Response(requestOptions: options, data: {'code': -1}));
        },
      );
      Request.dio.interceptors.insert(0, offline);
      addTearDown(() => Request.dio.interceptors.remove(offline));
      original = Accounts.accountMode[slot];
    });
    tearDownAll(Hive.close);
    setUp(() {
      Accounts.accountMode[slot] = _Account();
      Get.put(AccountService()).isLogin.value = true;
      requests.clear();
      opened.clear();
      progress.clear();
    });
    tearDown(() {
      Accounts.accountMode[slot] = original;
      Get.reset();
    });

    Future<void> mount(WidgetTester tester, {bool signedIn = true}) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvResumeButton(
              loadHistory: (account, token) {
                expectSync(account, same(Accounts.history));
                final request = Completer<HistoryData?>();
                requests.add(request);
                return request.future;
              },
              openHistory: (item) async {
                opened.add(item.title);
                progress.add(item.playbackProgress);
              },
            ),
          ),
        ),
      );
      expect(requests, isEmpty);
      if (!signedIn) return;
      tester.widget<TextButton>(find.byType(TextButton)).onFocusChange!(true);
      expect(requests, hasLength(1));
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
    }

    testWidgets('signed out resume stays hidden and idle', (tester) async {
      Accounts.accountMode[slot] = AnonymousAccount();
      Get.find<AccountService>().isLogin.value = false;
      await mount(tester, signedIn: false);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TextButton), findsNothing);
      expect(requests, isEmpty);
    });

    testWidgets('empty history cannot open and blur stops polling', (
      tester,
    ) async {
      await mount(tester);
      requests.single.complete(HistoryData(list: []));
      await tester.pumpAndSettle();
      expect(find.text('暂无可续播的视频'), findsOneWidget);
      final button = tester.widget<TextButton>(find.byType(TextButton));
      button.onPressed!();
      await tester.pump();
      expect(opened, isEmpty);
      button.onFocusChange!(false);
      await tester.pump(const Duration(seconds: 3));
      expect(requests, hasLength(1));
    });

    testWidgets('confirm between polls gets the latest progress once', (
      tester,
    ) async {
      await mount(tester);
      requests.single.complete(_history('A'));
      await tester.pumpAndSettle();
      final press = tester
          .widget<TextButton>(find.byType(TextButton))
          .onPressed!;
      press();
      press();
      await tester.pump(const Duration(seconds: 2));
      expect(opened, isEmpty);
      expect(requests, hasLength(2));
      requests.last.complete(_history('A', progress: 87));
      await tester.pump();
      expect(opened, ['A']);
      expect(progress, [87000]);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    Future<VoidCallback> preview(WidgetTester tester) async {
      await mount(tester);
      requests.single.complete(_history('A'));
      await tester.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      return tester.widget<TextButton>(find.byType(TextButton)).onPressed!;
    }

    for (final polling in [false, true]) {
      testWidgets('confirm reuses preview on failure, polling=$polling', (
        tester,
      ) async {
        final press = await preview(tester);
        if (polling) await tester.pump(const Duration(seconds: 1));
        press();
        press();
        expect(requests, hasLength(2));
        if (polling) {
          requests.last.completeError(StateError('offline'));
        } else {
          requests.last.complete(null);
        }
        await tester.pumpAndSettle();
        expect(opened, ['A']);
        expect(progress, [42000]);
        expect(find.text('A'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets(
      'successful confirm replaces the preview with the latest video',
      (
        tester,
      ) async {
        final press = await preview(tester);
        press();
        requests.last.complete(_history('B', progress: 9, oid: 18));
        await tester.pumpAndSettle();
        expect(opened, ['B']);
        expect(progress, [9000]);
        expect(find.text('B'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('empty success clears preview even across a later failure', (
      tester,
    ) async {
      final press = await preview(tester);
      press();
      requests.last.complete(HistoryData(list: []));
      await tester.pumpAndSettle();
      expect(find.text('暂无可续播的视频'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      press();
      requests.last.complete(null);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('A'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('login rejection clears the preview before the next retry', (
      tester,
    ) async {
      final press = await preview(tester);
      press();
      requests.last.complete(HistoryData());
      await tester.pumpAndSettle();
      expect(find.text('A'), findsNothing);
      expect(find.text('获取失败，正在重试'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      press();
      requests.last.complete(null);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('failed confirm cannot reuse a replaced account preview', (
      tester,
    ) async {
      final press = await preview(tester);
      press();
      Accounts.accountMode[slot] = _Account();
      requests.last.complete(null);
      await tester.pumpAndSettle();
      expect(requests, hasLength(3));
      press();
      requests.last.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('A'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('history loader distinguishes transport and login failures', () async {
      var status = 200;
      var code = 0;
      final offline = InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, Api.historyList);
          expect(options.extra['account'], same(Accounts.history));
          expect(options.extra['silentHistoryRefresh'], isTrue);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: status,
              data: {
                'code': code,
                if (code == 0 && status == 200)
                  'data': {
                    'list': [
                      {
                        'title': 'A',
                        'history': {
                          'business': 'archive',
                          'oid': 17,
                          'cid': 23,
                        },
                      },
                    ],
                  },
              },
            ),
          );
        },
      );
      Request.dio.interceptors.insert(0, offline);
      addTearDown(() => Request.dio.interceptors.remove(offline));
      Future<HistoryData?> load() =>
          const TvResumeButton().loadHistory(Accounts.history, CancelToken());
      expect((await load())!.list!.single.title, 'A');
      status = -1;
      expect(await load(), isNull);
      status = 200;
      code = -101;
      expect(await load(), isNotNull);
      status = 401;
      expect(await load(), isNotNull);
    });

    testWidgets('resume retries errors inline and stops on disposal', (
      tester,
    ) async {
      await mount(tester);
      requests.single.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('获取失败，正在重试'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(requests, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
      requests.last.complete(_history('late'));
      await tester.pump(const Duration(seconds: 3));
      expect(requests, hasLength(2));
      expect(opened, isEmpty);
    });

    testWidgets('overdue resume retries immediately without overlap', (
      tester,
    ) async {
      await mount(tester);
      // Production uses a real Stopwatch, whereas pump only advances fake time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1100)),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(requests, hasLength(1));
      requests.single.complete(_history('first'));
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(requests, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final repeat in [false, true]) {
      testWidgets(
        'new session opens once after cancellation (repeat: $repeat)',
        (tester) async {
          await mount(tester);
          void press() =>
              tester.widget<TextButton>(find.byType(TextButton)).onPressed!();
          press();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          expect(requests, hasLength(2));
          press();
          requests.first.complete(_history('旧记录'));
          await tester.pump();
          expect(opened, isEmpty);
          if (repeat) press();
          requests.last.complete(_history('新记录'));
          await tester.pump();
          expect(opened, ['新记录']);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    for (final fail in [false, true]) {
      testWidgets('account changes during a request (failure: $fail)', (
        tester,
      ) async {
        await mount(tester);
        tester.widget<TextButton>(find.byType(TextButton)).onPressed!();
        Accounts.accountMode[slot] = _Account();
        if (fail) {
          requests.single.completeError(StateError('旧请求失败'));
        } else {
          requests.single.complete(_history('旧记录'));
        }
        await tester.pumpAndSettle();
        expect(requests, hasLength(2));
        expect(find.text('获取失败，正在重试'), findsNothing);
        requests.last.complete(_history('新记录'));
        await tester.pumpAndSettle();
        expect(find.text('新记录'), findsOneWidget);
        expect(opened, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets(
      'replacing the account invalidates the preview even with the same mid',
      (tester) async {
        await mount(tester);
        requests.single.complete(_history('旧记录'));
        await tester.pumpAndSettle();
        expect(find.text('旧记录'), findsOneWidget);
        Accounts.accountMode[slot] = _Account();
        tester.widget<TextButton>(find.byType(TextButton)).onPressed!();
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
        expect(find.text('旧记录'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  testWidgets(
    'history opens A with progress and restores focus after B and A',
    (
      tester,
    ) async {
      final previous = isTelevision;
      isTelevision = true;
      addTearDown(() {
        isTelevision = previous;
        Get.reset();
      });
      final selections = _Selections();
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(
              name: '/videoV',
              page: () => Scaffold(
                body: Builder(
                  builder: (context) {
                    final args =
                        ModalRoute.of(context)!.settings.arguments as Map;
                    if (args['cid'] == 33) return const Text('推荐 B');
                    return TextButton(
                      onPressed: () => PageUtils.toVideoPage(aid: 22, cid: 33),
                      child: const Text('从 A 打开推荐'),
                    );
                  },
                ),
              ),
            ),
          ],
          home: Scaffold(
            body:
                Column(
                  children: [
                    for (final title in ['首条', '历史 A'])
                      SizedBox(
                        height: 120,
                        child: HistoryItem(
                          item: HistoryItemModel(
                            title: title,
                            history: History(
                              business: 'archive',
                              oid: 17,
                              cid: 23,
                            ),
                            progress: 87,
                            authorName: 'Creator',
                            authorMid: 1,
                            videos: 1,
                            viewAt: 1000,
                          ),
                          ctr: selections,
                          onDelete: (_, _) => fail('Unexpected deletion'),
                        ),
                      ),
                  ],
                ).withBrowseFocus(
                  priority: (ancestor) =>
                      ancestor is HistoryItem ? .playable : null,
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final focus = Focus.of(
        tester.element(find.text('历史 A')),
        createDependency: false,
      );
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final open = find.text('从 A 打开推荐');
      final route = ModalRoute.of(tester.element(open))!;
      final arguments = route.settings.arguments as Map;
      expect(arguments['progress'], 87000);
      expect(arguments['fromHistory'], isTrue);
      expect(arguments['cid'], 23);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('推荐 B'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ModalRoute.of(tester.element(open)), same(route));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
    },
  );

  test(
    'resume polling measures from request start and catches up immediately',
    () {
      expect(
        resumeDelay(const Duration(milliseconds: 300)),
        const Duration(milliseconds: 700),
      );
      expect(resumeDelay(const Duration(seconds: 1)), Duration.zero);
      expect(resumeDelay(const Duration(milliseconds: 1250)), Duration.zero);
    },
  );
  test('resume skips non-video and incomplete entries and keeps the part', () {
    final part = HistoryItemModel(
      history: History(business: 'archive', oid: 17, cid: 23, page: 2),
      progress: 42,
    );
    final recent = latestTvVideo([
      HistoryItemModel(history: History(business: 'live', oid: 19)),
      HistoryItemModel(history: History(business: 'pgc', epid: 0)),
      HistoryItemModel(
        history: History(business: 'cheese'),
        uri: '/invalid',
      ),
      part,
      HistoryItemModel(history: History(business: 'pgc', epid: 25)),
    ]);
    expect(recent, same(part));
    expect(recent!.playbackProgress, 42000);
    final course = HistoryItemModel(
      history: History(business: 'cheese'),
      uri: 'bilibili://cheese/play/ep18',
    );
    expect(latestTvVideo([course, part]), same(course));
  });

  test('latest completed episode replays and empty history hides shortcut', () {
    final episode = HistoryItemModel(
      history: History(business: 'pgc', epid: 42),
      progress: -1,
    );
    expect(latestTvVideo([episode])!.playbackProgress, 0);
    expect(latestTvVideo([]), isNull);
  });
}
