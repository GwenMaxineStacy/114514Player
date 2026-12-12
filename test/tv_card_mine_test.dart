import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/models_new/sub/sub/list.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/main/tv_main_focus.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/view.dart';
import 'package:PiliPlus/pages/mine/widgets/tv_mine_columns.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart'
    show Get, GetMaterialApp, GetResetExt, Inst, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

Future<MineController> _mount(
  WidgetTester tester, {
  bool signedIn = true,
}) async {
  final account = Get.put(AccountService());
  account.isLogin.value = signedIn;
  Get.put(MainController());
  final mine = Get.put(MineController());
  if (signedIn) {
    mine.userInfo.value = UserInfoData(uname: '我的账号');
    mine.favCtr!
      ..isEnd = true
      ..loadingState.value = Success(
        List.generate(
          20,
          (index) => FavFolderInfo(id: index, title: '收藏$index'),
        ),
      );
    mine.historyCtr
      ?..isEnd = true
      ..loadingState.value = Success(
        List.generate(
          20,
          (index) => HistoryItemModel.fromJson({'title': '历史$index'}),
        ),
      );
    mine.laterCtr
      ?..isEnd = true
      ..loadingState.value = Success([
        LaterItemModel(title: '稍后', duration: 0),
      ]);
    mine.subCtr
      ?..isEnd = true
      ..loadingState.value = Success([
        SubItemModel(id: 99, title: '订阅', type: 21),
      ]);
  }
  await tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(navigationMode: .directional),
        child: child!,
      ),
      home: Scaffold(
        body: const MinePage().withBrowseFocus(priority: minePriority),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return mine;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void _focused(WidgetTester tester, String title) {
  expect(
    tester
        .elementList(find.text(title))
        .where((element) => Focus.of(element).hasFocus),
    hasLength(1),
    reason: title,
  );
}

void main() {
  final previous = isTelevision;
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.reply = null;
    await GStorage.setting.putAll({
      SettingBoxKey.autoUpdate: false,
      SettingBoxKey.navBarSort: [NavigationBarType.mine.index],
    });
  });
  tearDownAll(Hive.close);
  setUp(() {
    isTelevision = true;
    MineController.anonymity = RxBool(false);
  });
  tearDown(() {
    Get.reset();
    isTelevision = previous;
  });

  testWidgets(
    'Mine scrolls one category and navigates across all five columns',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(640, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mine = await _mount(tester);
      expect(mine.mineTabs, orderedEquals(MineTabType.values));
      expect(find.byType(PlayerBar), findsNothing);
      expect(find.byType(ListView), findsNWidgets(5));
      _focused(tester, ' 历史0');
      for (var index = 1; index <= 8; index++) {
        await _press(tester, .arrowDown);
        _focused(tester, ' 历史$index');
      }
      final offset = mine.historyCtr!.scrollController.offset;
      expect(offset, greaterThan(0));
      expect(mine.favCtr!.scrollController.offset, 0);
      await _press(tester, .arrowRight);
      _focused(tester, ' 稍后');
      await _press(tester, .arrowRight);
      _focused(tester, ' 订阅');
      expect(primaryFocus!.rect.right, lessThanOrEqualTo(640));
      await _press(tester, .arrowLeft);
      await _press(tester, .arrowLeft);
      _focused(tester, ' 历史8');
      expect(mine.historyCtr!.scrollController.offset, offset);
      for (var index = 7; index >= 0; index--) {
        await _press(tester, .arrowUp);
        _focused(tester, ' 历史$index');
      }
      await _press(tester, .arrowUp);
      await _press(tester, .arrowLeft);
      _focused(tester, '我的收藏');
      await _press(tester, .arrowLeft);
      _focused(tester, '我的账号');
      await _press(tester, .arrowDown);
      _focused(tester, '动态');
    },
  );

  testWidgets('Mine returns to its selected tab and reenters at the top', (
    tester,
  ) async {
    Widget button(String label) => TextButton(
      onPressed: () {},
      child: Text(label),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              TvRailColumn(
                tabs: true,
                child: Column(
                  children: [
                    button('搜索'),
                    const Spacer(),
                    Semantics(selected: true, child: button('我的')),
                  ],
                ),
              ),
              Expanded(
                child: TvMineColumns(
                  account: ListView(
                    children: [button('我的账号'), button('动态')],
                  ),
                  categories: [button('我的收藏')],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Focus.of(tester.element(find.text('动态'))).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, .arrowLeft);
    _focused(tester, '我的');
    await _press(tester, .arrowRight);
    _focused(tester, '我的账号');
  });

  testWidgets('Mine keeps empty and failed categories reachable', (
    tester,
  ) async {
    final mine = await _mount(tester);
    mine.historyCtr!.loadingState.value = const Success([]);
    mine.laterCtr!.loadingState.value = const Error('加载出错');
    await tester.pumpAndSettle();
    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.text('加载出错'), findsOneWidget);
    Focus.of(tester.element(find.text('我的收藏'))).requestFocus();
    await tester.pumpAndSettle();
    for (final tab in MineTabType.values.skip(1)) {
      await _press(tester, .arrowRight);
      _focused(tester, tab.label);
      await _press(tester, .arrowUp);
      _focused(tester, tab.label);
    }
  });

  testWidgets('signed out Mine has login and scrollable account actions', (
    tester,
  ) async {
    await _mount(tester, signedIn: false);
    _focused(tester, '点击登录');
    expect(find.text('请先登录'), findsNWidgets(4));
    for (var step = 0; step < 14; step++) {
      await _press(tester, .arrowDown);
    }
    _focused(tester, '刷新全部');
    await _press(tester, .arrowRight);
    _focused(tester, '我的收藏');
  });

  testWidgets('phone Mine keeps the existing header and horizontal list', (
    tester,
  ) async {
    isTelevision = false;
    await _mount(tester);
    expect(find.byType(TvMineColumns), findsNothing);
    expect(find.byType(PlayerBar), findsOneWidget);
    expect(
      tester
          .widgetList<ListView>(find.byType(ListView))
          .map((view) => view.scrollDirection),
      [Axis.vertical, Axis.horizontal],
    );
  });
}
