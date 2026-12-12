import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/search/search_trending/data.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search/view.dart';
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
  GStorage.setting = _SearchBox();
  GStorage.historyWord = _SearchBox();
  setUp(() {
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
    Get.put<BaseSearchController>(_SearchHome());
    await tester.pumpWidget(const GetMaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    _expectFocus(tester, '输入关键词');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '历史一');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '历史二');
    await _press(tester, .arrowRight);
    _expectFocus(tester, '热搜2');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _expectFocus(tester, '热搜4');
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '历史二');
    await _press(tester, .arrowLeft);
    _expectFocus(tester, '输入关键词');
    await _press(tester, .enter);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('完成输入'));
    await tester.pumpAndSettle();
    _expectFocus(tester, '1234');
    expect(find.text('UID搜索用户'), findsOneWidget);
  });

  testWidgets('result tabs and filters share a vertical rail', (tester) async {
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
    _expectFocus(tester, '热搜2');
  });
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
