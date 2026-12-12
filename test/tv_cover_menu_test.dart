import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/fav/fav_pgc/list.dart';
import 'package:PiliPlus/models_new/live/live_search/room_item.dart';
import 'package:PiliPlus/models_new/pgc/pgc_index_result/list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_rank/pgc_rank_item_model.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/episode.dart';
import 'package:PiliPlus/pages/live_search/widgets/live_search_room.dart';
import 'package:PiliPlus/pages/pgc/widgets/pgc_card_v.dart';
import 'package:PiliPlus/pages/pgc/widgets/pgc_card_v_timeline.dart';
import 'package:PiliPlus/pages/pgc_index/widgets/pgc_card_v_pgc_index.dart';
import 'package:PiliPlus/pages/rank/zone/widget/pgc_rank_item.dart';
import 'package:PiliPlus/pages/search_panel/all/widgets/activity.dart';
import 'package:PiliPlus/pages/search_panel/all/widgets/user.dart';
import 'package:PiliPlus/pages/search_panel/article/widgets/item.dart';
import 'package:PiliPlus/pages/search_panel/live/widgets/item.dart';
import 'package:PiliPlus/pages/search_panel/pgc/widgets/item.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetMaterialApp, GetResetExt;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const cover = 'https://example.invalid/img.jpg';
const title = [(text: 'result', isEm: true)];

Future<FocusNode> mountCard(WidgetTester tester, Widget child, double width, double height) async {
  await tester.pumpWidget(GetMaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(navigationMode: .directional),
      child: child!,
    ),
    home: Scaffold(body: SizedBox(width: width, height: height, child: child)),
  ));
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  await tester.pumpAndSettle();
  return FocusManager.instance.primaryFocus!;
}

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);
  final previousTv = isTelevision;
  setUp(() => isTelevision = true);
  tearDown(() {
    Get.reset();
    isTelevision = previousTv;
  });
  for (final (card, width, height) in <(Widget,double,double)>[
    (PgcCardV(item: FavPgcItemModel(title: 'result', cover: cover)), 150, 300),
    (PgcCardVTimeline(item: Episode(title: 'result', cover: cover)), 150, 300),
    (PgcCardVPgcIndex(item: PgcIndexItem(title: 'result', cover: cover)), 150, 300),
    (PgcRankItem(item: PgcRankItemModel.fromJson({'title': 'result','cover':cover,'stat':<String,dynamic>{}})), 480, 155),
    (SearchPgcItem(item: SearchPgcItemModel(title: title, cover: cover)), 480, 160),
    (SearchArticleItem(item: SearchArticleItemModel(title: title,imageUrls:[cover])), 480, 140),
    (SearchActivityItem(item: SearchActivity(url: '', title: 'result', cover: cover)), 480, 150),
    (LiveCardVSearch(item: LiveSearchRoomItemModel(title:'result',cover:cover)), 250, 240),
    (LiveItem(liveItem: SearchLiveItemModel(title: title,uname:'owner',cateName:'cate',cover:cover)), 250, 240),
    (SearchAllUserItem(item: SearchUser(uname:'owner',level:1,fans:1,videos:1,res:[
      SearchVideoItemModel.fromJson({'title':'result','aid':1,'play':1,'duration':'10:11','pubdate':1700000000})
    ])), 520, 285),
  ]) {
    testWidgets('${card.runtimeType} focused menu', (tester) async {
      var focus = await mountCard(tester,card,width,height);
      const menu = LogicalKeyboardKey.contextMenu;
      final isVideo = card is SearchAllUserItem;
      if (isVideo) {
        expect(await tester.sendKeyEvent(menu), isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        focus = FocusManager.instance.primaryFocus!;
      }
      expect(await tester.sendKeyDownEvent(menu), isTrue);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(menu);
      await tester.pumpAndSettle();
      final titleWidget = tester.widget<SelectionText>(find.byType(SelectionText));
      expect(titleWidget.data, 'result');
      final action = isVideo ? '稍后再看' : '保存封面图';
      expect(find.byTooltip(action), findsOneWidget);
      for (final key in [LogicalKeyboardKey.arrowDown,LogicalKeyboardKey.arrowRight,LogicalKeyboardKey.arrowRight]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      final icon = isVideo ? Icons.watch_later_outlined : Icons.download;
      expect(Focus.of(tester.element(find.byIcon(icon))).hasFocus, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(menu);
      await tester.sendKeyUpEvent(menu);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionText), findsNothing);
      expect(focus.hasPrimaryFocus,isTrue);
    });
  }
  testWidgets('no cover and no action', (tester) async {
    await mountCard(tester, LiveCardVSearch(item: LiveSearchRoomItemModel(title:'empty')), 250, 240);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu),isFalse);
  });
  testWidgets('TV contents menu targets the focused card', (tester) async {
    await mountCard(tester, Row(children:[
      for (final name in ['left','right'])
        SizedBox(width:150, child:PgcCardV(item: FavPgcItemModel(title:name,cover:cover))),
    ]), 400, 300);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tvContentsMenu, physicalKey: PhysicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(tester.widget<SelectionText>(find.byType(SelectionText)).data, 'right');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });
  testWidgets('phone long press', (tester) async {
    isTelevision = false;
    await mountCard(tester, PgcCardV(item: FavPgcItemModel(title:'result',cover:cover)),150,300);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu),isFalse);
    await tester.longPress(find.text('result'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionText), findsOneWidget);
  });
}
