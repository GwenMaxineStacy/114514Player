import 'package:PiliPlus/common/widgets/image_viewer/hero.dart';
import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/pages/common/dyn/dyn_layout.dart';
import 'package:PiliPlus/common/widgets/image/opus_gallery_layout.dart';

import 'dart:math';

import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show tabBarScrollPhysics;
import 'package:PiliPlus/common/widgets/sliver/sliver_to_box_adapter.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models/common/dynamic/article_type.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/models/dynamics/article_content_model.dart' show Pic;
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicStat, Tribee;
import 'package:PiliPlus/pages/article/controller.dart';
import 'package:PiliPlus/pages/article/widgets/article_ops.dart';
import 'package:PiliPlus/pages/article/widgets/html_render.dart';
import 'package:PiliPlus/pages/article/widgets/opus_content.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_reverse.dart';
import 'package:PiliPlus/pages/article/widgets/sliver_to_box_adapter.dart';
import 'package:PiliPlus/pages/common/dyn/common_dyn_page.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:html/parser.dart' as parser;
import 'package:material_ui/material_ui.dart';

class ArticlePage extends StatefulWidget {
  const ArticlePage({super.key});

  static Future<void>? toArticlePage({
    required String id,
    required ArticleType type,
    int? rootRpId,
    int? secondRpId,
    bool viewComment = false,
    bool off = false,
  }) {
    return Get.offOrToNamed(
      '/articlePage',
      arguments: {
        'id': id,
        'type': type,
        rootRpIdKey: ?rootRpId,
        secondRpIdKey: ?secondRpId,
        if (viewComment) 'viewComment': true,
      },
      off: off,
      preventDuplicates: false,
    );
  }

  @override
  State<ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends CommonDynPageState<ArticlePage>
    with DynReplyLocateStateMixin {
  @override
  late final ArticleController controller;
  @override
  bool get isArticle => true;

  @override
  dynamic get arguments => {'id': controller.id};

  UniqueKey? _centerKey;
  bool get reverse => _centerKey != null;
  String get _articleUrl =>
      controller.type == .read && !controller.isLoaded.value
      ? 'https://www.bilibili.com/read/cv${controller.id}'
      : controller.url;

  @override
  void initState() {
    final args = Get.arguments;
    controller = Get.putOrFind(
      ArticleController.new,
      tag: (args['type']! as ArticleType).name + args['id']!,
    );
    if (args.containsKey('viewComment') || controller.rootRpId != null) {
      _centerKey = UniqueKey();
    }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision) {
      final bar = _buildAppBar();
      return TvContextMenu(
        openMenu: () => showTvPageMenu(context, _menuItems(context)),
        child: TvPageColumns(
          width: 146,
          actions: [
            ?bar.title,
            ...?bar.actions,
            Obx(() {
              if (!controller.isLoaded.value) return const SizedBox.shrink();
              final count = max(0, controller.count.value);
              return TextButton.icon(
                onPressed: controller.queryBySort,
                icon: const Icon(Icons.sort, size: 16),
                label: Text(
                  trUi(
                    '${NumUtils.numFormat(count)}条回复\n${controller.sortType.value.descShort}',
                    '${NumUtils.numFormat(count)} replies\n${controller.sortType.value.descShort}',
                  ),
                  textAlign: .center,
                ),
              );
            }),
            _buildBottom(),
          ],
          body: _buildPage(),
        ),
      );
    }
    return fabAnimWrapper(
      child: SimpleScaffold(
        appBar: _buildAppBar(),
        body: Padding(
          padding: .only(left: padding.left, right: padding.right),
          child: _buildPage(),
        ),
        fab: SlideTransition(
          position: fabAnimation,
          child: _buildBottom(),
        ),
      ),
    );
  }

