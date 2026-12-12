import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/dynamics_tab/tv_dynamic_card.dart';
import 'package:PiliPlus/pages/live/widgets/live_item_app.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/mine/widgets/fav_item.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/pages/mine/widgets/later_item.dart';
import 'package:PiliPlus/pages/mine/widgets/sub_item.dart';
import 'package:PiliPlus/pages/pgc/widgets/pgc_card_v.dart';
import 'package:PiliPlus/pages/pgc/widgets/pgc_card_v_timeline.dart';
import 'package:PiliPlus/pages/pgc_index/widgets/pgc_card_v_pgc_index.dart';
import 'package:PiliPlus/pages/rank/zone/widget/pgc_rank_item.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:get/get.dart' show Obx;
import 'package:material_ui/material_ui.dart';

TvBrowseTarget? minePriority(Widget ancestor) => switch (ancestor) {
  MineHistoryItem() || MineLaterItem() => .playable,
  FavFolderItem() || MineSubItem() => .item,
  ListView() => .fallback,
  _ => null,
};

TvBrowseTarget? _homePriority(Widget ancestor) => switch (ancestor) {
  VideoCardV(:final videoItem) =>
    videoItem.goto == 'av' || videoItem.goto == 'bangumi' ? .playable : .item,
  VideoCardH() || LiveCardVApp() || PgcCardV() || PgcCardVTimeline() ||
  PgcCardVPgcIndex() || PgcRankItem() => .playable,
  _ => null,
};

TvBrowseTarget? _dynamicPriority(Widget ancestor) {
  if (ancestor is! TvDynamicCard) return null;
  final item = ancestor.item;
  if (item.orig != null) return .item;
  final major = item.modules.moduleDynamic?.major;
  if (major?.pgc?.epid != null) return .playable;
  final playable = switch (item.type) {
    'DYNAMIC_TYPE_AV' => major?.archive?.bvid != null,
    'DYNAMIC_TYPE_UGC_SEASON' => major?.ugcSeason?.aid != null,
    'DYNAMIC_TYPE_LIVE_RCMD' => major?.liveRcmd?.roomId != null,
    'DYNAMIC_TYPE_LIVE' => major?.live?.id != null,
    _ => false,
  };
  return playable ? .playable : .item;
}

TvBrowsePriority mainBrowsePriority(NavigationBarType page) => switch (page) {
  .home => _homePriority,
  .dynamics => _dynamicPriority,
  .mine => minePriority,
};

Widget mainBrowsePage(MainController controller, NavigationBarType page) {
  if (!isTelevision) return page.page;
  return Obx(() {
    final active = controller.navigationBars[controller.selectedIndex.value];
    return page.page.withBrowseFocus(
      active: active == page,
      tabs: switch (page) {
        .home => controller.homeController.tabController,
        .dynamics => controller.dynamicController.tabController,
        .mine => null,
      },
      priority: mainBrowsePriority(page),
    );
  });
}
