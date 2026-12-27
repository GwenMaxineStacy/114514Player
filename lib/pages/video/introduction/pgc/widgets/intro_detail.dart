import 'package:PiliPlus/common/widgets/keep_alive_wrapper.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show tabBarScrollPhysics;
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/models/common/stat_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/episode_panel/tv_panel_focus.dart';
import 'package:PiliPlus/pages/pgc_review/view.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, KeyRepeatEvent;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class PgcIntroPanel extends CommonSlidePage {
  final PgcInfoModel item;
  final List<VideoTagItem>? videoTags;

  const PgcIntroPanel({
    super.key,
    required this.item,
    super.enableSlide,
    this.videoTags,
  });

  @override
  State<PgcIntroPanel> createState() => _IntroDetailState();
}

class _IntroDetailState extends State<PgcIntroPanel>
    with TickerProviderStateMixin, CommonSlideMixin {
  late final ScrollController _controller;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _controller = ScrollController();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget buildPage() {
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TabBar(
                  controller: _tabController,
                  dividerHeight: 0,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  tabs: [
                    Tab(text: trUi('详情', 'Details')),
                    Tab(text: trUi('点评', 'Reviews')),
                  ],
                  onTap: (index) {
                    if (!_tabController.indexIsChanging) {
                      if (index == 0) {
                        _controller.animToTop();
                      }
                    }
                  },
                ),
              ),
              IconButton(
                autofocus: isTelevision,
                tooltip: trUi('关闭', 'Close'),
                icon: const Icon(Icons.close, size: 20),
                onPressed: Get.back,
              ),
              const SizedBox(width: 2),
            ],
          ),
          Expanded(
            child: enableSlide ? slideList() : buildList(),
          ),
        ],
      ),
    ).withPanelFocus(context);
  }

  @override
  Widget buildList() {
    return TabBarView(
      controller: _tabController,
      physics: tabBarScrollPhysics,
      horizontalDragGestureRecognizer: horizontalDragGestureRecognizer,
      children: [
        KeepAliveWrapper(child: _buildInfo()),
        PgcReviewPage(
          name: widget.item.title!,
          mediaId: widget.item.mediaId,
        ),
      ],
    );
  }

  KeyEventResult _scrollText(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowDown && key != .arrowUp) return .ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return .ignored;
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || !_controller.hasClients) return .ignored;
    final down = key == .arrowDown;
    final remaining = down
        ? focus.rect.bottom - node.rect.bottom
        : node.rect.top - focus.rect.top;
    if (remaining <= 1) return .ignored;
    final position = _controller.position;
    final step = remaining.clamp(0.0, position.viewportDimension * 0.8);
    final target = (position.pixels + (down ? step : -step)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return .ignored;
    _controller.jumpTo(target);
    return .handled;
  }

  Widget _buildInfo() {
    final TextStyle smallTitle = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurface,
    );
    final TextStyle textStyle = TextStyle(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final info = CustomScrollView(
      controller: _controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        ViewSliverSafeArea.bottom(
          minLeft: 14,
          minRight: 14,
          minTop: 14,
          sliver: SliverList.list(
            children: [
              SelectionText(
                widget.item.title!,
                style: const TextStyle(fontSize: 16),
              ).withPanelMenu(() => Utils.copyText(widget.item.title!)),
              const SizedBox(height: 4),
              Row(
                spacing: 6,
                children: [
                  StatWidget(
                    type: StatType.play,
                    value: widget.item.stat!.view,
                  ),
                  StatWidget(
                    type: StatType.danmaku,
                    value: widget.item.stat!.danmaku,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                spacing: 6,
                children: [
                  if (widget.item.areas?.isNotEmpty ?? false)
                    Text(
                      widget.item.areas!.first.name!,
                      style: smallTitle,
                    ),
                  Text(
                    widget.item.publish!.pubTimeShow!,
                    style: smallTitle,
                  ),
                  Text(
                    widget.item.newEp!.desc!,
                    style: smallTitle,
                  ),
                ],
              ),
              if (widget.item.evaluate?.isNotEmpty == true) ...[
                const SizedBox(height: 20),
                Text(
                  trUi('简介：', 'About: '),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                SelectionText(
                  widget.item.evaluate!,
                  style: textStyle,
                ).withPanelMenu(() => Utils.copyText(widget.item.evaluate!)),
              ],
              if (widget.item.actors?.isNotEmpty == true) ...[
                const SizedBox(height: 20),
                Text(
                  trUi('演职人员：', 'Cast and crew: '),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.item.actors!,
                  style: textStyle,
                ).withPanelMenu(() => Utils.copyText(widget.item.actors!)),
              ],
              if (widget.videoTags?.isNotEmpty == true) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.videoTags!
                      .map(
                        (item) => SearchText(
                          fontSize: 13,
                          text: item.tagName!,
                          onTap: (tagName) => Get.toNamed(
                            '/searchResult',
                            parameters: {'keyword': tagName},
                          ),
                          onLongPress: Utils.copyText,
                        ).withPanelMenu(() => Utils.copyText(item.tagName!)),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (!isTelevision) return info;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _scrollText,
      child: info,
    );
  }
}
