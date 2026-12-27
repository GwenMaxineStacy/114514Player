import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/member/tags.dart';
import 'package:PiliPlus/pages/common/fab_mixin.dart';
import 'package:PiliPlus/pages/follow/child/child_controller.dart';
import 'package:PiliPlus/pages/follow/child/child_view.dart';
import 'package:PiliPlus/pages/follow/controller.dart';
import 'package:PiliPlus/pages/follow_tag_sort/view.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FollowPage extends StatefulWidget {
  const FollowPage({super.key});

  @override
  State<FollowPage> createState() => _FollowPageState();

  static void toFollowPage({dynamic mid, String? name}) {
    if (mid == null) return;
    Get.toNamed(
      '/follow',
      arguments: {
        'mid': safeToInt(mid),
        'name': name,
      },
    );
  }
}

class _FollowPageState extends State<FollowPage>
    with SingleTickerProviderStateMixin, BaseFabMixin, LazyFabMixin {
  final _tag = Utils.generateRandomString(8);
  late final FollowController _followController;

  String get _orderLabel {
    final order = _followController.orderType.value;
    return trUi(
      order.title,
      order == .def ? 'Recently followed' : 'Most visited',
    );
  }

  @override
  void initState() {
    super.initState();
    _followController = Get.put(FollowController(_tag), tag: _tag);
  }

  @override
  bool onNotification(UserScrollNotification notification) {
    if (notification.metrics.axisDirection == .down) {
      return super.onNotification(notification);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final page = isTelevision
        ? _tvPage()
        : SimpleScaffold(
            appBar: _buildAppBar,
            body: _followController.isOwner
                ? fabAnimWrapper(
                    child: Obx(
                      () => _buildBody(_followController.followState.value),
                    ),
                  )
                : _childPage(),
            fab: _followController.isOwner
                ? SlideTransition(
                    position: fabAnimation,
                    child: Padding(
                      padding: .only(
                        right: kFloatingActionButtonMargin + padding.right,
                        bottom: kFloatingActionButtonMargin + padding.bottom,
                      ),
                      child: FloatingActionButton.extended(
                        onPressed: _followController.toggleOrderType,
                        icon: const Icon(Icons.format_list_bulleted, size: 20),
                        label: Obx(
                          () => Text(_orderLabel),
                        ),
                      ),
                    ),
                  )
                : null,
          );
    if (!isTelevision || !_followController.isOwner) return page;
    return TvContextMenu(
      openMenu: () => showTvPageMenu(context, _menuItems(context)),
      child: page,
    );
  }

  Widget _tvPage() {
    final bar = _buildAppBar;
    if (!_followController.isOwner) {
      return Material(
        child: SafeArea(
          child: TvReadOnlyHeader(title: bar.title!, body: _childPage()),
        ),
      );
    }
    return Obx(() {
      final state = _followController.followState.value;
      final tabs = _followController.tabs;
      final controller = _followController.tabController;
      return TvPageColumns(
        width: 172,
        actions: [
          ?bar.title,
          ...?bar.actions,
          TextButton.icon(
            onPressed: _followController.toggleOrderType,
            icon: const Icon(Icons.format_list_bulleted),
            label: Obx(() => Text(_orderLabel)),
          ),
          if (state is Success && controller != null) ...[
            TvPageTabs(
              controller: controller,
              labels: [
                for (final item in tabs)
                  '${item.displayName}${item.count == null ? '' : '(${item.count})'}',
              ],
              onReselect: _scrollToTop,
            ),
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final index = controller.index;
                final item = tabs[index];
                if (!BiliUtils.isCustomFollowTag(item.tagid)) {
                  return const SizedBox.shrink();
                }
                return TextButton(
                  onPressed: () => _onHandleTag(index, item),
                  child: Text(
                    trUi('管理「${item.name}」', 'Manage “${item.name}”'),
                  ),
                );
              },
            ),
          ],
        ],
        body: state is Success ? _tabPages() : _buildBody(state),
      );
    });
  }

  AppBar get _buildAppBar => AppBar(
    title: _followController.isOwner
        ? Text(trUi('我的关注', 'Following'))
        : Obx(() {
            final name = _followController.name.value;
            if (name != null) {
              return Text(trUi('$name的关注', 'Accounts followed by $name'));
            }
            return const SizedBox.shrink();
          }),
    actions: _followController.isOwner
        ? [
            IconButton(
              autofocus: isTelevision,
              onPressed: () => RequestUtils.createFavTag(
                context,
                _followController.onCreateFavTag,
              ),
              icon: const Icon(Icons.add),
              tooltip: trUi('新建分组', 'New group'),
            ),
            IconButton(
              onPressed: () {
                if (_followController.followState.value is! Success) {
                  return;
                }
                Get.to(FollowTagSortPage(controller: _followController));
              },
              icon: const Icon(Icons.sort),
              tooltip: trUi('分组排序', 'Reorder groups'),
            ),
            IconButton(
              onPressed: () => Get.toNamed(
                '/followSearch',
                arguments: {
                  'mid': _followController.mid,
                },
              ),
              icon: const Icon(Icons.search_outlined),
              tooltip: trUi('搜索', 'Search'),
            ),
            if (!isTelevision)
              PopupMenuButton(
                icon: const Icon(Icons.more_vert),
                itemBuilder: _menuItems,
              ),
            const SizedBox(width: 6),
          ]
        : null,
  );

  List<PopupMenuEntry> _menuItems(BuildContext context) => [
    PopupMenuItem(
      onTap: () => Get.toNamed('/blackListPage'),
      child: tvMenuAutofocus(
        Row(
          spacing: 10,
          mainAxisSize: .min,
          children: [
            const Icon(Icons.block, size: 19),
            Text(trUi('黑名单管理', 'Manage blocklist')),
          ],
        ),
      ),
    ),
  ];

  Widget _childPage([MemberTagItemModel? item]) => FollowChildPage(
    tag: _tag,
    controller: _followController,
    mid: _followController.mid,
    tagid: item?.tagid,
  );

  Widget _tabPages() => tabBarView(
    controller: _followController.tabController,
    children: _followController.tabs.map(_childPage).toList(),
  );

  void _scrollToTop(int index) {
    final tag = '$_tag${_followController.tabs[index].tagid}';
    if (Get.isRegistered<FollowChildController>(tag: tag)) {
      Get.find<FollowChildController>(tag: tag).animateToTop();
    }
  }

  Widget _buildBody(LoadingState loadingState) {
    return switch (loadingState) {
      Loading() => m3eLoading,
      Success() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ViewSafeArea.horizontal(
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              controller: _followController.tabController,
              tabs: List.generate(_followController.tabs.length, (index) {
                return Obx(() {
                  final item = _followController.tabs[index];
                  int? count = item.count;
                  if (BiliUtils.isCustomFollowTag(item.tagid)) {
                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onLongPress: () {
                        Feedback.forLongPress(context);
                        _onHandleTag(index, item);
                      },
                      onSecondaryTap: PlatformUtils.isMobile
                          ? null
                          : () => _onHandleTag(index, item),
                      child: Tab(
                        child: Row(
                          children: [
                            Text(
                              '${item.displayName}${count != null ? '($count)' : ''} ',
                            ),
                            const Icon(Icons.menu, size: 18),
                          ],
                        ),
                      ),
                    ).withRemoteFocus();
                  }
                  return Tab(
                    text:
                        '${item.displayName}${count != null ? '($count)' : ''}',
                  );
                });
              }),
              onTap: (value) {
                if (!_followController.tabController!.indexIsChanging) {
                  _scrollToTop(value);
                }
              },
            ),
          ),
          Expanded(child: _tabPages()),
        ],
      ),
      Error() => _childPage(),
    };
  }

  void _onHandleTag(int index, MemberTagItemModel item) {
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        clipBehavior: Clip.hardEdge,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          DialogOption(
            onPressed: () {
              Get.back();
              String tagName = item.name!;
              showConfirmDialog(
                context: context,
                title: Text(trUi('编辑分组名称', 'Edit group name')),
                content: TextFormField(
                  autofocus: true,
                  initialValue: tagName,
                  onChanged: (value) => tagName = value,
                  inputFormatters: [LengthLimitingTextInputFormatter(16)],
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
                onConfirm: () {
                  if (tagName.isNotEmpty) {
                    _followController.onUpdateTag(item, tagName);
                  }
                },
              );
            },
            child: Text(
              trUi('修改名称', 'Rename'),
              style: const TextStyle(fontSize: 14),
            ),
          ),
          DialogOption(
            onPressed: () {
              Get.back();
              showConfirmDialog(
                context: context,
                title: Text(trUi('删除分组', 'Delete group')),
                content: Text(
                  trUi(
                    '删除后，该分组下的用户依旧保留？',
                    'Delete this group? You will still follow its members.',
                  ),
                ),
                onConfirm: () => _followController.onDelTag(index, item.tagid!),
              );
            },
            child: Text(
              trUi('删除分组', 'Delete group'),
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}
