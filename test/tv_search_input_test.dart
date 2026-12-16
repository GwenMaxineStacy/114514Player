import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search/widgets/tv_search_controls.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('TV query edits inline and Back preserves text before exit', (
    tester,
  ) async {
    final controller = TextEditingController();
    final query = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(query.dispose);
    final searches = <String>[];
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => TvFocusOutline(child: child!),
        home: const Material(child: Text('首页')),
      ),
    );
    Navigator.of(tester.element(find.text('首页'))).push(
      MaterialPageRoute<void>(
        builder: (_) => TvPageColumns(
          width: 212,
          actions: [
            TvSearchInput(
              controller: controller,
              focusNode: query,
              onChanged: changes.add,
              onSearch: () => searches.add(controller.text),
            ),
            FilledButton(onPressed: () {}, child: const Text('搜索')),
          ],
          body: TextButton(onPressed: () {}, child: const Text('历史')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(query.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    await press(.enter);
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.descendant(
        of: find.byType(TvPageColumns),
        matching: find.byType(TextField),
      ),
      findsOneWidget,
    );
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), '中文123');
    expect(changes, ['中文123']);
    await press(.arrowLeft);
    expect(controller.selection.extentOffset, 4);
    await press(.arrowRight);
    expect(controller.selection.extentOffset, 5);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(query.hasPrimaryFocus, isTrue);
    expect(find.text('中文123'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await press(.select);
    await press(.arrowDown);
    expect(
      Focus.of(
        tester.element(find.text('完成输入')),
        createDependency: false,
      ).hasPrimaryFocus,
      isTrue,
    );
    await press(.enter);
    expect(query.hasPrimaryFocus, isTrue);
    await press(.enter);
    await press(.escape);
    expect(query.hasPrimaryFocus, isTrue);
    expect(searches, isEmpty);
    await press(.enter);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(searches, ['中文123']);
    expect(query.hasPrimaryFocus, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
  });
}