  Widget _readingPane({required Widget child, bool replies = false}) {
    if (!isTelevision) return child;
    final scroll = replies
        ? controller.scrollController
        : PrimaryScrollController.of(context);
    return Focus(
      onKeyEvent: (pane, event) {
        final key = event.logicalKey;
        if (key != .arrowUp && key != .arrowDown) return .ignored;
        if (event is KeyUpEvent || !scroll.hasClients) return .handled;
        final down = key == .arrowDown;
        final bounds = pane.rect;
        final current = primaryFocus;
        final origin = current == pane || current == null
            ? (down ? bounds.top : bounds.bottom)
            : current.rect.center.dy;
        FocusNode? next;
        var distance = double.infinity;
        for (final node in pane.traversalDescendants) {
          if (node is FocusScopeNode || node == current) continue;
          final rect = node.rect;
          if (!bounds.overlaps(rect) || rect.height >= bounds.height) continue;
          final delta = (rect.center.dy - origin) * (down ? 1 : -1);
          if (delta > 0 && delta < distance) {
            distance = delta;
            next = node;
          }
        }
        if (next != null) {
          FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
            next,
            alignmentPolicy: down ? .keepVisibleAtEnd : .keepVisibleAtStart,
          );
        } else {
          final position = scroll.position;
          final step = position.viewportDimension * (down ? 0.75 : -0.75);
          final target = (position.pixels + step).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          );
          if (target != position.pixels) {
            pane.requestFocus();
            position.jumpTo(target);
          }
        }
        return .handled;
      },
      child: child,
    );
  }

  Widget _buildPage() {
    if (isPortrait) {
      return DynLayout(
        left: _readingPane(
          child: SelectionArea(
            child: CustomScrollView(
              primary: true,
              key: _centerKey,
              center: _centerKey,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                _buildContent(),
                SelectionContainer.disabled(
                  child: SliverToBoxAdapter(
                    child: Divider(
                      thickness: 8,
                      color: colorScheme.outline.withValues(alpha: 0.05),
                    ),
                  ),
                ),
                SelectionContainer.disabled(
                  key: _centerKey,
                  child: isTelevision
                      ? const SliverToBoxAdapter()
                      : buildReplyHeader(),
                ),
                SelectionContainer.disabled(
                  child: Obx(() => replyList(controller.loadingState.value)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    _centerKey = null;
    return DynLayout(
      left: _readingPane(
        child: SelectionArea(
          child: CustomScrollView(
            primary: true,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ViewSliverSafeArea.bottom(
                sliver: _buildContent(),
              ),
            ],
          ),
        ),
      ),
      right: _readingPane(
        replies: true,
        child: MiniScaffold(
          body: refreshIndicator(
            onRefresh: controller.onRefresh,
            child: CustomScrollView(
              controller: isTelevision ? controller.scrollController : null,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (!isTelevision) buildReplyHeader(),
                Obx(() => replyList(controller.loadingState.value)),
              ],
            ),
          ),
        ),
      ),
      ratio: controller.ratio,
    );
  }

  Widget _buildContent() => SliverPadding(
    padding: const .symmetric(horizontal: 12, vertical: 8),
    sliver: Obx(
      () {
        if (controller.isLoaded.value) {
          final Widget content;
          late final modules = controller.opusData?.modules;
          if (controller.opus != null) {
            // if (kDebugMode) debugPrint('json page');
            content = OpusContent(
              opus: controller.opus!,
              images: controller.images,
              opusId: controller.id,
              reverse: reverse,
            );
          } else if (modules?.moduleBlocked case final moduleBlocked?) {
            // if (kDebugMode) debugPrint('moduleBlocked');
            content = SliverToBoxAdapter(
              child: moduleBlockedItem(context, colorScheme, moduleBlocked),
            );
          } else if (controller.articleData?.content != null) {
            if (controller.articleData?.type == 3) {
              // json
              return ArticleOpus(
                reverse: reverse,
                ops: controller.articleData?.ops,
              );
            }
            // if (kDebugMode) debugPrint('html page');
            final res = parser.parse(controller.articleData!.content!);
            if (res.body!.children.isEmpty) {
              content = SliverToBoxAdapter(
                child: htmlRender(
                  context: context,
                  html: controller.articleData!.content!,
                ),
              );
            } else {
              content = SliverListReverse.separated(
                reverse: reverse,
                itemCount: res.body!.children.length,
                itemBuilder: (context, index) {
                  return htmlRender(
                    context: context,
                    element: res.body!.children[index],
                  );
                },
                separatorBuilder: (_, _) => const SizedBox(height: 10),
              );
            }
          } else {
            content = const SliverToBoxAdapter(child: Text('NULL'));
          }

          final isOpus = controller.type == .opus;

          return SliverMainAxisGroup(
            slivers: [
              if (isOpus)
                if (modules?.moduleTop?.display?.album?.pics case final pics?
                    when pics.isNotEmpty)
                  SliverToBoxAdapter(child: _buildImageGallery(pics)),
              if (controller.summary.title != null)
                SliverToBoxWithVisibilityAdapter(
                  onVisibilityChanged: controller.showTitle.call,
                  child: Text(
                    controller.summary.title!,
                    style: const TextStyle(fontSize: 17, fontWeight: .bold),
                  ),
                ),
              SliverToBoxAdapter(child: _buildAuthor()),
              if (isOpus) ...?modules?.moduleTribee?.items?.map(_buildTribee),
              if (isOpus && modules?.moduleCollection != null)
                SliverToBoxAdapter(
                  child: SelectionContainer.disabled(
                    child: opusCollection(
                      colorScheme,
                      modules!.moduleCollection!,
                    ),
                  ),
                ),
              content,
            ],
          );
        }

        return const SliverToBoxAdapter();
      },
    ),
  );

  Widget _buildTribee(Tribee tribee) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const .only(bottom: 8),
        child: Material(
          borderRadius: Style.borderRadius6,
          color: colorScheme.onInverseSurface,
          child: InkWell(
            borderRadius: Style.borderRadius6,
            onTap: tribee.jumpUrl == null
                ? null
                : () => PiliScheme.routePushFromUrl(tribee.jumpUrl!),
            child: Padding(
              padding: const .symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  NetworkImgLayer(
                    src: tribee.faceUrl,
                    width: 30,
                    height: 30,
                    borderRadius: Style.borderRadius6,
                  ),
                  const SizedBox(width: 10),
                  Text('${tribee.name}${tribee.suffix ?? ''}'),
                  SizedBox(
                    height: 20,
                    child: VerticalDivider(
                      width: 20,
                      color: colorScheme.outline.withValues(alpha: .4),
                    ),
                  ),
                  Text(
                    '${tribee.dynCountText ?? ''} · ${tribee.latestTimeText ?? ''}',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  AppBar _buildAppBar() => AppBar(
    title: Obx(() {
      if (controller.isLoaded.value && controller.showTitle.value) {
        return Text(
          controller.summary.title!,
          maxLines: isTelevision ? 3 : null,
          overflow: isTelevision ? .ellipsis : null,
        );
      }
      return const SizedBox.shrink();
    }),
    actions: [
      const SizedBox(width: 4),
      if (!isPortrait) ratioWidget(),
      IconButton(
        autofocus: isTelevision,
        tooltip: trUi('浏览器打开', 'Open in browser'),
        onPressed: () => PageUtils.inAppWebview(_articleUrl),
        icon: const Icon(Icons.open_in_browser_outlined, size: 19),
      ),
      if (!isTelevision)
        PopupMenuButton(
          icon: const Icon(Icons.more_vert, size: 19),
          itemBuilder: _menuItems,
        ),
      const SizedBox(width: 6),
    ],
  );

  List<PopupMenuEntry> _menuItems(BuildContext context) => [
    PopupMenuItem(
      onTap: () => ShareUtils.shareText(_articleUrl),
      child: tvMenuAutofocus(
        Row(
          spacing: 10,
          mainAxisSize: .min,
          children: [
            const Icon(Icons.share_outlined, size: 19),
            Text(trUi('分享', 'Share')),
          ],
        ),
      ),
    ),
    PopupMenuItem(
      onTap: () => Utils.copyText(_articleUrl),
      child: Row(
        spacing: 10,
        mainAxisSize: .min,
        children: [
          const Icon(Icons.copy_rounded, size: 19),
          Text(trUi('复制链接', 'Copy link')),
        ],
      ),
    ),
    if (controller.stats.value != null &&
        controller.commentType == 12 &&
        controller.opusData?.modules.moduleBlocked == null)
      PopupMenuItem(
        onTap: () async {
          final summary = controller.summary;
          try {
            if (summary.cover == null) {
              if (!await controller.getArticleInfo(true)) {
                return;
              }
            }
            if (mounted) {
              PageUtils.pmShare(
                this.context,
                content: {
                  "id": controller.commentId,
                  "title": trUi("- 哔哩哔哩专栏", '- Bilibili article'),
                  "headline": summary.title!, // throw
                  "source": 6,
                  "thumb": summary.cover!,
                  "author": summary.author!.name,
                  "author_id": summary.author!.mid.toString(),
                },
              );
            }
          } catch (e) {
            SmartDialog.showToast(e.toString());
          }
        },
        child: Row(
          spacing: 10,
          mainAxisSize: .min,
          children: [
            const Icon(Icons.forward_to_inbox, size: 19),
            Text(trUi('分享至消息', 'Send in a message')),
          ],
        ),
      ),
  ];

  Widget _buildBottom() {
    if (!controller.showDynActionBar) {
      return isTelevision ? Center(child: replyButton) : fabButton;
    }

    late final primary = theme.colorScheme.primary;
    late final outline = theme.colorScheme.outline;
    late final btnStyle = TextButton.styleFrom(
      tapTargetSize: .padded,
      padding: const .symmetric(horizontal: 15),
      foregroundColor: outline,
    );

    return Padding(
      padding: isTelevision
          ? .zero
          : .only(left: padding.left, right: padding.right),
      child: Obx(() {
        final stats = controller.stats.value;

        final fab = isTelevision
            ? Center(child: replyButton)
            : Padding(
                padding: .only(
                  right: kFloatingActionButtonMargin,
                  bottom:
                      kFloatingActionButtonMargin +
                      (stats != null ? 0 : padding.bottom),
                ),
                child: replyButton,
              );

        if (stats == null) {
          return isTelevision
              ? fab
              : Align(alignment: .bottomRight, child: fab);
        }

        Widget textIconButton({
          required IconData icon,
          required String text,
          required DynamicStat? stat,
          required VoidCallback onPressed,
          IconData? activatedIcon,
        }) {
          final bool status;
          final String count;
          if (stat != null) {
            status = stat.status ?? false;
            count = stat.count != null ? NumUtils.numFormat(stat.count) : text;
          } else {
            status = false;
            count = text;
          }
          final color = status ? primary : outline;
          return TextButton.icon(
            style: btnStyle,
            onPressed: onPressed,
            label: Text(count, style: TextStyle(color: color)),
            icon: Icon(status ? activatedIcon : icon, size: 16, color: color),
          );
        }

        return Column(
          mainAxisSize: .min,
          crossAxisAlignment: isTelevision ? .stretch : .end,
          children: [
            fab,
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.08),
                  ),
                ),
              ),
              padding: isTelevision ? .zero : .only(bottom: padding.bottom),
              child: Flex(
                direction: isTelevision ? Axis.vertical : Axis.horizontal,
                mainAxisSize: isTelevision ? .min : .max,
                children: [
                  Expanded(
                    flex: isTelevision ? 0 : 1,
                    child: Builder(
                      builder: (btnContext) {
                        final forward = stats.forward;
                        return textIconButton(
                          text: trUi('转发', 'Repost'),
                          icon: FontAwesomeIcons.shareFromSquare,
                          stat: forward,
                          onPressed: () {
                            if (controller.opusData == null &&
                                controller.articleData?.dynIdStr == null) {
                              SmartDialog.showToast(
                                'err: ${controller.id}',
                              );
                              return;
                            }
                            final summary = controller.summary;
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (context) => RepostPanel(
                                item: controller.opusData,
                                dynIdStr: controller.articleData?.dynIdStr,
                                pic: summary.cover,
                                title: summary.title,
                                uname: summary.author?.name,
                                replyInfo: (
                                  oid: controller.oid,
                                  replyType: controller.replyType,
                                ),
                                mentionItem: summary.author?.mentionItem,
                                onSuccess: () {
                                  if (forward != null) {
                                    int count = forward.count ?? 0;
                                    forward.count = count + 1;
                                    if (btnContext.mounted) {
                                      (btnContext as Element?)
                                          ?.markNeedsBuild();
                                    }
                                  }
                                },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  // Expanded(
                  //   child: textIconButton(
                  //     text: trUi('分享', 'Share'),
                  //     icon: CustomIcons.share_node,
                  //     stat: null,
                  //     onPressed: () => ShareUtils.shareText(controller.url),
                  //   ),
                  // ),
                  Expanded(
                    flex: isTelevision ? 0 : 1,
                    child: textIconButton(
                      icon: FontAwesomeIcons.star,
                      activatedIcon: FontAwesomeIcons.solidStar,
                      text: trUi('收藏', 'Favorite'),
                      stat: stats.favorite,
                      onPressed: controller.onFav,
                    ),
                  ),
                  Expanded(
                    flex: isTelevision ? 0 : 1,
                    child: textIconButton(
                      icon: FontAwesomeIcons.comment,
                      text: trUi('评论', 'Comments'),
                      stat: stats.comment,
                      onPressed: _jumpToComment,
                    ),
                  ),
                  Expanded(
                    flex: isTelevision ? 0 : 1,
                    child: textIconButton(
                      icon: FontAwesomeIcons.thumbsUp,
                      activatedIcon: FontAwesomeIcons.solidThumbsUp,
                      text: trUi('点赞', 'Like'),
                      stat: stats.like,
                      onPressed: controller.onLike,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildImageGallery(List<Pic> pics) {
    final length = pics.length;
    Widget child = Stack(
      clipBehavior: .none,
      children: [
        PageView.builder(
          physics: tabBarScrollPhysics,
          horizontalDragGestureRecognizer:
              CustomHorizontalDragGestureRecognizer.new,
          onPageChanged: controller.topIndex.call,
          itemCount: length,
          itemBuilder: (context, index) {
            final pic = pics[index];
            Widget child = CachedNetworkImage(
              width: .infinity,
              gaplessPlayback: true,
              fit: pic.isLongPic == true ? .cover : null,
              imageUrl: ImageUtils.thumbnailUrl(pic.url, quality: 60),
              fadeInDuration: const Duration(milliseconds: 120),
              fadeOutDuration: const Duration(milliseconds: 120),
              placeholder: (_, _) => Image.asset(Assets.loading),
            );
            if (!(pic.isLongPic ?? false) &&
                pic.width != null &&
                pic.height != null) {
              child = AspectRatio(
                aspectRatio: pic.width! / pic.height!,
                child: child,
              );
            }
            return GestureDetector(
              behavior: .opaque,
              onTap: () => PageUtils.imageView(
                quality: 60,
                imgList: pics.map((e) => SourceModel(url: e.url!)).toList(),
                initialPage: index,
              ),
              child: fromHero(
                tag: pic.url!,
                child: Stack(
                  clipBehavior: .none,
                  alignment: .center,
                  children: [
                    child,
                    if (pic.isLongPic == true)
                      PBadge(
                        right: 12,
                        bottom: 12,
                        text: trUi('长图', 'Long image'),
                        type: .primary,
                      ),
                  ],
                ),
              ),
            ).withRemoteFocus();
          },
        ),
        Obx(
          () => PBadge(
            top: 6,
            right: 6,
            type: .gray,
            text: '${controller.topIndex.value + 1}/$length',
          ),
        ),
      ],
    );
    late final pic = pics.first;
    if (pics.length == 1 && pic.width != null && pic.height != null) {
      child = OpusGalleryLayout(
        width: pic.width!,
        height: pic.height!,
        child: child,
      );
    } else {
      child = AspectRatio(
        aspectRatio: Style.aspectRatio16x9,
        child: child,
      );
    }
    return Padding(
      padding: const .only(bottom: 10),
      child: child,
    );
  }

  Widget? _buildAuthor() {
    final pubTime =
        controller.opusData?.modules.moduleAuthor?.pubTs ??
        controller.articleData?.publishTime;
    return Padding(
      padding: const .symmetric(vertical: 10),
      child: GestureDetector(
        onTap: () => Get.toNamed(
          '/member?mid=${controller.summary.author?.mid}',
        ),
        child: SelectionContainer.disabled(
          child: Row(
            spacing: 10,
            children: [
              NetworkImgLayer(
                width: 40,
                height: 40,
                type: .avatar,
                src: controller.summary.author?.face,
              ),
              Flexible(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      controller.summary.author?.name ?? '',
                      style: TextStyle(
                        fontSize: theme.textTheme.titleSmall!.fontSize,
                      ),
                    ),
                    if (pubTime != null)
                      Text(
                        DateFormatUtils.format(pubTime),
                        style: TextStyle(
                          color: theme.colorScheme.outline,
                          fontSize: theme.textTheme.labelSmall!.fontSize,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ).withRemoteFocus(),
    );
  }

  void _jumpToComment() {
    if (!isPortrait) {
      if (isTelevision && controller.scrollController.hasClients) {
        controller.scrollController.jumpToTop();
      }
      return;
    }
    if (_centerKey == null) {
      _centerKey = UniqueKey();
      setState(() {});
    } else {
      PrimaryScrollController.of(context).jumpToTop();
    }
  }

  @override
  Widget httpError({String? errMsg, VoidCallback? onReload}) {
    return ArticleSliverToBoxAdapter(
      child: HttpError(
        isSliver: false,
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    );
  }
}
