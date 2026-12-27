import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/login/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

class LocalAccount extends Fake implements LoginAccount {
  @override
  int get mid => 1234;
  @override
  int? get expiresIn => null;
}

class LocalAccounts extends Fake implements Box<LoginAccount> {
  @override
  Map<dynamic, LoginAccount> toMap() => {'1234': LocalAccount()};
}

class Settings extends Fake implements Box<dynamic> {
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => defaultValue;
}

class LocalLogin extends LoginPageController {
  int refreshes = 0;
  int polls = 0;
  bool failRefresh = false;
  bool expired = false;
  Completer<void>? delayedRequest;
  Completer<Map<String, dynamic>>? delayedPoll;

  @override
  Future<LoadingState<({String authCode, String url})>> requestQRCode() async {
    refreshes++;
    await delayedRequest?.future;
    if (failRefresh) return const Error('Offline');
    return Success((authCode: 'sample', url: 'sample-$refreshes'));
  }

  @override
  Future<Map<String, dynamic>> pollQRCode(String authCode) async {
    polls++;
    if (delayedPoll case final pending?) return pending.future;
    return {'status': false, 'code': expired ? 86038 : 0, 'msg': '等待扫码'};
  }

  @override
  Future<void> sendSmsCode() async => smsSendCooldown.value = 60;
  @override
  Future<void> loginByPassword() async => fail('Unexpected password action');
  @override
  Future<void> loginBySmsCode() async => fail('Unexpected SMS action');
  @override
  Future<void> loginByCookie() async => fail('Unexpected cookie action');
}

const up = LogicalKeyboardKey.arrowUp;
const down = LogicalKeyboardKey.arrowDown;
const left = LogicalKeyboardKey.arrowLeft;
const right = LogicalKeyboardKey.arrowRight;
const ok = LogicalKeyboardKey.select;
const menu = LogicalKeyboardKey.contextMenu;

