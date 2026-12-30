import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/tv.dart' as tv;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => tv.isTelevision = false);
  testWidgets('TV focus and select invoke a gesture once; mobile retains its detector', (tester) async {
    var taps = 0;
    final detector = GestureDetector(onTap: () => taps++, child: const Text('打开'));
    tv.isTelevision = false;
    expect(identical(detector, detector.withRemoteFocus()), isTrue);
    tv.isTelevision = true;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: detector.withRemoteFocus())));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(taps, 1);
  });
  testWidgets('TV slider adjusts, commits and releases vertical focus', (tester) async {
    tv.isTelevision = true;
    var value = .5;
    double? committed;
    final sliderFocus = FocusNode(), buttonFocus = FocusNode();
    addTearDown(sliderFocus.dispose);
    addTearDown(buttonFocus.dispose);
    await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional), child: child!), home: Scaffold(body: StatefulBuilder(builder: (ctx, update) => Column(children: [
      Slider(focusNode: sliderFocus, value: value, divisions: 4, onChanged: (v) => update(() => value = v), onChangeEnd: (v) => committed = v),
      TextButton(focusNode: buttonFocus, onPressed: () {}, child: const Text('确定')),
    ])))));
    sliderFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(value, .75);
    expect(committed, .75);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(buttonFocus.hasFocus, isTrue);
  });
  testWidgets('reorder actions honor locked first folder and last boundary', (tester) async {
    final moves = <(int,int)>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: remoteReorderButtons(index: 1, count: 3, firstMovable: 1, onMove: (a,b) => moves.add((a,b))))));
    expect(tester.widget<IconButton>(find.byType(IconButton).first).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(moves, [(1,2)]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: remoteReorderButtons(index: 2, count: 3, firstMovable: 1, onMove: (a,b) => moves.add((a,b))))));
    expect(tester.widget<IconButton>(find.byType(IconButton).last).onPressed, isNull);
  });
}

