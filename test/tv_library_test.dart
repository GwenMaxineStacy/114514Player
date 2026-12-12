import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/pages/later/controller.dart';
import 'package:PiliPlus/pages/later/widgets/video_card_h_later.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:material_ui/material_ui.dart';

class _LaterController extends Fake implements BaseLaterController {
  @override
  final enableMultiSelect = RxBool(false);
  final selected = <LaterItemModel>[];
  final removals = <int>[];

  @override
  void onSelect(LaterItemModel item) => selected.add(item);

  @override
  void toViewDel(BuildContext context, int index, int aid) => removals.add(aid);
}

void main() {
  late _LaterController controller;
  late LaterItemModel item;
  late List<int> played;

  setUp(() {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    controller = _LaterController();
    item = LaterItemModel(
      aid: 12,
      cid: 34,
      title: 'Watch later',
      owner: Owner(name: 'Uploader'),
      duration: 60,
    );
    played = [];
  });

  Future<FocusNode> pumpCard(WidgetTester tester, {required bool tv}) async {
    isTelevision = tv;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 120,
            child: VideoCardHLater(
              ctr: controller,
              index: 0,
              videoItem: item,
              onViewLater: played.add,
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focus = Focus.of(tester.element(find.text(item.title!)));
    expect(focus.hasPrimaryFocus, isTrue);
    return focus;
  }

  testWidgets('Watch Later Menu opens once and Back restores OK playback', (
    tester,
  ) async {
    final card = await pumpCard(tester, tv: true);
    const menu = LogicalKeyboardKey.contextMenu;
    await tester.sendKeyDownEvent(menu);
    await tester.sendKeyRepeatEvent(menu);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsOneWidget);
    expect(find.text('移除'), findsOneWidget);
    expect(Focus.of(tester.element(find.text('多选'))).hasFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(card.hasPrimaryFocus, isTrue);
    await tester.sendKeyRepeatEvent(menu);
    await tester.sendKeyUpEvent(menu);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(controller.enableMultiSelect.value, isFalse);
    expect(controller.selected, isEmpty);
    expect(controller.removals, isEmpty);
    expect(played, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(played, [item.cid]);
    expect(find.byType(SimpleDialog), findsNothing);
  });

  testWidgets('phone Watch Later ignores Menu and keeps tap and long press', (
    tester,
  ) async {
    await pumpCard(tester, tv: false);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu), isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(controller.enableMultiSelect.value, isFalse);
    expect(played, isEmpty);

    final title = find.text(item.title!);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(played, [item.cid]);
    await tester.longPress(title);
    await tester.pumpAndSettle();
    expect(controller.enableMultiSelect.value, isTrue);
    expect(controller.selected, [item]);
    expect(controller.removals, isEmpty);
    expect(played, [item.cid]);
    expect(find.byType(SimpleDialog), findsNothing);
  });
}
