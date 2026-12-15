import 'package:PiliPlus/common/widgets/keep_alive_wrapper.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/fav/fav_pgc/list.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/dynamics/widgets/author_panel.dart';
import 'package:PiliPlus/pages/dynamics_tab/tv_dynamic_card.dart';
import 'package:PiliPlus/pages/fav/pgc/widget/item.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/main/tv_main_focus.dart';
import 'package:PiliPlus/utils/grid.dart'
    show SliverGridDelegateWithExtentAndRatio;
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart'
    show Get, GetMaterialApp, GetPage, GetResetExt, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Selections extends Fake implements MultiSelectBase {
  @override
  final enableMultiSelect = RxBool(false);
}

class _Settings extends Fake implements Box<dynamic> {
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => defaultValue;
}

FocusNode _focus(WidgetTester tester, String label) =>
    Focus.of(tester.element(find.text(label)), createDependency: false);

Widget _screen(Widget content) => MaterialApp(
  home: Scaffold(
    appBar: AppBar(
      leading: TextButton(
        autofocus: true,
        onPressed: () {},
        child: const Text('Back'),
      ),
      actions: [TextButton(onPressed: () {}, child: const Text('Settings'))],
    ),
    body: content,
  ),
);

Widget _grid(List<String> labels) => GridView.count(
  crossAxisCount: 3,
  children: [
    for (final label in labels)
      InkWell(
        onTap: () {},
        child: Center(child: Text(label)),
      ),
  ],
);

