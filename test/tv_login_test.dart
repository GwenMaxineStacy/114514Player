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

class LocalAccount extends Fake implements LoginAccount {
  @override
  int get mid => 1234;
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
  @override
  Future<void> refreshQRCode() async {
    refreshes++;
    codeInfo.value = Success((authCode: 'sample', url: 'sample-$refreshes'));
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
  for (final tab in [0, 1, 3]) {
    testWidgets('refresh QR and reach login field on tab $tab', (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 540));
      final controller = LocalLogin();
      await tester.pumpWidget(
        TvFocusOutline(
          child: MaterialApp(
            navigatorKey: Get.key,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(navigationMode: NavigationMode.directional),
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
      Future<void> press(List<LogicalKeyboardKey> keys) async {
        for (final key in keys) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }
      }

      expect(controller.tabController.index, 2);
      expect(
        Focus.of(tester.element(find.text('刷新二维码'))).hasPrimaryFocus,
        isTrue,
      );
      final refreshes = controller.refreshes;
      await press([ok, menu, left]);
      const labels = ['密码', '短信', '扫码', 'Cookie'];
      final current = labels.indexWhere(
        (label) => Focus.of(tester.element(find.text(label).first)).hasFocus,
      );
      expect(current, greaterThanOrEqualTo(0));
      await press([
        for (var index = 0; index < (tab - current).abs(); index++)
          tab < current ? up : down,
        ok,
        right,
      ]);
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
      await press([ok]);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.hide();
      await press([down]);
      expect(primaryFocus, isNot(same(original)));
      expect(primaryFocus, isNot(isA<FocusScopeNode>()));
      await press([up]);
      expect(primaryFocus, same(original));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
