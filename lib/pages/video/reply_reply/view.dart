import 'package:PiliPlus/common/skeleton/video_reply.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/simple_colored_box.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_pinned_header.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/reply/reply_footer_mixin.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/video/reply_reply/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/widget_ext.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class VideoReplyReplyPanel extends CommonSlidePage {
  const VideoReplyReplyPanel({
    super.key,
    super.enableSlide,
    this.id,
    required this.oid,
    required this.rpid,
    this.dialog,
    this.firstFloor,
    required this.isVideoDetail,
    required this.replyType,
    this.isNested = false,
    this.upMid,
    this.onRemoveRoot,
    this.onOpenSource,
  });
  final int? id;
  final int oid;
  final int rpid;
  final int? dialog;
  final ReplyInfo? firstFloor;
  final bool isVideoDetail;
  final int replyType;
  final bool isNested;
  final Int64? upMid;
  final ValueChanged<ReplyInfo>? onRemoveRoot;
  final VoidCallback? onOpenSource;

  VideoReplyReplyController createController() => VideoReplyReplyController(
    hasRoot: firstFloor != null,
    id: id,
    oid: oid,
    rpid: rpid,
    dialog: dialog,
    replyType: replyType,
  );

  static Future<void>? toReply({
    required int oid,
    required int rootId,
    int? rpId,
    required int type,
    Uri? uri,
  }) {
    return Get.to(
      arguments: {
        'oid': oid,
        'rpid': rootId,
        'id': ?rpId,
        'type': type,
        'enterUri': ?uri?.toString(), // save panel
      },
      () => SimpleScaffold(
        appBar: isTelevision
            ? null
            : AppBar(
                title: Text(trUi('评论详情', 'Comment thread')),
                actions: [
                  IconButton(
                    tooltip: trUi('前往', 'Go to source'),
                    onPressed: uri == null
                        ? null
                        : () => PiliScheme.routePush(uri, businessId: type),
                    icon: const Icon(Icons.open_in_browser),
                  ),
                ],
              ),
        body: ViewSafeArea.horizontal(
          child: VideoReplyReplyPanel(
            enableSlide: false,
            oid: oid,
            rpid: rootId,
            isVideoDetail: false,
            replyType: type,
            firstFloor: null,
            id: rpId,
            onOpenSource: uri == null
                ? null
                : () => PiliScheme.routePush(uri, businessId: type),
          ),
        ).constraintWidth(),
      ),
    );
  }

  @override
  State<VideoReplyReplyPanel> createState() => _VideoReplyReplyPanelState();
}

