import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;
import 'package:material_ui/material_ui.dart';

class _SearchItem extends HorizontalVideoModel {}

class _HomeItem extends BaseRcmdVideoItemModel {}

Widget _cards({String goto = 'av', VoidCallback? onTap}) {
  final home = _HomeItem()
    ..goto = goto
    ..title = 'Home'
    ..bvid = 'BVhome';
  final search = _SearchItem()
    ..title = 'Search'
    ..pubdate = 1700000000
    ..bvid = 'BVsearch';
  for (final item in <BaseVideoItemModel>[home, search]) {
    item
      ..owner = Owner(name: 'Uploader')
      ..stat = Stat.fromJson({'view': 1, 'danmaku': 2});
  }
  return MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          SizedBox(width: 240, height: 270, child: VideoCardV(videoItem: home)),
          SizedBox(
            width: 480,
            height: 120,
            child: VideoCardH(videoItem: search, onTap: onTap),
          ),
        ],
      ),
    ),
  );
}

void main() {
  setUp(() {
    final previous = isTelevision;
    addTearDown(() => isTelevision = previous);
    isTelevision = true;
    MineController.anonymity = RxBool(false);
  });

  testWidgets('related video counts fit the narrow TV sidebar', (tester) async {
    final item = _SearchItem()
      ..title = 'Related'
      ..pubdate = 1700000000
      ..bvid = 'BVrelated'
      ..owner = Owner(name: 'Uploader')
      ..stat = Stat.fromJson({'view': 1484000, 'danmaku': 3437});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 282,
            height: 100,
            child: VideoCardH(videoItem: item),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Related'), findsOneWidget);
  });

  testWidgets('TV has one stop per card and opens only its own menu', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(_cards(onTap: () => taps++));
    for (final (title, bvid) in [('Home', 'BVhome'), ('Search', 'BVsearch')]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focus = Focus.of(tester.element(find.text(title)));
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text(bvid), findsOneWidget);
      expect(find.textContaining('BV'), findsOneWidget);
      expect(Focus.of(tester.element(find.text(bvid))).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(find.text(bvid))).hasFocus, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.contextMenu);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text(bvid), findsNothing);
      expect(focus.hasPrimaryFocus, isTrue);
    }
    expect(taps, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('a home picture has no menu shortcut', (tester) async {
    await tester.pumpWidget(_cards(goto: 'picture'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Home'))).hasPrimaryFocus, isTrue);
    expect(find.byType(VideoPopupMenu), findsOneWidget);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu), isFalse);
    await tester.pumpAndSettle();
    expect(find.textContaining('BV'), findsNothing);
  });

  testWidgets('phone keeps touch menus and card tap', (tester) async {
    isTelevision = false;
    var taps = 0;
    await tester.pumpWidget(_cards(onTap: () => taps++));
    Focus.of(tester.element(find.text('Search'))).requestFocus();
    await tester.pumpAndSettle();
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu), isFalse);
    await tester.pumpAndSettle();
    expect(find.textContaining('BV'), findsNothing);
    for (final (index, bvid) in [(0, 'BVhome'), (1, 'BVsearch')]) {
      await tester.tap(find.byType(VideoPopupMenu).at(index));
      await tester.pumpAndSettle();
      expect(find.text(bvid), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Search'));
    expect(taps, 1);
  });
}
