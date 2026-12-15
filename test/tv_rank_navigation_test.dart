import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/pages/rank/controller.dart';
import 'package:PiliPlus/pages/rank/view.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('分区卡片行内左移，行首回到已选分区，再左移回首页分区标签', (tester) async {
    final previous = isTelevision;
    isTelevision = true;
    addTearDown(() => isTelevision = previous);
    final home = TabController(length: 2, vsync: tester, initialIndex: 1);
    final rank = RankController()
      ..tabController = TabController(
        length: RankType.values.length,
        vsync: tester,
        initialIndex: RankType.music.index,
      );
    addTearDown(home.dispose);
    addTearDown(rank.tabController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              TvTabRail(
                controller: home,
                labels: const ['热门', '分区'],
                onReselect: () {},
              ),
              Expanded(
                child: TvRailColumn(
                  grid: true,
                  child: RankLayout(
                    controller: rank,
                    child: GridView.count(
                      crossAxisCount: 3,
                      children: [
                        for (var i = 0; i < 6; i++)
                          TextButton(
                            autofocus: i == 1,
                            onPressed: () {},
                            child: Text('卡片$i'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> move(LogicalKeyboardKey key, String label) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      final target = tester.element(find.text(label));
      expect(
        Focus.of(target, createDependency: false).hasPrimaryFocus,
        isTrue,
        reason: '焦点应在$label，实际为 $primaryFocus',
      );
      expect(home.index, 1);
    }

    await move(.arrowLeft, '卡片0');
    await move(.arrowLeft, '音乐');
    await move(.arrowRight, '卡片0');
    await move(.arrowDown, '卡片3');
    await move(.arrowLeft, '音乐');
    expect(rank.tabController.index, RankType.music.index);
    await move(.arrowDown, '舞蹈');
    await move(.enter, '舞蹈');
    expect(rank.tabController.index, RankType.dance.index);
    await move(.arrowRight, '卡片0');
    await move(.arrowLeft, '舞蹈');
    await move(.arrowLeft, '分区');
    expect(rank.tabController.index, RankType.dance.index);
  });
}
