import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/fav_order_type.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/data.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/common/page_order/page_order_btn_mixin.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/fav_detail/controller.dart';
import 'package:PiliPlus/pages/fav_detail/widget/fav_video_card.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavDetailPage extends StatefulWidget {
  const FavDetailPage({super.key});

  @override
  State<FavDetailPage> createState() => _FavDetailPageState();
}

class _FavDetailPageState extends State<FavDetailPage>
    with
        GridMixin,
        PageOrderBtnMixin<FavDetailPage, FavDetailData, FavDetailItemModel> {
  @override
  late final FavDetailController controller;
  late String mediaId;

  @override
  void initState() {
    super.initState();
    mediaId = Get.parameters['mediaId']!;
    controller = Get.put(
      FavDetailController(),
      tag: Utils.makeHeroTag(mediaId),
    );
  }

  late EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    padding = MediaQuery.viewPaddingOf(context);
    final page = Obx(
      () {
        final enableMultiSelect = controller.enableMultiSelect.value;
        return popScope(
          canPop: !enableMultiSelect,
          onPopInvokedWithResult: (didPop, result) {
            if (enableMultiSelect) {
              controller.handleSelect();
            }
          },
          child: isTelevision
              ? _tvPage(enableMultiSelect, theme)
              : SimpleScaffold(
                  fab: Padding(
                    padding: .only(
                      right: kFloatingActionButtonMargin + padding.right,
                      bottom: kFloatingActionButtonMargin + padding.bottom,
                    ),
                    child: Obx(
                      () => controller.folderInfo.value.mediaCount > 0
                          ? AnimatedSlide(
                              offset: controller.isPlayAll.value
                                  ? Offset.zero
                                  : const Offset(0.75, 0),
                              duration: const Duration(milliseconds: 120),
                              child: GestureDetector(
                                onHorizontalDragDown: (details) =>
                                    controller.dx = details.localPosition.dx,
                                onHorizontalDragStart: (details) =>
                                    controller.setIsPlayAll(
                                      details.localPosition.dx < controller.dx,
                                    ),
                                child: FloatingActionButton.extended(
                                  onPressed: () {
                                    if (controller.isPlayAll.value) {
                                      controller.toViewPlayAll();
                                    } else {
                                      controller.setIsPlayAll(true);
                                    }
                                  },
                                  label: Text(trUi('播放全部', 'Play all')),
                                  icon: const Icon(Icons.playlist_play),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                  body: _videos(enableMultiSelect, theme),
                ),
        );
      },
    );
    if (!isTelevision) return page;
    return TvContextMenu(
      openMenu: () {
        if (!controller.account.isLogin || controller.enableMultiSelect.value) {
          return;
        }
        showTvPageMenu(context, _menuItems(context, theme));
      },
      child: page,
    );
  }

  Widget _videos(bool enableMultiSelect, ThemeData theme) => refreshIndicator(
    onRefresh: controller.onRefresh,
    child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      controller: controller.scrollController,
      slivers: [
        if (!isTelevision) _buildHeader(enableMultiSelect, theme),
        SliverPadding(
          padding: isTelevision
              ? EdgeInsets.zero
              : EdgeInsets.only(
                  left: padding.left,
                  right: padding.right,
                  bottom: padding.bottom + 100,
                ),
          sliver: Obx(
            () => _buildBody(
              enableMultiSelect,
              theme,
              controller.loadingState.value,
            ),
          ),
        ),
      ],
    ).withBrowseFocus(priority: favVideoPriority),
  );

  Widget _tvPage(bool selecting, ThemeData theme) {
    final folder = controller.folderInfo.value;
    return TvPageColumns(
      width: 200,
      actions: [
        if (selecting) ...[
          IconButton(
            autofocus: true,
            tooltip: trUi('取消', 'Cancel'),
            onPressed: controller.handleSelect,
            icon: const Icon(Icons.close_outlined),
          ),
          Obx(
            () => Text(
              trUi(
                '已选 ${controller.checkedCount}',
                'Selected: ${controller.checkedCount}',
              ),
            ),
          ),
          ..._selectActions(theme),
        ] else
          ..._actions(theme),
        if (folder.mediaCount > 0)
          TextButton.icon(
            onPressed: controller.toViewPlayAll,
            icon: const Icon(Icons.playlist_play),
            label: Text(trUi('播放全部', 'Play all')),
          ),
        Center(child: _cover(theme, folder)),
        Text(folder.title, style: theme.textTheme.titleMedium),
        if (folder.intro?.isNotEmpty == true)
          Text(folder.intro!, maxLines: 2, overflow: .ellipsis),
        Text(
          trUi(
            '共${folder.mediaCount}条视频 · ${BiliUtils.isPublicFavText(folder.attr)}',
            'Videos: ${folder.mediaCount} · ${BiliUtils.isPublicFavText(folder.attr)}',
          ),
        ),
        if (folder.upper case final upper?)
          TextButton(
            onPressed: () => Get.toNamed('/member?mid=${upper.mid}'),
            child: Text(upper.name ?? ''),
          ),
      ],
      body: _videos(selecting, theme),
    );
  }

  Widget _buildHeader(bool enableMultiSelect, ThemeData theme) {
    return SliverAppBar.medium(
      leadingWidth: enableMultiSelect ? 125 : null,
      leading: enableMultiSelect
          ? Row(
              mainAxisSize: .min,
              children: [
                IconButton(
                  autofocus: isTelevision,
                  tooltip: trUi('取消', 'Cancel'),
                  onPressed: controller.handleSelect,
                  icon: const Icon(Icons.close_outlined),
                ),
                Obx(
                  () {
                    return Text(
                      trUi(
                        '已选: ${controller.checkedCount}',
                        'Selected: ${controller.checkedCount}',
                      ),
                      style: const TextStyle(fontSize: 15),
                    );
                  },
                ),
              ],
            )
          : null,
      expandedHeight: kToolbarHeight + 127,
      pinned: true,
      title: enableMultiSelect
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.folderInfo.value.title,
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  trUi(
                    '共${controller.folderInfo.value.mediaCount}条视频',
                    'Videos: ${controller.folderInfo.value.mediaCount}',
                  ),
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
      actions: enableMultiSelect ? _selectActions(theme) : _actions(theme),
      flexibleSpace: _flexibleSpace(theme),
    );
  }

  List<Widget> _actions(ThemeData theme) {
    return [
      IconButton(
        autofocus: isTelevision,
        tooltip: trUi('搜索', 'Search'),
        onPressed: () {
          final folderInfo = controller.folderInfo.value;
          Get.toNamed(
            '/favSearch',
            arguments: {
              'type': 0,
              'mediaId': int.parse(mediaId),
              'title': folderInfo.title,
              'count': folderInfo.mediaCount,
              'isOwner': controller.isOwner,
            },
          );
        },
        icon: const Icon(Icons.search_outlined),
      ),
      Obx(() {
        final attr = controller.folderInfo.value.attr;
        return attr == -1 || !BiliUtils.isPublicFav(attr)
            ? const SizedBox.shrink()
            : IconButton(
                iconSize: 22,
                tooltip: trUi('分享', 'Share'),
                onPressed: () => ShareUtils.shareText(
                  'https://www.bilibili.com/medialist/detail/ml${controller.mediaId}',
                ),
                icon: const Icon(Icons.share),
              );
      }),
      pageOrderBtn,
      Obx(
        () {
          return PopupMenuButton<FavOrderType>(
            icon: const Icon(Icons.sort),
            initialValue: controller.order.value,
            tooltip: trUi('排序方式', 'Sort by'),
            onSelected: (value) => controller
              ..order.value = value
              ..onReload(),
            itemBuilder: (context) => FavOrderType.values
                .map(
                  (e) => PopupMenuItem(
                    value: e,
                    child: e == controller.order.value
                        ? tvMenuAutofocus(Text(e.displayLabel))
                        : Text(e.displayLabel),
                  ),
                )
                .toList(),
          );
        },
      ),
      if (controller.account.isLogin && !isTelevision)
        PopupMenuButton(
          icon: const Icon(Icons.more_vert),
          itemBuilder: (context) => _menuItems(context, theme),
        ),
      const SizedBox(width: 10),
    ];
  }

  List<PopupMenuEntry> _menuItems(BuildContext context, ThemeData theme) {
    final isOwner = controller.isOwner;
    final folderInfo = controller.folderInfo.value;
    return [
      if (isOwner) ...[
        PopupMenuItem(
          onTap: controller.onSort,
          child: tvMenuAutofocus(Text(trUi('排序', 'Sort'))),
        ),
        PopupMenuItem(
          onTap: () =>
              Get.toNamed(
                '/createFav',
                parameters: {'mediaId': mediaId},
              )?.then((res) {
                if (res is FavFolderInfo) {
                  controller.folderInfo.value = res;
                }
              }),
          child: Text(trUi('编辑信息', 'Edit details')),
        ),
      ] else
        PopupMenuItem(
          onTap: () => controller.onFav(folderInfo.favState == 1),
          child: tvMenuAutofocus(
            Text(
              trUi(
                '${folderInfo.favState == 1 ? '取消' : ''}收藏',
                folderInfo.favState == 1
                    ? 'Remove from favorites'
                    : 'Add to favorites',
              ),
            ),
          ),
        ),
      if (BiliUtils.isPublicFav(folderInfo.attr))
        PopupMenuItem(
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (context) => RepostPanel(
              rid: controller.mediaId,
              dynType: 4300,
              pic: folderInfo.cover,
              title: folderInfo.title,
              uname: folderInfo.upper?.name,
            ),
          ),
          child: Text(trUi('分享至动态', 'Share to feed')),
        ),
      if (isOwner) ...<PopupMenuEntry>[
        PopupMenuItem(
          onTap: controller.cleanFav,
          child: Text(trUi('清除失效内容', 'Remove unavailable items')),
        ),
        if (!BiliUtils.isDefaultFav(folderInfo.attr)) ...[
          const PopupMenuDivider(height: 12),
          PopupMenuItem(
            onTap: () => showConfirmDialog(
              context: context,
              title: Text(trUi('确定删除该收藏夹?', 'Delete this folder?')),
              onConfirm: () =>
                  FavHttp.deleteFolder(mediaIds: mediaId).then((res) {
                    if (res.isSuccess) {
                      SmartDialog.showToast(trUi('删除成功', 'Deleted'));
                      Get.back(result: true);
                    } else {
                      res.toast();
                    }
                  }),
            ),
            child: Text(
              trUi('删除', 'Delete'),
              style: TextStyle(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ],
    ];
  }

  List<Widget> _selectActions(ThemeData theme) {
    final btnStyle = TextButton.styleFrom(visualDensity: .compact);
    final textStyle = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return [
      TextButton(
        style: btnStyle,
        onPressed: () => controller.handleSelect(checked: true),
        child: Text(trUi('全选', 'Select all')),
      ),
      TextButton(
        style: btnStyle,
        onPressed: () => RequestUtils.onCopyOrMove<FavDetailItemModel>(
          context: context,
          isCopy: true,
          ctr: controller,
          mediaId: controller.mediaId,
          mid: controller.account.mid,
        ),
        child: Text(trUi('复制', 'Copy'), style: textStyle),
      ),
      TextButton(
        style: btnStyle,
        onPressed: () => RequestUtils.onCopyOrMove<FavDetailItemModel>(
          context: context,
          isCopy: false,
          ctr: controller,
          mediaId: controller.mediaId,
          mid: controller.account.mid,
        ),
        child: Text(trUi('移动', 'Move'), style: textStyle),
      ),
      TextButton(
        style: btnStyle,
        onPressed: controller.onRemove,
        child: Text(
          trUi('删除', 'Delete'),
          style: TextStyle(color: theme.colorScheme.error),
        ),
      ),
      const SizedBox(width: 10),
    ];
  }

  Widget _cover(ThemeData theme, FavFolderInfo folderInfo) => Stack(
    clipBehavior: Clip.none,
    children: [
      Hero(
        tag: controller.heroTag,
        child: NetworkImgLayer(
          width: 176,
          height: 110,
          src: folderInfo.cover,
        ),
      ),
      Positioned(
        right: 6,
        top: 6,
        child: Obx(() {
          if (controller.isOwner || controller.loadingState.value is! Success) {
            return const SizedBox.shrink();
          }
          bool isFav = folderInfo.favState == 1;
          return iconButton(
            size: 28,
            iconSize: 18,
            tooltip: trUi(
              '${isFav ? '取消' : ''}收藏',
              isFav ? 'Remove from favorites' : 'Add to favorites',
            ),
            onPressed: () => controller.onFav(isFav),
            icon: isFav
                ? const Icon(Icons.favorite)
                : const Icon(Icons.favorite_border),
            bgColor: isFav
                ? theme.colorScheme.secondaryContainer
                : theme.colorScheme.onInverseSurface,
            iconColor: isFav
                ? theme.colorScheme.onSecondaryContainer
                : theme.colorScheme.onSurfaceVariant,
          );
        }),
      ),
    ],
  );

  Widget _flexibleSpace(ThemeData theme) {
    final style = TextStyle(
      height: 1,
      fontSize: 12.5,
      color: theme.colorScheme.outline,
    );
    return FlexibleSpaceBar(
      background: Padding(
        padding: EdgeInsets.only(
          top: kToolbarHeight + padding.top + 10,
          left: 12 + padding.left,
          right: 12,
          bottom: 7,
        ),
        child: SizedBox(
          height: 110,
          child: Obx(
            () {
              final folderInfo = controller.folderInfo.value;
              return Row(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cover(theme, folderInfo),
                  if (folderInfo.title.isNotEmpty)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              folderInfo.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: theme.textTheme.titleMedium!.fontSize,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Get.toNamed(
                              '/member?mid=${folderInfo.upper!.mid}',
                            ),
                            child: Text(
                              folderInfo.upper!.name!,
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ).withRemoteFocus(),
                          const SizedBox(height: 4),
                          if (folderInfo.intro?.isNotEmpty == true) ...[
                            Text(
                              folderInfo.intro!,
                              style: style,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                          ],
                          Text(
                            trUi(
                              '共${folderInfo.mediaCount}条视频 · ${BiliUtils.isPublicFavText(folderInfo.attr)}',
                              'Videos: ${folderInfo.mediaCount} · ${BiliUtils.isPublicFavText(folderInfo.attr)}',
                            ),
                            style: style,
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    bool enableMultiSelect,
    ThemeData theme,
    LoadingState<List<FavDetailItemModel>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) {
                  if (index == response.length) {
                    controller.onLoadMore();
                    return Container(
                      height: 60,
                      alignment: Alignment.center,
                      child: Text(
                        controller.isEnd
                            ? trUi('没有更多了', 'No more items')
                            : trUi('加载中...', 'Loading…'),
                        style: TextStyle(
                          color: theme.colorScheme.outline,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }
                  FavDetailItemModel item = response[index];
                  return FavVideoCardH(
                    item: item,
                    index: index,
                    ctr: controller,
                  );
                },
                itemCount: response.length + 1,
              )
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }
}
