import 'package:PiliPlus/common/widgets/flutter/vertical_tabs.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/pages/rank/controller.dart';
import 'package:PiliPlus/pages/rank/zone/view.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RankPage extends StatefulWidget {
  const RankPage({super.key});

  @override
  State<RankPage> createState() => _RankPageState();
}

class _RankPageState extends State<RankPage>
    with AutomaticKeepAliveClientMixin {
  final RankController _rankController = Get.put(RankController());

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RankLayout(
      controller: _rankController,
      child: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _rankController.tabController,
        children: [
          for (final item in RankType.values) _zone(item),
        ],
      ),
    );
  }

  Widget _zone(RankType item) {
    final page = ZonePage(rid: item.rid, seasonType: item.seasonType);
    return isTelevision
        ? tvTabContent(_rankController.tabController, item.index, page)
        : page;
  }
}

class RankLayout extends StatelessWidget {
  const RankLayout({super.key, required this.controller, required this.child});

  final RankController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isTelevision) {
      return Row(
        children: [
          TvTabRail(
            controller: controller.tabController,
            labels: RankType.values.map((item) => item.label).toList(),
            onReselect: controller.animateToTop,
          ),
          Expanded(child: TvRailColumn(grid: true, child: child)),
        ],
      );
    }
    return Row(
      children: [
        _buildTab(context),
        Expanded(child: child),
      ],
    );
  }

  Widget _buildTab(BuildContext context) {
    return VerticalTabBar(
      dividerWidth: 0,
      isScrollable: true,
      indicatorWeight: 3,
      indicatorSize: .tab,
      controller: controller.tabController,
      padding: .only(bottom: MediaQuery.paddingOf(context).bottom + 105),
      tabs: RankType.values.map((e) => VerticalTab(text: e.label)).toList(),
      onTap: (index) {
        if (!controller.tabController.indexIsChanging) {
          controller.animateToTop();
        } else {
          controller
            ..tabIndex.value = index
            ..tabController.animateTo(index);
        }
      },
    );
  }
}
