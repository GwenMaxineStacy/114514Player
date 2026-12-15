import 'dart:async';

import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/data.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/models_new/sub/sub/list.dart';
import 'package:PiliPlus/pages/home/view.dart' show userAvatar;
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/main/tv_main_focus.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/view.dart';
import 'package:PiliPlus/pages/mine/widgets/tv_mine_columns.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart'
    show Get, GetMaterialApp, GetPage, GetResetExt, Inst, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Profile extends Fake implements LoginAccount {
  @override
  int get mid => 42;
}

class _LocalHistory extends HistoryCtr {
  int refreshes = 0;

  @override
  List<HistoryItemModel>? getDataList(HistoryData response) {
    isEnd = true;
    return response.list;
  }

  @override
  Future<LoadingState<HistoryData>> customGetData() async {
    refreshes++;
    return Success(
      HistoryData(
        list: [
          HistoryItemModel.fromJson({'title': '返回后更新'}),
        ],
      ),
    );
  }
}

class _HistoryOnlyMine extends MineController {
  @override
  Iterable<MineRefreshMixin> tabCtr() => [historyCtr!];
}

class _DelayedFavorites extends FavCtr {
  final first = Completer<LoadingState<FavFolderData>>();
  final pages = <int>[];

  @override
  Future<LoadingState<FavFolderData>> customGetData() async {
    pages.add(page);
    if (pages.length == 1) return first.future;
    return Success(FavFolderData(list: []));
  }
}