Future<LocalLogin> mountLogin(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(960, 540));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = LocalLogin();
  await tester.pumpWidget(
    TvFocusOutline(
      child: MaterialApp(
        navigatorKey: Get.key,
        onGenerateRoute: (settings) {
          final route = Uri.parse(settings.name!);
          expect(route.path, '/webview');
          return MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Text(route.queryParameters['url']!),
            ),
          );
        },
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            navigationMode: NavigationMode.directional,
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            Get.routing.route = ModalRoute.of(context);
            Get.put<LoginPageController>(controller);
            return const LoginPage();
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> unmountLogin(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  Get.delete<LoginPageController>();
}

Future<void> pressKeys(
  WidgetTester tester,
  List<LogicalKeyboardKey> keys,
) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

bool focused(WidgetTester tester, String text) =>
    Focus.of(tester.element(find.text(text).first)).hasFocus;

void main() {
  isTelevision = true;
  GStorage.setting = Settings();
  Accounts.account = LocalAccounts();
  tearDown(Get.reset);
  testWidgets('remote leaves a multiline field only at the outer lines', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'first\nmiddle\nlast');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      TvFocusOutline(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextButton(onPressed: () {}, child: const Text('above')),
                TextField(
                  autofocus: true,
                  controller: controller,
                  maxLines: null,
                ),
                TextButton(onPressed: () {}, child: const Text('below')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    for (final direction in [up, down]) {
      if (direction == down) await tester.sendKeyEvent(down);
      await tester.pumpAndSettle();
      controller.selection = const TextSelection.collapsed(offset: 8);
      await tester.pump();
      await tester.sendKeyEvent(direction);
      await tester.pumpAndSettle();
      expect(field.hasFocus, isTrue);
      expect(controller.selection.extentOffset, direction == up ? 2 : 15);
      await tester.sendKeyEvent(direction);
      await tester.pumpAndSettle();
      final label = direction == up ? 'above' : 'below';
      expect(
        Focus.of(tester.element(find.text(label))).hasFocus,
        isTrue,
        reason: '$label $primaryFocus ${controller.selection}',
      );
    }
  });
  testWidgets('account picker lets the remote reach confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: Get.key,
        home: const Scaffold(body: Text('home')),
      ),
    );
    LoginPageController.switchAccountDialog(tester.element(find.text('home')));
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Focus.of(tester.element(find.text('0'))).requestFocus();
    await tester.pumpAndSettle();
    await press(down);
    expect(Focus.of(tester.element(find.text('1234'))).hasFocus, isTrue);
    await press(ok);
    await press(down);
    if (Focus.of(tester.element(find.text('取消'))).hasFocus) await press(right);
    expect(Focus.of(tester.element(find.text('确定'))).hasFocus, isTrue);
    await press(left);
    await press(ok);
    expect(find.text('确定'), findsNothing);
    expect(Accounts.main.isLogin, isFalse);
  });
  testWidgets('TV fits a large QR, its actions and policies at 960x540', (
    tester,
  ) async {
    final controller = await mountLogin(tester);
    final code = tester.getRect(find.byType(PrettyQrView));
    expect(code.width, greaterThanOrEqualTo(460));
    expect(code.height, code.width);
    expect(code.top, greaterThanOrEqualTo(0));
    expect(code.bottom, lessThanOrEqualTo(540));
    expect(find.textContaining('sample-'), findsNothing);
    expect(focused(tester, '刷新二维码'), isTrue);
    await pressKeys(tester, [down, ok]);
    expect(find.text('复制扫码链接'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await pressKeys(tester, [left]);
    expect(focused(tester, '扫码'), isTrue);
    await pressKeys(tester, [down, down, down, down]);
    expect(focused(tester, '用户协议'), isTrue);
    for (final (label, path) in [
      ('用户协议', 'protocal/licence.html'),
      ('隐私政策', 'privacy-h5.html'),
    ]) {
      if (label == '隐私政策') await pressKeys(tester, [down]);
      expect(focused(tester, label), isTrue);
      await pressKeys(tester, [ok]);
      expect(
        find.text('https://www.bilibili.com/blackboard/$path'),
        findsOneWidget,
      );
      final polls = controller.polls;
      await tester.pump(const Duration(seconds: 2));
      expect(controller.polls, polls);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(focused(tester, label), isTrue);
    }
    expect(controller.tabController.index, 2);
    await pressKeys(tester, [menu, right]);
    expect(focused(tester, '刷新二维码'), isTrue);
    await unmountLogin(tester);
  });

  testWidgets('server expiry, failed refresh and retry keep focus', (
    tester,
  ) async {
    final controller = await mountLogin(tester);
    await pressKeys(tester, [down]);
    expect(focused(tester, '更多操作'), isTrue);
    controller.expired = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('二维码已过期'), findsOneWidget);
    expect(find.byType(PrettyQrView), findsNothing);
    expect(focused(tester, '刷新二维码'), isTrue);
    controller.failRefresh = true;
    await pressKeys(tester, [ok]);
    expect(find.text('二维码加载失败'), findsOneWidget);
    expect(focused(tester, '刷新二维码'), isTrue);
    controller
      ..failRefresh = false
      ..expired = false;
    await pressKeys(tester, [LogicalKeyboardKey.enter]);
    expect(controller.qrCodeLeftTime.value, 180);
    expect(controller.statusQRCode.value, isEmpty);
    expect(find.byType(PrettyQrView), findsOneWidget);
    expect(focused(tester, '刷新二维码'), isTrue);
    await unmountLogin(tester);
  });

  testWidgets('local expiry hides the old code until refreshed', (
    tester,
  ) async {
    final controller = await mountLogin(tester);
    await tester.pump(const Duration(seconds: 180));
    await tester.pumpAndSettle();
    expect(controller.qrCodeLeftTime.value, 0);
    expect(find.byType(PrettyQrView), findsNothing);
    expect(find.text('二维码已过期'), findsOneWidget);
    await pressKeys(tester, [ok]);
    expect(find.text('180 秒后过期'), findsOneWidget);
    await unmountLogin(tester);
  });

  testWidgets('refresh ignores duplicate presses and stale poll results', (
    tester,
  ) async {
    final controller = await mountLogin(tester);
    final poll = controller.delayedPoll = Completer<Map<String, dynamic>>();
    await tester.pump(const Duration(seconds: 1));
    final request = controller.delayedRequest = Completer<void>();
    await pressKeys(tester, [ok, ok]);
    expect(controller.refreshes, 2);
    expect(find.text('正在获取二维码'), findsOneWidget);
    expect(find.byType(PrettyQrView), findsNothing);
    request.complete();
    await tester.pumpAndSettle();
    poll.complete({'status': false, 'code': 86038});
    await tester.pumpAndSettle();
    expect(controller.qrCodeLeftTime.value, 180);
    expect(controller.codeInfo.value.data.url, 'sample-2');
    expect(focused(tester, '刷新二维码'), isTrue);
    await unmountLogin(tester);
  });

  for (final (tab, steps, label) in [
    (0, 1, '密码'),
    (1, 2, '短信'),
    (3, 3, 'Cookie'),
  ]) {
    testWidgets('refresh QR and reach login field on tab $tab', (tester) async {
      final controller = await mountLogin(tester);
      expect(controller.tabController.index, 2);
      expect(
        Focus.of(tester.element(find.text('刷新二维码'))).hasPrimaryFocus,
        isTrue,
      );
      final refreshes = controller.refreshes;
      await pressKeys(tester, [ok, left, ...List.filled(steps, down)]);
      expect(focused(tester, label), isTrue);
      await pressKeys(tester, [tab == 1 ? ok : right]);
      expect(controller.refreshes, refreshes + 1);
      expect(controller.tabController.index, tab);
      final field = switch (tab) {
        0 => controller.usernameTextController,
        1 => controller.telTextController,
        _ => controller.cookieTextController,
      };
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('1234');
      await tester.pumpAndSettle();
      expect(field.text, '1234');
      final original = primaryFocus;
      tester.testTextInput.hide();
      await pressKeys(tester, [ok]);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.hide();
      await pressKeys(tester, [down]);
      expect(primaryFocus, isNot(same(original)));
      expect(primaryFocus, isNot(isA<FocusScopeNode>()));
      await pressKeys(tester, [up]);
      expect(primaryFocus, same(original));
      if (tab == 3) {
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
      }
      await pressKeys(tester, [menu]);
      expect(focused(tester, label), isTrue);
      await pressKeys(tester, [...List.filled(steps, up), ok]);
      expect(focused(tester, '刷新二维码'), isTrue);
      expect(controller.tabController.index, 2);
      await unmountLogin(tester);
    });
  }
}
