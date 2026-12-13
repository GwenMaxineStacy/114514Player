import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/search/search_trending/data.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search/view.dart';
import 'package:PiliPlus/pages/search/widgets/tv_search_controls.dart';
import 'package:PiliPlus/pages/search_panel/all/controller.dart';
import 'package:PiliPlus/pages/search_panel/all/view.dart';
import 'package:PiliPlus/pages/search_panel/view.dart';
import 'package:PiliPlus/pages/search_trending/controller.dart';
import 'package:PiliPlus/pages/search_trending/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _SearchBox extends Fake implements Box<dynamic> {
  final writes = <dynamic, dynamic>{};

  @override
  Future<void> put(dynamic key, dynamic value) async {
    writes[key] = value;
  }

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => switch (key) {
    'cacheList' => ['历史一', '历史二'],
    SettingBoxKey.enableSearchRcmd || SettingBoxKey.searchSuggestion => false,
    _ => defaultValue,
  };
}

SearchTrendingData _trending() => SearchTrendingData.fromJson({
  'list': [
    for (var index = 1; index <= 20; index++) {'keyword': '热搜$index'},
  ],
}, needsTop: true);

class _SearchHome extends BaseSearchController {
  @override
  Future<void> queryTrendingList() async {
    trendingState.value = Success(_trending());
  }
}

class _Trending extends SearchTrendingController {
  @override
  Future<LoadingState<SearchTrendingData>> customGetData() async =>
      Success(_trending());
}

class _LoadingResults extends SearchAllController {
  _LoadingResults() : super(keyword: '测试', searchType: .all, tag: 'test');

  @override
  Future<void> queryData([bool isRefresh = true]) async {}
}

void main() {
  final history = _SearchBox();
  GStorage.setting = _SearchBox();
  GStorage.historyWord = history;
  setUp(() {
    history.writes.clear();
    final previous = isTelevision;
    isTelevision = true;
    addTearDown(() {
      isTelevision = previous;
      Get.reset();
    });
  });

  testWidgets('search starts at query and moves between vertical lists', (
    tester,
  ) async {
    _setTvSize(tester);
    Get.put<BaseSearchController>(_SearchHome());
    await tester.pumpWidget(const GetMaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    expect(find.text('完整榜单'), findsOneWidget);
    expect(find.text('刷新热搜'), findsOneWidget);
    expect(find.text('导入/导出历史记录'), findsOneWidget);
    _expectFocus(tester, '输入关键词');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '历史一');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '历史二');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '热搜1');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '热搜3');
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '历史一');
    await _press(tester, .arrowDown);
    _expectFocus(tester, '历史二');
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '输入关键词');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '历史一');
    await _press(tester, .arrowLeft);
    await _press(tester, .enter);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('完成输入'));
    await tester.pumpAndSettle();
    _expectFocus(tester, '1234');
    expect(find.text('UID搜索用户'), findsOneWidget);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '搜索');
    await _press(tester, .arrowDown);
    _expectFocus(tester, 'UID搜索用户');
    await _press(tester, .arrowDown);
    _expectFocus(tester, '清空输入');
    await _press(tester, .enter);
    _expectFocus(tester, '输入关键词');
    expect(find.text('UID搜索用户'), findsNothing);
  });

  testWidgets('crossing into scrolled trending starts at its visible top', (
    tester,
  ) async {
    _setTvSize(tester);
    Get.put<BaseSearchController>(_SearchHome());
    await tester.pumpWidget(const GetMaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();
    await _press(tester, .arrowRight);
    await _press(tester, .arrowRight);
    _expectFocus(tester, '热搜1');
    for (var step = 0; step < 14; step++) {
      await _press(tester, .arrowDown);
    }
    _expectFocus(tester, '热搜15');
    final viewport = tester.getRect(
      find.ancestor(
        of: find.text('热搜15'),
        matching: find.byType(CustomScrollView),
      ),
    );
    final first = List.generate(15, (index) => '热搜${index + 1}').firstWhere(
      (text) => viewport.contains(tester.getCenter(find.text(text))),
    );
    expect(first, isNot('热搜1'));
    expect(first, isNot('热搜15'));
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '历史一');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowRight);
    _expectFocus(tester, first);
  });

  testWidgets('remote history menu cancels or removes one entry', (
    tester,
  ) async {
    _setTvSize(tester);
    final search = Get.put<BaseSearchController>(_SearchHome());
    await tester.pumpWidget(const GetMaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();
    await _press(tester, .arrowRight);
    await _press(tester, .contextMenu);
    _expectFocus(tester, '删除这条搜索历史');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _expectFocus(tester, '历史一');
    expect(search.historyList, ['历史一', '历史二']);
    await _press(tester, .contextMenu);
    await _press(tester, .enter);
    await tester.pumpAndSettle();
    expect(search.historyList, ['历史二']);
    expect(history.writes['cacheList'], ['历史二']);
    _expectFocus(tester, '输入关键词');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '历史二');
  });

  testWidgets('result tabs and filters share a vertical rail', (tester) async {
    _setTvSize(tester);
    Get.put<SearchAllController>(
      _LoadingResults()..pubTimeType = .week,
      tag: 'alltest',
    );
    final tabs = TabController(length: 2, vsync: tester);
    addTearDown(tabs.dispose);
    await tester.pumpWidget(
      GetMaterialApp(
        home: TvSearchActions(
          actions: [
            TvSearchQuery(text: '测试', onPressed: () {}),
            TvPageTabs(
              controller: tabs,
              labels: const ['综合', '番剧'],
              onReselect: (_) {},
            ),
          ],
          child: const SearchAllPanel(
            keyword: '测试',
            searchType: .all,
            tag: 'test',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(TabBar), findsNothing);
    final firstTab = Focus.of(
      tester.element(find.text('综合')),
      createDependency: false,
    );
    final filter = Focus.of(
      tester.element(find.text('筛选')),
      createDependency: false,
    );
    expect(firstTab.rect.center.dx, filter.rect.center.dx);
    firstTab.requestFocus();
    await tester.pump();
    await _press(tester, .arrowUp);
    _expectFocus(tester, '测试');
    await _press(tester, .arrowDown);
    _expectFocus(tester, '综合');
    await _press(tester, .arrowDown);
    _expectFocus(tester, '番剧');
    await _press(tester, .enter);
    expect(tabs.index, 1);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '筛选');
    await _press(tester, .enter);
    _expectFocus(tester, '最近一周');
    await tester.binding.handlePopRoute();
    await _pumpTransition(tester);
    _expectFocus(tester, '筛选');
  });

  testWidgets('trending starts on a result and returns from the rail', (
    tester,
  ) async {
    _setTvSize(tester);
    Get.put<SearchTrendingController>(_Trending());
    await tester.pumpWidget(const GetMaterialApp(home: SearchTrendingPage()));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    _expectFocus(tester, '热搜1');
    await _press(tester, .arrowDown);
    _expectFocus(tester, '热搜2');
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '刷新热搜');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '热搜1');
  });
}

void _setTvSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await _pumpTransition(tester);
}

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void _expectFocus(WidgetTester tester, String text) {
  final node = Focus.of(
    tester.element(find.text(text)),
    createDependency: false,
  );
  expect(node.hasPrimaryFocus, isTrue, reason: 'Expected focus on $text');
}