Future<MineController> _mount(
  WidgetTester tester, {
  bool signedIn = true,
  _LocalHistory? history,
}) async {
  final account = Get.put(AccountService());
  account.isLogin.value = signedIn;
  Get.put(MainController());
  final mine = Get.put<MineController>(
    history == null ? MineController() : _HistoryOnlyMine(),
  );
  if (history != null) mine.historyCtr = history;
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
      getPages: [
        for (final route in [
          '/loginPage',
          '/download',
          '/member',
          '/fav',
          '/history',
        ])
          GetPage(
            name: route,
            page: () => Scaffold(body: Text(route)),
          ),
      ],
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
    Accounts.account = await Hive.openBox<LoginAccount>(
      'account',
      bytes: Uint8List(0),
    );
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

  testWidgets('TV main avatar opens the current member', (tester) async {
    Get.put(AccountService()).isLogin.value = true;
    final main = Get.put(MainController());
    final slot = AccountType.main.index;
    final original = Accounts.accountMode[slot];
    addTearDown(() => Accounts.accountMode[slot] = original);
    Accounts.accountMode[slot] = _Profile();
    await tester.pumpWidget(
      GetMaterialApp(
        getPages: [
          GetPage(
            name: '/member',
            page: () => const Scaffold(body: Text('profile')),
          ),
        ],
        home: Scaffold(
          body: userAvatar(
            colorScheme: ThemeData().colorScheme,
            mainController: main,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, .tab);
    await _press(tester, .enter);
    expect(find.text('profile'), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.text('profile')))!.settings.name,
      '/member?mid=42',
    );
  });

  testWidgets('Mine history return refreshes visible data once', (
    tester,
  ) async {
    final history = _LocalHistory();
    await _mount(tester, history: history);
    await _press(tester, .arrowUp);
    _focused(tester, '观看记录');
    await _press(tester, .enter);
    expect(find.text('/history'), findsOneWidget);
    expect(history.refreshes, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(history.refreshes, 1);
    expect(find.text('返回后更新'), findsOneWidget);
  });

  testWidgets('Mine coalesces refreshes during pagination', (tester) async {
    Get.put(AccountService()).isLogin.value = true;
    final favorites = _DelayedFavorites()..page = 2;
    final mine = MineController()..favCtr = favorites;
    final loading = favorites.onLoadMore();
    for (var i = 0; i < 2; i++) {
      mine.scheduleRefresh();
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(favorites.pages, [2]);
    expect(favorites.page, 2);
    favorites.first.complete(Success(FavFolderData(list: [])));
    await loading;
    await tester.pump();
    expect(favorites.pages, [2, 1]);
  });

  for (final logout in [true, false]) {
    final action = logout ? 'logout' : 'close';
    testWidgets('Mine cancels pending refresh on $action', (tester) async {
      Get.put(AccountService()).isLogin.value = true;
      final favorites = _DelayedFavorites();
      final mine = MineController()..favCtr = favorites;
      final loading = favorites.queryData();
      mine.scheduleRefresh();
      await tester.pump(const Duration(milliseconds: 150));
      if (logout) {
        mine.accountService.isLogin.value = false;
        mine.onChangeAccount(false);
      } else {
        mine.onClose();
      }
      favorites.first.complete(Success(FavFolderData(list: [])));
      await loading;
      await tester.pump();
      expect(favorites.pages, [1]);
    });
  }

  testWidgets(
    'Mine scrolls one category and navigates across all five columns',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(640, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mine = await _mount(tester);
      expect(mine.mineTabs, orderedEquals(MineTabType.values));
      expect(find.byType(PlayerBar), findsNothing);
      expect(find.byType(ListView), findsNWidgets(5));
      final columns =
          tester
              .elementList(find.byType(ListView))
              .map(
                (element) => tester.getRect(find.byWidget(element.widget)),
              )
              .toList()
            ..sort((a, b) => a.left.compareTo(b.left));
      for (var i = 2; i < columns.length; i++) {
        expect(columns[i].width, closeTo(columns[1].width, 0.01));
        expect(
          columns[i].left - columns[i - 1].right,
          closeTo(columns[2].left - columns[1].right, 0.01),
        );
        expect(columns[i].left, greaterThan(columns[i - 1].right));
      }
      _focused(tester, '历史0');
      for (var index = 1; index <= 8; index++) {
        await _press(tester, .arrowDown);
        _focused(tester, '历史$index');
      }
      final offset = mine.historyCtr!.scrollController.offset;
      expect(offset, greaterThan(0));
      expect(mine.favCtr!.scrollController.offset, 0);
      await _press(tester, .arrowRight);
      _focused(tester, '稍后');
      await _press(tester, .arrowRight);
      _focused(tester, '订阅');
      expect(primaryFocus!.rect.right, lessThanOrEqualTo(640));
      await _press(tester, .arrowLeft);
      await _press(tester, .arrowLeft);
      _focused(tester, '历史8');
      expect(mine.historyCtr!.scrollController.offset, offset);
      for (var index = 7; index >= 0; index--) {
        await _press(tester, .arrowUp);
        _focused(tester, '历史$index');
      }
      expect(mine.historyCtr!.scrollController.offset, 0);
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
    await tester.binding.setSurfaceSize(const Size(640, 180));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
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
                    controller: scroll,
                    itemExtent: 60,
                    children: [
                      for (final label in ['我的账号', '动态', '关注', '粉丝', '离线缓存'])
                        button(label),
                    ],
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
    scroll.jumpTo(120);
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('离线缓存'))).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, .arrowLeft);
    _focused(tester, '我的');
    await _press(tester, .arrowRight);
    _focused(tester, '关注');
    expect(scroll.offset, 120);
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

  testWidgets('signed out Mine opens login and local actions with the remote', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _mount(tester, signedIn: false);
    _focused(tester, '扫码登录');
    expect(find.text('请先登录'), findsNothing);
    expect(find.text('刷新全部'), findsNothing);
    expect(find.text('进入无痕模式'), findsNothing);
    for (final tab in MineTabType.values) {
      expect(find.text(tab.label), findsNothing);
    }
    await _press(tester, .enter);
    expect(find.text('/loginPage'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _focused(tester, '扫码登录');
    await _press(tester, .arrowRight);
    _focused(tester, '离线缓存');
    await _press(tester, .enter);
    expect(find.text('/download'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _focused(tester, '离线缓存');
    await _press(tester, .arrowDown);
    _focused(tester, '搜索');
    await _press(tester, .arrowDown);
    _focused(tester, '切换账号');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _focused(tester, '设置');
    await _press(tester, .arrowLeft);
    _focused(tester, '扫码登录');
    await _press(tester, .arrowRight);
    _focused(tester, '设置');
  });

  testWidgets(
    'TV keeps the profile and category destinations on a short screen',
    (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(884, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mine = await _mount(tester);
      mine.userInfo.value = UserInfoData(
        mid: 42,
        uname: '一个很长很长的哔哩哔哩昵称',
        levelInfo: LevelInfo(
          currentLevel: 5,
          currentExp: 22219,
          nextExp: 28800,
        ),
        money: 1934.5,
      );
      await tester.pumpAndSettle();
      expect(find.text('经验 22219 / 28800'), findsOneWidget);
      expect(tester.getRect(find.text('订阅')).right, lessThanOrEqualTo(884));
      await _press(tester, .arrowUp);
      await _press(tester, .arrowLeft);
      _focused(tester, '我的收藏');
      await _press(tester, .arrowLeft);
      _focused(tester, mine.userInfo.value.uname!);
      await _press(tester, .enter);
      expect(find.text('/member'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _press(tester, .arrowRight);
      _focused(tester, '我的收藏');
      await _press(tester, .enter);
      expect(find.text('/fav'), findsOneWidget);
    },
  );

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
