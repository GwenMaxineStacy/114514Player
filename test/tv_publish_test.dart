import 'dart:io';

import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/common/publish/common_publish_page.dart';
import 'package:PiliPlus/pages/common/publish/common_rich_text_pub_page.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/video/reply_new/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openEditor(WidgetTester tester, Widget editor) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/shared_preferences'),
    (call) async => <String, Object>{},
  );
  await tester.pumpWidget(
    GetMaterialApp(
      home: const Scaffold(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          navigationMode: isTelevision ? .directional : .traditional,
        ),
        child: child!,
      ),
    ),
  );
  final route = PublishRoute<void>(
    pageBuilder: (context, _, _) => editor,
  );
  tester.state<NavigatorState>(find.byType(Navigator)).push(route);
  await tester.pump();
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  late Directory directory;
  final previousTv = isTelevision;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_publish');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.userInfo = await Hive.openBox<UserInfoData>('userInfo');
  });

  setUp(() => isTelevision = true);
  tearDown(() {
    isTelevision = previousTv;
    Get.reset();
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('reply insert keeps the draft before autofocus', (tester) async {
    await openEditor(
      tester,
      ReplyPage(
        oid: 1,
        root: 0,
        parent: 0,
        replyType: 1,
        items: [RichTextItem.fromStart('草稿')],
      ),
    );
    final state = tester.state<CommonPublishPageState>(find.byType(ReplyPage));
    final route = ModalRoute.of(tester.element(find.byType(ReplyPage)))!;
    final more = tester.element(find.byIcon(Icons.add_circle_outline));
    Focus.of(more).requestFocus();
    await tester.pump();
    await press(tester, .select);
    await tester.pump(const Duration(milliseconds: 350));
    await press(tester, .arrowDown);
    expect(Focus.of(tester.element(find.text('插入内容'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(route.isCurrent, isFalse);
    Get.back(result: (title: '视频', url: 'video-link'));
    await tester.pumpAndSettle();
    final controller = state.editController as RichTextEditingController;
    expect(controller.text, '草稿视频 ');
    expect(controller.rawText, '草稿video-link ');
    expect(Focus.of(tester.element(find.text('插入内容'))).hasFocus, isTrue);
  });

  testWidgets('reply insert replaces only the selected text', (tester) async {
    await openEditor(
      tester,
      ReplyPage(
        oid: 1,
        root: 0,
        parent: 0,
        replyType: 1,
        items: [RichTextItem.fromStart('前旧后')],
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<CommonRichTextPubPageState>(
      find.byType(ReplyPage),
    );
    state.editController.selection = const TextSelection(
      baseOffset: 2,
      extentOffset: 1,
    );
    state.onInsertText('视频 ', .common, rawText: 'link ');
    expect(state.editController.text, '前视频 后');
    expect(state.editController.rawText, '前link 后');
    expect(state.editController.selection.extentOffset, 4);
  });

  testWidgets('D-pad reaches insert from the reply field', (tester) async {
    await openEditor(
      tester,
      const ReplyPage(oid: 1, root: 0, parent: 0, replyType: 1),
    );
    await tester.pumpAndSettle();
    final state = tester.state<CommonPublishPageState>(find.byType(ReplyPage));
    expect(state.focusNode.hasFocus, isTrue);
    await press(tester, .arrowDown);
    expect(state.focusNode.hasFocus, isFalse);
    final more = Focus.of(
      tester.element(find.byIcon(Icons.add_circle_outline)),
    );
    for (var step = 0; step < 6 && !more.hasFocus; step++) {
      await press(tester, .arrowLeft);
    }
    expect(more.hasFocus, isTrue);
    await press(tester, .select);
    await press(tester, .arrowDown);
    expect(Focus.of(tester.element(find.text('插入内容'))).hasFocus, isTrue);
  });

  testWidgets('a covering dialog keeps focus past autofocus', (tester) async {
    await openEditor(tester, SendDanmakuPanel(onSuccess: (_) {}));
    final state = tester.state<CommonPublishPageState>(
      find.byType(SendDanmakuPanel),
    );
    final dialog = DialogRoute<void>(
      context: tester.element(find.byType(SendDanmakuPanel)),
      builder: (_) => const AlertDialog(
        content: Focus(autofocus: true, child: Text('确认')),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).push(dialog);
    await tester.pumpAndSettle();
    expect(state.focusNode.hasFocus, isFalse);
    expect(Focus.of(tester.element(find.text('确认'))).hasFocus, isTrue);
  });

  testWidgets('touch still changes style outside TV mode', (tester) async {
    isTelevision = false;
    ({int mode, int fontSize, Color color})? saved;
    await openEditor(
      tester,
      SendDanmakuPanel(
        onSuccess: (_) => fail('unexpected publish'),
        onSaveDmConfig: (config) => saved = config,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.text_format));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小'));
    await tester.tap(find.text('底部'));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(saved?.fontSize, 18);
    expect(saved?.mode, 4);
  });

  testWidgets('TV autofocus and resume respect the toolbar', (tester) async {
    await openEditor(tester, SendDanmakuPanel(onSuccess: (_) {}));
    final state = tester.state<CommonPublishPageState>(
      find.byType(SendDanmakuPanel),
    );
    final style = Focus.of(tester.element(find.byIcon(Icons.text_format)))
      ..requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(style.hasFocus, isTrue);
    state
      ..didChangeAppLifecycleState(.paused)
      ..didChangeAppLifecycleState(.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(style.hasFocus, isTrue);
    state.focusNode.requestFocus();
    await tester.pump();
    state.didChangeAppLifecycleState(.paused);
    await tester.pump();
    expect(state.focusNode.hasFocus, isFalse);
    state.didChangeAppLifecycleState(.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(state.focusNode.hasFocus, isTrue);
  });

  testWidgets('selection and composition keep editor focus', (tester) async {
    await openEditor(tester, SendDanmakuPanel(onSuccess: (_) {}));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'abc');
    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 3,
    );
    await press(tester, .arrowRight);
    expect(field.focusNode!.hasFocus, isTrue);
    field.controller!.value = const TextEditingValue(
      text: 'abc',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    await press(tester, .arrowRight);
    expect(field.focusNode!.hasFocus, isTrue);
    field.controller!.clearComposing();
    await press(tester, .arrowRight);
    expect(Focus.of(tester.element(find.byIcon(Icons.clear))).hasFocus, isTrue);
  });

  testWidgets('D-pad edits danmaku style without sending', (tester) async {
    ({int mode, int fontSize, Color color})? saved;
    String? draft;
    await openEditor(
      tester,
      SendDanmakuPanel(
        onSuccess: (_) => fail('unexpected publish'),
        onSave: (value) => draft = value,
        onSaveDmConfig: (config) => saved = config,
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), '稿');
    await press(tester, .arrowLeft);
    expect(field.controller!.selection.extentOffset, 0);
    await press(tester, .arrowLeft);
    await press(tester, .select);
    await press(tester, .arrowDown);
    expect(Focus.of(tester.element(find.text('小'))).hasFocus, isTrue);
    await press(tester, .select);
    await press(tester, .arrowDown);
    await press(tester, .arrowRight);
    await press(tester, .enter);
    await press(tester, .arrowDown);
    await press(tester, .select);
    await press(tester, .arrowDown);
    for (var step = 0; step < 8; step++) {
      if (Focus.of(tester.element(find.byIcon(Icons.edit))).hasFocus) break;
      await press(tester, .arrowRight);
    }
    await press(tester, .select);
    expect(find.byType(AlertDialog), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.byIcon(Icons.edit))).hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(draft, '稿');
    expect(saved?.fontSize, 18);
    expect(saved?.mode, 5);
    expect(saved?.color, isNot(Colors.white));
  });
}
