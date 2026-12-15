import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_rank/pgc_rank_item_model.dart';
import 'package:PiliPlus/pages/hot/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/tv_main_focus.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/rank/controller.dart';
import 'package:PiliPlus/pages/rank/view.dart';
import 'package:PiliPlus/pages/rank/zone/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetResetExt, Inst, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

List<HotVideoItemModel> _videos(String prefix) => [
  for (var i = 0; i < 24; i++)
    HotVideoItemModel.fromJson({
      'aid': i + 1,
      'cid': i + 1,
      'duration': 120,
      'title': '$prefix$i',
      'bvid': 'BV$prefix$i',
      'pubdate': 1700000000,
      'owner': {'name': 'UP'},
      'stat': {'view': 1, 'danmaku': 2},
    }),
];

class _Hot extends HotController {
  @override
  Future<LoadingState<List<HotVideoItemModel>>> customGetData() async =>
      Success(_videos('热门视频'));
}

class _Zone extends ZoneController {
  _Zone({super.rid, super.seasonType});

  @override
  Future<LoadingState> customGetData() async {
    if (rid == 0) return Success(_videos('全站视频'));
    return Success([
      for (var i = 0; i < 12; i++)
        PgcRankItemModel.fromJson({
          'title': '番剧视频$i',
          'stat': {'view': 1, 'follow': 2},
        }),
    ]);
  }
}

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    await GStorage.setting.putAll({
      SettingBoxKey.autoUpdate: false,
      SettingBoxKey.tabBarSort: [HomeTabType.hot.index, HomeTabType.rank.index],
    });
  });
  tearDownAll(Hive.close);

  testWidgets('热门切到分区后首卡左移只回全站，保留热门页和分区选择', (tester) async {
    final previous = isTelevision;
    isTelevision = true;
    addTearDown(() {
      Get.reset();
      isTelevision = previous;
    });
    MineController.anonymity = RxBool(false);
    Get.put(AccountService());
    final main = Get.put(MainController());
    Get
      ..put<HotController>(_Hot())
      ..put<ZoneController>(_Zone(rid: 0), tag: '0null')
      ..put<ZoneController>(_Zone(seasonType: 1), tag: 'null1');
    final home = main.homeController.tabController;
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 76),
              Expanded(child: TvMainPages(controller: main)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    FocusNode focus(String label) =>
        Focus.of(tester.element(find.text(label)), createDependency: false);
    Future<void> move(LogicalKeyboardKey key, String label) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(focus(label).hasPrimaryFocus, isTrue, reason: '$key → $label');
    }

    final hot = focus('热门视频0');
    expect(hot.hasPrimaryFocus, isTrue);
    await move(.arrowLeft, '热门');
    await move(.arrowDown, '分区');
    await move(.select, '全站视频0');
    expect(home.index, 1);
    expect(hot.context, isNotNull);
    expect(hot.canRequestFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(home.index, 1, reason: '首卡左移不应切换首页标签');
    expect(focus('全站').hasPrimaryFocus, isTrue);
    await move(.arrowRight, '全站视频0');
    await move(.arrowRight, '全站视频1');
    await move(.arrowLeft, '全站视频0');
    final all = focus('全站视频0');
    await move(.arrowLeft, '全站');
    await move(.arrowDown, '番剧');
    await move(.select, '番剧');
    expect(all.context, isNotNull);
    expect(all.canRequestFocus, isFalse);
    await move(.arrowRight, '番剧视频0');
    await move(.arrowLeft, '番剧');
    expect(
      Get.find<RankController>().tabController.index,
      RankType.anime.index,
    );
    await move(.arrowLeft, '分区');
    expect(home.index, 1);
    await move(.arrowUp, '热门');
    await move(.select, '热门视频0');
    expect(hot.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
