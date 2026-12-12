import 'dart:io';

import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/models/common/fav_order_type.dart';
import 'package:PiliPlus/pages/common/search/common_search_page.dart';
import 'package:PiliPlus/pages/dynamics_create/view.dart';
import 'package:PiliPlus/pages/dynamics_create_reserve/view.dart';
import 'package:PiliPlus/pages/dynamics_create_vote/view.dart';
import 'package:PiliPlus/pages/fav_search/controller.dart';
import 'package:PiliPlus/pages/fav_search/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const down = LogicalKeyboardKey.arrowDown;
const up = LogicalKeyboardKey.arrowUp;
const right = LogicalKeyboardKey.arrowRight;
const select = LogicalKeyboardKey.select;
const enter = LogicalKeyboardKey.enter;

Future<void> showPage(WidgetTester tester, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(960, 540));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: Get.key,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          navigationMode: NavigationMode.directional,
        ),
        child: child!,
      ),
      home: Builder(
        builder: (context) {
          Get.routing.route = ModalRoute.of(context);
          return Scaffold(body: page);
        },
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void expectFocused(WidgetTester tester, String text) {
  final context = tester.element(find.text(text).last);
  expect(Focus.of(context).hasPrimaryFocus, isTrue, reason: text);
}

Future<void> choose(WidgetTester tester, String previous, String next) async {
  final trigger = FocusManager.instance.primaryFocus!;
  await press(tester, select);
  expect(find.text(next), findsOneWidget);
  expectFocused(tester, previous);
  await press(tester, down);
  expectFocused(tester, next);
  await press(tester, enter);
  expect(trigger.hasPrimaryFocus, isTrue);
  await press(tester, enter);
  expectFocused(tester, next);
  await press(tester, up);
  expectFocused(tester, previous);
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(trigger.hasPrimaryFocus, isTrue);
  await press(tester, select);
  expectFocused(tester, next);
  await press(tester, up);
  await press(tester, select);
  expect(trigger.hasPrimaryFocus, isTrue);
}

void main() {
  late Directory directory;
  final previousTv = isTelevision;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_form_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    isTelevision = true;
  });
  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
    await directory.delete(recursive: true);
  });
  tearDown(Get.reset);

  for (final submit in [false, true]) {
    final action = submit ? 'IME action' : 'D-pad';
    testWidgets('favorite input to sort via $action', (tester) async {
      Get.routing.args = {'type': 0, 'mediaId': 1, 'isOwner': true};
      await showPage(tester, const FavSearchPage());
      final state = tester.state<CommonSearchPageState>(
        find.byType(FavSearchPage),
      );
      final controller = state.controller as FavSearchController
        ..isLoading = true;
      await tester.enterText(find.byType(TextField), '检索');
      await tester.pumpAndSettle();
      if (submit) {
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
      } else {
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(controller.editController.selection.extentOffset, 1);
        await press(tester, right);
        expect(controller.focusNode.hasPrimaryFocus, isTrue);
        await press(tester, right);
        await press(tester, right);
        await press(tester, right);
      }
      expect(
        Focus.of(tester.element(find.byIcon(Icons.sort))).hasPrimaryFocus,
        isTrue,
      );
      await choose(tester, '最近收藏', '最多播放');
      expect(controller.order.value, FavOrderType.mtime);
      expect(controller.editController.text, '检索');
    });

    testWidgets('dynamic body to reply and privacy via $action', (
      tester,
    ) async {
      await showPage(tester, const CreateDynPanel());
      final body = tester.widget<RichTextField>(find.byType(RichTextField));
      expect(body.focusNode!.hasPrimaryFocus, isTrue);
      await press(tester, up);
      await tester.enterText(find.byType(TextField), '动态标题');
      if (submit) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      } else {
        await press(tester, down);
      }
      expect(body.focusNode!.hasPrimaryFocus, isTrue);
      final editor = tester.state<RichTextFieldState>(
        find.byType(RichTextField),
      );
      editor.editableTextKey.currentState!.updateEditingValueWithDeltas(const [
        TextEditingDeltaInsertion(
          oldText: '',
          textInserted: '一行\n正文',
          insertionOffset: 0,
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange.empty,
        ),
      ]);
      await tester.pumpAndSettle();
      await press(tester, up);
      expect(body.focusNode!.hasPrimaryFocus, isTrue);
      expect(body.controller.selection.extentOffset, lessThan(3));
      await press(tester, down);
      expect(body.focusNode!.hasPrimaryFocus, isTrue);
      if (submit) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      } else {
        await press(tester, down);
      }
      await choose(tester, '允许评论', '关闭评论');
      await press(tester, down);
      await choose(tester, '所有人可见', '仅自己可见');
      expect(body.controller.text, '一行\n正文');
      expect(find.text('动态标题'), findsOneWidget);
    });

    testWidgets('vote input to choice count via $action', (tester) async {
      await showPage(tester, const CreateVotePage());
      for (final text in ['标题', '说明', '绿色', '蓝色']) {
        if (text == '标题') {
          await tester.enterText(find.byType(TextFormField).first, text);
        } else {
          tester.testTextInput.enterText(text);
        }
        await tester.pumpAndSettle();
        if (submit) {
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        } else {
          await press(tester, down);
        }
      }
      expectFocused(tester, ' 添加选项');
      await press(tester, down);
      expectFocused(tester, '单选/多选');
      await choose(tester, '单选', '最多选2项');
      expect(find.text('蓝色'), findsOneWidget);
    });

    testWidgets('reservation input to type via $action', (tester) async {
      await showPage(tester, const CreateReservePage());
      await tester.enterText(find.byType(TextFormField), '标题内容');
      await tester.pumpAndSettle();
      if (submit) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      } else {
        await press(tester, up);
      }
      await press(tester, up);
      await choose(tester, '公开直播', '大航海直播');
      expect(find.text('标题内容'), findsOneWidget);
    });
  }
}
