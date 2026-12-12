import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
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
import 'package:flutter/rendering.dart' show RenderSliverGrid;
import 'package:flutter/services.dart' show KeyEvent, KeyUpEvent;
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
  VideoCardH() ||
  LiveCardVApp() ||
  PgcCardV() ||
  PgcCardVTimeline() ||
  PgcCardVPgcIndex() ||
  PgcRankItem() => .playable,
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

class TvMainPages extends StatefulWidget {
  const TvMainPages({super.key, required this.controller});

  final MainController controller;

  @override
  State<TvMainPages> createState() => _TvMainPagesState();
}

class _TvMainPagesState extends State<TvMainPages> {
  final _visited = <NavigationBarType>{};
  final _pages = FocusNode(canRequestFocus: false);

  void _onFocusChange(bool focused) {
    FocusManager.instance.removeEarlyKeyEventHandler(_moveInRow);
    if (focused) FocusManager.instance.addEarlyKeyEventHandler(_moveInRow);
  }

  KeyEventResult _moveInRow(KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    final current = primaryFocus;
    final source = current?.context;
    if (!_pages.hasFocus ||
        ModalRoute.isCurrentOf(context) == false ||
        current == null ||
        source == null ||
        source.findAncestorWidgetOfExactType<TvRailColumn>()?.grid != true) {
      return .ignored;
    }
    final grid = source.findAncestorRenderObjectOfType<RenderSliverGrid>();
    if (grid == null) return .ignored;
    if (event is KeyUpEvent) return .handled;

    final origin = current.rect;
    if (!origin.isFinite || origin.isEmpty) return .ignored;
    final right = key == .arrowRight;
    FocusNode? next;
    var distance = double.infinity;
    for (final node in _pages.traversalDescendants) {
      if (node == current ||
          node is FocusScopeNode ||
          node.context?.findAncestorRenderObjectOfType<RenderSliverGrid>() !=
              grid) {
        continue;
      }
      final rect = node.rect;
      if (!rect.isFinite ||
          rect.isEmpty ||
          rect.top >= origin.bottom ||
          rect.bottom <= origin.top) {
        continue;
      }
      final delta = (rect.center.dx - origin.center.dx) * (right ? 1 : -1);
      if (delta > 0 && delta < distance) {
        next = node;
        distance = delta;
      }
    }
    if (next == null) return right ? .handled : .ignored;
    next.requestFocus();
    return .handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_moveInRow);
    _pages.dispose();
    super.dispose();
  }

  Widget _page(NavigationBarType page, bool active) {
    if (!_visited.contains(page)) return const SizedBox.shrink();
    final controller = widget.controller;
    return TickerMode(
      enabled: active,
      child: page.page.withBrowseFocus(
        active: active,
        tabs: switch (page) {
          .home => controller.homeController.tabController,
          .dynamics => controller.dynamicController.tabController,
          .mine => null,
        },
        priority: mainBrowsePriority(page),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _pages,
    canRequestFocus: false,
    onFocusChange: _onFocusChange,
    child: Obx(() {
      final pages = widget.controller.navigationBars;
      final selected = widget.controller.selectedIndex.value;
      _visited.add(pages[selected]);
      return IndexedStack(
        index: selected,
        sizing: StackFit.expand,
        children: [
          for (final (index, page) in pages.indexed)
            _page(page, index == selected),
        ],
      );
    }),
  );
}
