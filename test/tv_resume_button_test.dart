import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/main/tv_resume_button.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetResetExt, Inst;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Account extends Fake implements LoginAccount {
  @override
  bool get isLogin => true;

  @override
  int get mid => 42;
}

HistoryData _history(String title) => HistoryData(
  list: [
    HistoryItemModel(
      title: title,
      history: History(business: 'archive', oid: 17, cid: 23),
      progress: 42,
    ),
  ],
);

void main() {
  group('resume sessions', () {
    final requests = <Completer<HistoryData?>>[];
    final opened = <String?>[];
    final slot = AccountType.heartbeat.index;
    late Account original;

    setUpAll(() async {
      GStorage.userInfo = await Hive.openBox<UserInfoData>(
        'userInfo',
        bytes: Uint8List(0),
      );
      original = Accounts.accountMode[slot];
    });
    tearDownAll(Hive.close);
    setUp(() {
      Accounts.accountMode[slot] = _Account();
      Get.put(AccountService()).isLogin.value = true;
      requests.clear();
      opened.clear();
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
              openHistory: (item) async => opened.add(item.title),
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
      part,
      HistoryItemModel(history: History(business: 'pgc', epid: 25)),
    ]);
    expect(recent, same(part));
    expect(recent!.playbackProgress, 42000);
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
