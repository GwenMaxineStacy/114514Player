import 'package:PiliPlus/common/skeleton/video_card_v.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/services/screening/screening.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/rendering.dart' show RenderSliverGrid;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RcmdPage extends StatefulWidget {
  const RcmdPage({super.key});

  @override
  State<RcmdPage> createState() => _RcmdPageState();
}

class _RcmdPageState extends State<RcmdPage>
    with AutomaticKeepAliveClientMixin {
  final controller = Get.put(RcmdController());
  final _grid = GlobalKey();
  bool _priorityScheduled = false;

  @override
  void initState() {
    super.initState();
    controller.scrollController.addListener(_schedulePriority);
  }

  @override
  void dispose() {
    controller.scrollController.removeListener(_schedulePriority);
    super.dispose();
  }

  void _schedulePriority() {
    if (_priorityScheduled || !Screening.hasPendingReviews) return;
    _priorityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _priorityScheduled = false;
      if (!mounted) return;
      final grid = _grid.currentContext?.findRenderObject();
      final items = controller.loadingState.value.dataOrNull;
      if (grid is! RenderSliverGrid || !grid.attached || items == null) return;
      final constraints = grid.constraints;
      final layout = grid.gridDelegate.getLayout(constraints);
      final offset = constraints.scrollOffset;
      final first = layout.getMinChildIndexForScrollOffset(offset);
      final last = layout.getMaxChildIndexForScrollOffset(
        offset + constraints.remainingPaintExtent,
      );
      final divider = controller.lastRefreshAt;
      // The refresh divider occupies a grid cell but has no feed item.
      Screening.prioritize([
        for (var cell = first; cell <= last; cell++)
          if (cell != divider)
            if (items.elementAtOrNull(
                  divider != null && cell > divider ? cell - 1 : cell,
                )
                case BaseRcmdVideoItemModel(bvid: final bv?))
              bv,
      ]);
    });
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);
    final child = Container(
      clipBehavior: .hardEdge,
      margin: const .symmetric(horizontal: Style.safeSpace),
      decoration: const BoxDecoration(borderRadius: Style.mdRadius),
      child: refreshIndicator(
        key: controller.refreshKey,
        onRefresh: controller.onRefresh,
        child: CustomScrollView(
          controller: controller.scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: isTelevision
                  ? const .symmetric(vertical: 12)
                  : const .only(top: Style.cardSpace, bottom: 100),
              sliver: Obx(
                () => _buildBody(colorScheme, controller.loadingState.value),
              ),
            ),
          ],
        ),
      ),
    );
    if (PlatformUtils.isDesktop && Pref.showRefreshFAB) {
      return ScaffoldLayout(
        body: child,
        fab: Padding(
          padding: const .only(
            right: kFloatingActionButtonMargin,
            bottom: 80 + kFloatingActionButtonMargin,
          ),
          child: FloatingActionButton(
            tooltip: '刷新',
            onPressed: controller.toTopAndRefresh,
            backgroundColor: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
            child: const Icon(Icons.refresh),
          ),
        ),
      );
    }
    return child;
  }

  SliverGridDelegateWithExtentAndRatio get gridDelegate =>
      SliverGridDelegateWithExtentAndRatio(
        columns: isTelevision ? Pref.tvFeedColumns : 0,
        mainAxisSpacing: isTelevision ? 12 : Style.cardSpace,
        crossAxisSpacing: isTelevision ? 12 : Style.cardSpace,
        maxCrossAxisExtent: Pref.recommendCardWidth,
        childAspectRatio: isTelevision
            ? Style.aspectRatio16x9
            : Style.aspectRatio,
        mainAxisExtent: isTelevision
            ? 22 + MediaQuery.textScalerOf(context).scale(64)
            : MediaQuery.textScalerOf(context).scale(90),
      );

  Widget _buildBody(
    ColorScheme colorScheme,
    LoadingState<List<dynamic>?> loadingState,
  ) {
    _schedulePriority();
    return switch (loadingState) {
      Loading() => _buildSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                key: _grid,
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    controller.onLoadMore();
                  }
                  if (controller.lastRefreshAt != null) {
                    if (controller.lastRefreshAt == index) {
                      return GestureDetector(
                        onTap: () => controller
                          ..animateToTop()
                          ..showRefresh(),
                        child: Card(
                          child: Container(
                            alignment: Alignment.center,
                            padding: const .symmetric(horizontal: 10),
                            child: Text(
                              isTelevision ? '上次看到这里\n按确定刷新' : '上次看到这里\n点击刷新',
                              textAlign: .center,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ).withRemoteFocus();
                    }
                    final actualIndex = index > controller.lastRefreshAt!
                        ? index - 1
                        : index;
                    return VideoCardV(
                      videoItem: response[actualIndex],
                      onRemove: () {
                        if (controller.lastRefreshAt != null &&
                            actualIndex < controller.lastRefreshAt!) {
                          controller.lastRefreshAt =
                              controller.lastRefreshAt! - 1;
                        }
                        controller.loadingState
                          ..value.data!.removeAt(actualIndex)
                          ..refresh();
                      },
                    );
                  } else {
                    return VideoCardV(
                      videoItem: response[index],
                      onRemove: () => controller.loadingState
                        ..value.data!.removeAt(index)
                        ..refresh(),
                    );
                  }
                },
                itemCount: controller.lastRefreshAt != null
                    ? response.length + 1
                    : response.length,
              )
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget get _buildSkeleton => SliverGrid(
    gridDelegate: gridDelegate,
    delegate: SliverSingleChildDelegate(
      count: 10,
      child: VideoCardVSkeleton(tvRecommendation: isTelevision),
    ),
  );
}