void main() {
  GStorage.setting = _Settings();
  setUp(() {
    final previous = isTelevision;
    isTelevision = true;
    addTearDown(() => isTelevision = previous);
  });

  testWidgets('delayed content beats initial chrome, respects navigation', (
    tester,
  ) async {
    for (final moved in [false, true]) {
      final loaded = ValueNotifier(false);
      addTearDown(loaded.dispose);
      await tester.pumpWidget(
        _screen(
          ValueListenableBuilder(
            valueListenable: loaded,
            builder: (_, ready, _) =>
                ready ? _grid(['First', 'Second']) : const SizedBox(),
          ).withBrowseFocus(),
        ),
      );
      await tester.pumpAndSettle();
      expect(_focus(tester, 'Back').hasPrimaryFocus, isTrue);
      if (moved) {
        _focus(tester, 'Settings').requestFocus();
        await tester.pumpAndSettle();
      }
      loaded.value = true;
      await tester.pumpAndSettle();
      expect(
        _focus(tester, moved ? 'Settings' : 'First').hasPrimaryFocus,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('empty content selects retry and refocuses replacement cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        FilledButton(
          onPressed: () {},
          child: const Text('Retry'),
        ).withBrowseFocus(),
      ),
    );
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Retry').hasPrimaryFocus, isTrue);
    await tester.pumpWidget(_screen(_grid(['Video']).withBrowseFocus()));
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Video').hasPrimaryFocus, isTrue);
  });

  testWidgets('tabs keep independent choices and ignore hidden content', (
    tester,
  ) async {
    final tabs = TabController(
      length: 2,
      vsync: tester,
      animationDuration: Duration.zero,
    );
    addTearDown(tabs.dispose);
    await tester.pumpWidget(
      _screen(
        TabBarView(
          controller: tabs,
          children: [
            KeepAliveWrapper(child: _grid(['First', 'Second'])),
            KeepAliveWrapper(child: _grid(['Other'])),
          ],
        ).withBrowseFocus(tabs: tabs),
      ),
    );
    await tester.pumpAndSettle();
    expect(_focus(tester, 'First').hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Second').hasPrimaryFocus, isTrue);
    tabs.animateTo(1);
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Other').hasPrimaryFocus, isTrue);
    tabs.animateTo(0);
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Second').hasPrimaryFocus, isTrue);
  });

  for (var columns in [0, 2, 3, 4, 5, 6]) {
    testWidgets('home grid columns=$columns at two widths', (tester) async {
      final delegate = SliverGridDelegateWithExtentAndRatio(
        columns: columns,
        maxCrossAxisExtent: 260,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 16 / 9,
        mainAxisExtent: 86,
      );
      for (final width in [780.0, 520.0]) {
        final count = columns == 0 ? (width == 780 ? 3 : 2) : columns;
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: width,
                child: GridView(
                  gridDelegate: delegate,
                  children: List.generate(
                    7,
                    (index) => SizedBox(key: ValueKey(index)),
                  ),
                ),
              ),
            ),
          ),
        );
        Rect cell(int index) => tester.getRect(find.byKey(ValueKey(index)));
        expect(cell(count - 1).top, cell(0).top);
        expect(cell(count - 1).right - cell(0).left, closeTo(width, 0.01));
        expect(cell(count).top - cell(0).bottom, closeTo(12, 0.01));
        expect(cell(count).left, cell(0).left);
      }
    });
  }

  testWidgets('dynamic grid prefers direct playback over a text post', (
    tester,
  ) async {
    final posts = [
      DynamicItemModel.fromJson({'type': 'DYNAMIC_TYPE_WORD'}),
      DynamicItemModel.fromJson({
        'type': 'DYNAMIC_TYPE_AV',
        'modules': {
          'module_dynamic': {
            'major': {
              'archive': {'bvid': 'BV1', 'title': 'Direct video'},
            },
          },
        },
      }),
    ];
    await tester.pumpWidget(
      _screen(
        GridView.count(
          crossAxisCount: 3,
          children: [
            for (final item in posts)
              TvDynamicCard(
                item: item,
                onBlock: () {},
                onRemove: (_) {},
                onUnfold: () {},
              ),
          ],
        ).withBrowseFocus(priority: mainBrowsePriority(.dynamics)),
      ),
    );
    await tester.pumpAndSettle();
    final cards = find.byType(TvDynamicCard);
    expect(tester.getSize(cards.first), tester.getSize(cards.last));
    expect(tester.widget<TvDynamicCard>(cards.first).playable, isFalse);
    expect(tester.widget<TvDynamicCard>(cards.last).playable, isTrue);
    expect(_focus(tester, 'Direct video').hasPrimaryFocus, isTrue);
  });

  testWidgets(
    'forwarded videos open as posts and keep fold actions in the menu',
    (
      tester,
    ) async {
      final post = DynamicItemModel.fromJson({
        'id_str': '1',
        'type': 'DYNAMIC_TYPE_FORWARD',
        'modules': {
          'module_author': {
            'name': 'Author',
            'mid': 7,
            'type': 'AUTHOR_TYPE_NORMAL',
          },
          'module_fold': {
            'ids': ['2'],
          },
        },
        'orig': {
          'type': 'DYNAMIC_TYPE_AV',
          'modules': {
            'module_dynamic': {
              'major': {
                'archive': {'bvid': 'BV1', 'title': 'Forwarded video'},
              },
            },
          },
        },
      });
      var unfolds = 0;
      final card = TvDynamicCard(
        item: post,
        onBlock: () {},
        onRemove: (_) {},
        onUnfold: () => unfolds++,
      );
      expect(card.playable, isFalse);
      await tester.pumpWidget(
        _screen(
          SizedBox(
            width: 240,
            height: 232,
            child: card,
          ).withBrowseFocus(priority: mainBrowsePriority(.dynamics)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('转发'), findsOneWidget);
      expect(_focus(tester, 'Forwarded video').hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(_focus(tester, '展开折叠动态').hasPrimaryFocus, isTrue);
      expect(find.text('访问 Author 的空间'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(unfolds, 1);
      expect(_focus(tester, 'Forwarded video').hasPrimaryFocus, isTrue);
    },
  );

  testWidgets(
    'horizontal entry prefers active tabs and first visible content',
    (tester) async {
      final tabs = TabController(length: 3, vsync: tester, initialIndex: 2);
      addTearDown(tabs.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TvTabRail(
                  controller: tabs,
                  labels: const ['A', 'B', 'C'],
                  onReselect: () {},
                ),
                TvRailColumn(
                  grid: true,
                  child: Column(
                    children: [
                      for (final title in ['one', 'two', 'three'])
                        TextButton(
                          autofocus: title == 'one',
                          onPressed: () {},
                          child: Text(title),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(_focus(tester, 'C').hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(_focus(tester, 'one').hasPrimaryFocus, isTrue);
    },
  );

  testWidgets('three-column grid keeps horizontal moves in the same row', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvRailColumn(
            grid: true,
            child: GridView.count(
              crossAxisCount: 3,
              children: [
                for (var index = 0; index < 6; index++)
                  TextButton(
                    autofocus: index == 1,
                    onPressed: () {},
                    child: Text('Card $index'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final (key, index) in [
      (LogicalKeyboardKey.arrowLeft, 0),
      (LogicalKeyboardKey.arrowRight, 1),
      (LogicalKeyboardKey.arrowDown, 4),
      (LogicalKeyboardKey.arrowLeft, 3),
      (LogicalKeyboardKey.arrowRight, 4),
      (LogicalKeyboardKey.arrowRight, 5),
      (LogicalKeyboardKey.arrowRight, 5),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(
        _focus(tester, 'Card $index').hasPrimaryFocus,
        isTrue,
        reason: 'Card $index',
      );
    }
  });

  testWidgets(
    'short TV rails scroll vertically and let arrows change columns',
    (
      tester,
    ) async {
      final tabs = TabController(length: 4, vsync: tester, initialIndex: 1);
      addTearDown(tabs.dispose);
      var reselected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 175,
              child: Row(
                children: [
                  TvRailColumn(
                    tabs: true,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('Main'),
                    ),
                  ),
                  TvTabRail(
                    controller: tabs,
                    labels: const ['A', 'B', 'C', 'D'],
                    onReselect: () => reselected++,
                    actions: [
                      TextButton(onPressed: () {}, child: const Text('More')),
                    ],
                  ),
                  TvRailColumn(
                    tabs: true,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('UP'),
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: tabs,
                      children: [
                        for (final label in ['A', 'B', 'C', 'D'])
                          _grid(['Video $label']),
                      ],
                    ).withBrowseFocus(tabs: tabs),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      expect(_focus(tester, 'Video B').hasPrimaryFocus, isTrue);
      await press(.arrowLeft);
      expect(_focus(tester, 'UP').hasPrimaryFocus, isTrue);
      await press(.arrowDown);
      expect(_focus(tester, 'UP').hasPrimaryFocus, isTrue);
      await press(.arrowLeft);
      expect(_focus(tester, 'B').hasPrimaryFocus, isTrue);
      await press(.select);
      expect(reselected, 1);
      await press(.arrowDown);
      await press(.arrowDown);
      await press(.arrowDown);
      await press(.arrowDown);
      expect(_focus(tester, 'More').hasPrimaryFocus, isTrue);
      expect(tester.getRect(find.text('More')).bottom, lessThanOrEqualTo(175));
      await press(.arrowUp);
      await press(.select);
      expect(tabs.index, 3);
      expect(_focus(tester, 'Video D').hasPrimaryFocus, isTrue);
      await press(.arrowLeft);
      await press(.arrowLeft);
      await press(.arrowLeft);
      expect(_focus(tester, 'Main').hasPrimaryFocus, isTrue);
      await press(.arrowRight);
      await press(.arrowRight);
      expect(_focus(tester, 'UP').hasPrimaryFocus, isTrue);
      await press(.arrowRight);
      expect(_focus(tester, 'Video D').hasPrimaryFocus, isTrue);
    },
  );

  testWidgets('history menu restores the selected card on Back', (
    tester,
  ) async {
    final selections = _Selections();
    await tester.pumpWidget(
      _screen(
        Column(
          children: [
            for (final title in ['First', 'Second'])
              SizedBox(
                height: 120,
                child: HistoryItem(
                  item: HistoryItemModel(
                    title: title,
                    history: History(business: 'archive'),
                    authorName: 'Creator',
                    authorMid: 1,
                    videos: 1,
                    viewAt: 1000,
                  ),
                  ctr: selections,
                  onDelete: (_, _) => fail('Unexpected deletion'),
                ),
              ),
          ],
        ).withBrowseFocus(
          priority: (ancestor) => ancestor is HistoryItem ? .playable : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.more_vert_outlined), findsNothing);
    expect(_focus(tester, 'First').hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(_focus(tester, '多选').hasPrimaryFocus, isTrue);
    expect(find.text('访问：Creator'), findsOneWidget);
    expect(find.text('稍后再看'), findsOneWidget);
    expect(find.text('删除记录'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Second').hasPrimaryFocus, isTrue);
  });

  testWidgets('PGC menu offers selection and invokes status once', (
    tester,
  ) async {
    var updates = 0;
    await tester.pumpWidget(
      _screen(
        SizedBox(
          height: 120,
          child: FavPgcItem(
            item: FavPgcItemModel(title: 'Show', badge: '番剧'),
            ctr: _Selections(),
            onSelect: () => fail('Unexpected selection'),
            onUpdateStatus: () => updates++,
          ),
        ).withBrowseFocus(
          priority: (ancestor) => ancestor is FavPgcItem ? .playable : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.more_vert), findsNothing);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.tvContentsMenu,
      physicalKey: PhysicalKeyboardKey.contextMenu,
    );
    await tester.pumpAndSettle();
    expect(_focus(tester, '多选').hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_focus(tester, '修改追看状态').hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(updates, 1);
    expect(_focus(tester, 'Show').hasPrimaryFocus, isTrue);
  });

  testWidgets('dynamic author menu keeps actions and initial focus', (
    tester,
  ) async {
    final item = DynamicItemModel.fromJson({
      'id_str': '1',
      'type': 'DYNAMIC_TYPE_WORD',
      'modules': {
        'module_author': {
          'type': 'AUTHOR_TYPE_NORMAL',
          'name': 'Author',
          'mid': 1,
        },
      },
    });
    await tester.pumpWidget(
      _screen(
        AuthorPanel(item: item, onEdit: () {}).withBrowseFocus(
          priority: (ancestor) => ancestor is AuthorPanel ? .item : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.more_vert_outlined), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(_focus(tester, '保存动态').hasPrimaryFocus, isTrue);
    expect(find.text('临时屏蔽：Author'), findsOneWidget);
    expect(find.text('编辑动态'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_focus(tester, 'Author').hasPrimaryFocus, isTrue);
  });

  for (final type in ['DYNAMIC_TYPE_DRAW', 'DYNAMIC_TYPE_FORWARD']) {
    testWidgets('$type opens the original post in dynamic detail', (
      tester,
    ) async {
      addTearDown(() => Get.reset());
      final post = DynamicItemModel.fromJson({
        'id_str': '123',
        'type': type,
        'modules': {
          'module_dynamic': {
            'desc': {'text': '图文内容'},
          },
        },
        if (type == 'DYNAMIC_TYPE_FORWARD')
          'orig': {'id_str': '456', 'type': 'DYNAMIC_TYPE_WORD'},
      });
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(
              name: '/dynamicDetail',
              page: () => const Scaffold(body: Text('详情页')),
            ),
          ],
          home: Scaffold(
            body: SizedBox(
              width: 240,
              height: 232,
              child: TvDynamicCard(
                item: post,
                onBlock: () {},
                onRemove: (_) {},
                onUnfold: () {},
              ),
            ).withBrowseFocus(priority: mainBrowsePriority(.dynamics)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.text('详情页')))!.settings;
      expect(route.name, '/dynamicDetail');
      expect((route.arguments as Map)['item'], same(post));
    });
  }
}