class _VideoReplyReplyPanelState extends State<VideoReplyReplyPanel>
    with SingleTickerProviderStateMixin, CommonSlideMixin, ReplyFooterMixin {
  @override
  late final VideoReplyReplyController controller;
  late final _tag = Utils.makeHeroTag('${widget.rpid}${widget.dialog}');
  @override
  ColorScheme get colorScheme => theme.colorScheme;
  late final bool isDialogue = widget.dialog != null;
  FocusScopeNode? _readerScope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrollSontroller = isTelevision
        ? null
        : PrimaryScrollController.maybeOf(context);
    controller
      ..didChangeDependencies(context)
      ..nestedController = scrollSontroller is ExtendedNestedScrollController
          ? scrollSontroller
          : null;
  }

  @override
  void initState() {
    super.initState();
    controller = Get.put<VideoReplyReplyController>(
      widget.createController(),
      tag: _tag,
    );
    if (isTelevision) {
      _readerScope = FocusScopeNode(directionalTraversalEdgeBehavior: .stop);
      _restoreReaderFocus(initial: true);
    }
  }

  // The first frame can contain only skeletons. Retry after data, an error
  // or a replacement footer arrives, without stealing focus from a dialog.
  void _restoreReaderFocus({bool initial = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final scope = _readerScope!;
      if (!initial && !scope.hasPrimaryFocus) return;
      final target = scope.traversalDescendants
          .where(_isReaderTarget)
          .firstOrNull;
      (target ?? scope).requestFocus();
    });
  }

  @override
  void dispose() {
    _readerScope?.dispose();
    Get.delete<VideoReplyReplyController>(tag: _tag);
    super.dispose();
  }

  @override
  Widget buildPage() {
    Widget child() => enableSlide ? slideList() : buildList();
    if (isTelevision) {
      return FocusScope(
        node: _readerScope,
        child: Material(
          color: theme.canvasColor,
          child: MiniScaffold(
            body: TvReadOnlyHeader(
              title: Text(
                isDialogue
                    ? trUi('对话列表', 'Conversation')
                    : trUi('评论详情', 'Comment thread'),
              ),
              body: TvReplyReader(child: buildList()),
            ),
          ),
        ),
      );
    }
    return SimpleColoredBox(
      color: theme.canvasColor,
      child: MiniScaffold(
        body: widget.isVideoDetail
            ? Column(
                children: [
                  Container(
                    height: 45,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 1,
                          color: theme.dividerColor.withValues(alpha: 0.1),
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.only(left: 12, right: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          isDialogue
                              ? trUi('对话列表', 'Conversation')
                              : trUi('评论详情', 'Comment thread'),
                        ),
                        IconButton(
                          tooltip: trUi('关闭', 'Close'),
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: Get.back,
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: child()),
                ],
              )
            : child(),
      ),
    );
  }

  ReplyInfo? get firstFloor => widget.firstFloor ?? controller.firstFloor.value;

  ScrollController get scrollController =>
      controller.nestedController ?? controller.scrollController;

  @override
  Widget buildList() {
    return refreshIndicator(
      onRefresh: controller.onRefresh,
      isClampingScrollPhysics: !isTelevision && widget.isNested,
      child: CustomScrollView(
        key: ValueKey(scrollController.hashCode),
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!isDialogue) ...[
            if ((widget.firstFloor ?? controller.firstFloor.value)
                case final firstFloor?)
              _header(firstFloor)
            else
              Obx(() {
                final firstFloor = controller.firstFloor.value;
                if (firstFloor == null) {
                  return const SliverToBoxAdapter();
                }
                return _header(firstFloor);
              }),
            if (!isTelevision) _sortWidget(theme.colorScheme),
          ],
          Obx(
            () => _buildBody(controller.loadingState.value),
          ),
        ],
      ),
    );
  }

  Widget _header(ReplyInfo firstFloor) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: ReplyItemGrpc(
            tvDetail: isTelevision,
            actionsInMenu: isTelevision,
            replyItem: firstFloor,
            onOpenSource: widget.onOpenSource,
            onDelete: isTelevision
                ? (item, _) {
                    if (!mounted) return;
                    widget.onRemoveRoot?.call(item);
                    if (ModalRoute.isCurrentOf(context) == true) {
                      Navigator.of(context).pop();
                    }
                  }
                : null,
            replyLevel: 2,
            onReply: (replyItem) => controller.onReply(replyItem, index: -1),
            upMid: widget.upMid ?? controller.upMid,
            onCheckReply: controller.onCheckReply,
          ),
        ),
        if (!isTelevision)
          SliverToBoxAdapter(
            child: Divider(
              height: 20,
              color: theme.dividerColor.withValues(alpha: 0.1),
              thickness: 6,
            ),
          ),
      ],
    );
  }

  Widget _sortWidget(ColorScheme colorScheme) {
    return SliverPinnedHeader(
      backgroundColor: colorScheme.surface,
      child: Padding(
        padding: const .fromLTRB(12, 2.5, 6, 2.5),
        child: Row(
          spacing: 6,
          children: [
            Obx(
              () {
                final count = controller.count.value;
                return count != -1
                    ? Text(
                        trUi(
                          '相关回复共${NumUtils.numFormat(count)}条',
                          'Related replies: ${NumUtils.numFormat(count)}',
                        ),
                        style: const TextStyle(fontSize: 13),
                      )
                    : const SizedBox.shrink();
              },
            ),
            IconButton(
              visualDensity: .compact,
              onPressed: () {
                if (controller.replyTree.rawValue != null) {
                  controller
                    ..showReplyTree = !controller.showReplyTree
                    ..replyTree.refresh();
                  return;
                }

                if (controller.isEnd && controller.foldCard == null) {
                  controller.buildTree();
                } else if (controller.inFetchReply) {
                  SmartDialog.showToast(
                    trUi('正在拉取评论，请稍后', 'Loading comments…'),
                  );
                } else {
                  if (controller.foldCard != null) {
                    controller.nextReplyRound();
                    return;
                  }
                  final count = controller.count.rawValue;
                  if (count != -1) {
                    final total = (count / 20).ceil();
                    final remain = total - (controller.page - 1);
                    if (remain < 5) {
                      controller.nextReplyRound();
                      return;
                    }
                  }
                  showConfirmDialog(
                    context: context,
                    title: Text(
                      trUi(
                        '是否加载全部评论以显示线程化评论？',
                        'Load all comments for threaded view?',
                      ),
                    ),
                    content: Text(
                      trUi(
                        '这将消耗一定流量\n且可能导致IP或账号风控',
                        'This uses data and may trigger restrictions on your IP address or account.',
                      ),
                    ),
                    onConfirm: controller.nextReplyRound,
                  );
                }
              },
              icon: const Icon(Icons.view_comfortable_outlined, size: 22),
              color: colorScheme.outline,
              tooltip: trUi('线程化展示', 'Threaded view'),
            ),
            Expanded(
              child: Obx(
                () {
                  final progress = controller.progress.value;
                  if (controller.replyTree.rawValue != null ||
                      progress == 0.0 ||
                      progress == 1.0) {
                    return const SizedBox.shrink();
                  }
                  return LinearProgressIndicator(
                    // ignore: deprecated_member_use
                    year2023: true,
                    borderRadius: const .all(.circular(4)),
                    value: progress,
                    stopIndicatorColor: Colors.transparent,
                  );
                },
              ),
            ),
            TextButton.icon(
              style: Style.buttonStyle,
              onPressed: controller.queryBySort,
              icon: Icon(Icons.sort, size: 16, color: colorScheme.secondary),
              label: Obx(
                () => Text(
                  trUi(
                    controller.sortType.value.label,
                    controller.sortType.value.localizedTitle,
                  ),
                  style: TextStyle(fontSize: 13, color: colorScheme.secondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(LoadingState<List<ReplyInfo>?> loadingState) {
    if (isTelevision) _restoreReaderFocus();
    final jumpIndex = controller.index.value;
    switch (loadingState) {
      case Loading():
        return const SliverPrototypeExtentList(
          prototypeItem: VideoReplySkeleton(),
          delegate: SliverSingleChildDelegate(
            count: 8,
            child: VideoReplySkeleton(),
          ),
        );
      case Success(:final response!):
        if (controller.replyTree.value case final tree?
            when controller.showReplyTree) {
          return SuperSliverList.builder(
            listController: controller.listController,
            itemCount: tree.length + 1,
            itemBuilder: (context, index) {
              if (index == tree.length) {
                return buildEndItem();
              }

              final node = tree[index];
              final child = ReplyItemGrpc(
                tvDetail: isTelevision,
                actionsInMenu: isTelevision,
                replyItem: node.reply,
                replyLevel: 2,
                upMid: controller.upMid,
                onCheckReply: controller.onCheckReply,
                depth: node.depth,
                reason: node.reason,
                onReply: (reply) => controller.onReplyByTreeNode(index, reply),
                onDelete: (reply, _) =>
                    controller.onRemoveByTreeNode(index, reply),
                collapsed: node.collapsed,
                toggleCollapse: node.isLeaf
                    ? null
                    : () => controller.toggleCollapseTree(index),
                onScrollLeft: node.depth > 0
                    ? () => controller.setIndexByTreeNode(index, node.parent)
                    : null,
              );
              if (jumpIndex == index) {
                return controller.colorAnimWrapper(colorScheme, child);
              }
              return child;
            },
          );
        } else {
          return SuperSliverList.builder(
            listController: controller.listController,
            itemBuilder: (context, index) {
              if (index == response.length) {
                return buildFooter();
              }

              final child = _replyItem(context, response[index], index);
              if (jumpIndex == index) {
                return controller.colorAnimWrapper(theme.colorScheme, child);
              }
              return child;
            },
            itemCount: response.length + 1,
          );
        }
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: controller.onReload,
        );
    }
  }

  Widget _replyItem(BuildContext context, ReplyInfo replyItem, int index) {
    return ReplyItemGrpc(
      tvDetail: isTelevision,
      actionsInMenu: isTelevision,
      key: ValueKey(replyItem.id),
      onOpenSource: widget.onOpenSource,
      replyItem: replyItem,
      replyLevel: isDialogue ? 3 : 2,
      onReply: (replyItem) => controller.onReply(replyItem, index: index),
      onDelete: (item, subIndex) => controller.onRemove(index, item, subIndex),
      upMid: controller.upMid,
      dialogueCallback: isDialogue
          ? _onJumpToParent
          : (replyItem) => _showDialogue(context, replyItem),
      getReplyChain: () => controller.getParentChain(index, firstFloor),
      onCheckReply: controller.onCheckReply,
    );
  }

  Future<void> _onJumpToParent(ReplyInfo replyItem) async {
    final result = await controller.jumpToParent(replyItem.parent);
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    switch (result) {
      case ParentJumpResult.failed:
        SmartDialog.showToast(
          trUi('加载失败，请重试', 'Could not load replies. Try again.'),
        );
      case ParentJumpResult.unavailable:
        SmartDialog.showToast(
          trUi('评论可能已被删除', 'This comment may have been deleted'),
        );
      case ParentJumpResult.found:
        if (isTelevision) _focusReply(replyItem.parent);
      case ParentJumpResult.cancelled:
        return;
    }
  }

  void _focusReply(Int64 id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      for (final node in _readerScope!.traversalDescendants) {
        if (!_isReplyCard(node)) continue;
        final card = node.context!
            .findAncestorWidgetOfExactType<ReplyItemGrpc>();
        if (card?.replyItem.id == id) {
          FocusTraversalPolicy.defaultTraversalRequestFocusCallback(node);
          return;
        }
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _showDialogue(BuildContext context, ReplyInfo replyItem) {
    MiniScaffold.of(context).showBottomSheet(
      constraints: const BoxConstraints(),
      (context) => VideoReplyReplyPanel(
        oid: replyItem.oid.toInt(),
        rpid: replyItem.root.toInt(),
        dialog: replyItem.dialog.toInt(),
        onOpenSource: widget.onOpenSource,
        replyType: widget.replyType,
        isVideoDetail: true,
        isNested: widget.isNested,
      ),
    );
  }
}

bool _isReplyCard(FocusNode node) =>
    node is! FocusScopeNode &&
    node.context?.findAncestorWidgetOfExactType<ReplyItemGrpc>()?.tvDetail ==
        true;

bool _isReaderTarget(FocusNode node) {
  if (_isReplyCard(node)) return true;
  final context = node.context;
  if (context == null || node is FocusScopeNode) return false;
  if (context.findAncestorWidgetOfExactType<ReplyFoldButton>() != null) {
    return true;
  }
  // HttpError also contains selectable text with its own focus node.
  return context.findAncestorWidgetOfExactType<FilledButton>() != null &&
      context.findAncestorWidgetOfExactType<HttpError>()?.onReload != null;
}

class TvReplyReader extends StatelessWidget {
  const TvReplyReader({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: (node, event) {
      final key = event.logicalKey;
      if (key == .arrowLeft || key == .arrowRight) return .handled;
      if (key != .arrowUp && key != .arrowDown) return .ignored;
      if (event is KeyUpEvent) return .handled;
      final current = primaryFocus;
      if (current == null || current is FocusScopeNode) return .ignored;
      final down = key == .arrowDown;
      FocusNode? next;
      var distance = double.infinity;
      for (final candidate in node.traversalDescendants) {
        if (candidate == current || !_isReaderTarget(candidate)) continue;
        final box = candidate.context?.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        final delta =
            (candidate.rect.center.dy - current.rect.center.dy) *
            (down ? 1 : -1);
        if (delta > 0 && delta < distance) {
          next = candidate;
          distance = delta;
        }
      }
      if (next != null) {
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
          next,
          alignmentPolicy: down ? .keepVisibleAtEnd : .keepVisibleAtStart,
        );
      }
      return .handled;
    },
    child: child,
  );
}
