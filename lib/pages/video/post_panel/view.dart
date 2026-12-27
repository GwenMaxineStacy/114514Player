import 'dart:async';
import 'dart:math';

import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/post_panel/popup_menu_text.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/player_label.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class PostPanel extends CommonSlidePage {
  const PostPanel({
    super.key,
    super.enableSlide,
    required this.videoDetailController,
    required this.plPlayerController,
  });

  final VideoDetailController videoDetailController;
  final PlPlayerController plPlayerController;

  @override
  State<PostPanel> createState() => _PostPanelState();

  static void updateSegment({
    required bool isFirst,
    required PostSegmentModel item,
    required double value,
  }) {
    if (isFirst) {
      item.segment.first = value;
    } else {
      item.segment.second = value;
    }
    if (item.category == SegmentType.poi_highlight ||
        item.actionType == ActionType.full) {
      item.segment.second = value;
    }
  }

  static Widget segmentWidget(
    ThemeData theme, {
    required PostSegmentModel item,
    required double Function() currentPos, // get real-time pos
    required double videoDuration,
  }) {
    Widget segment(bool isFirst) => Builder(
      builder: (context) {
        String value = DurationUtils.formatDuration(
          isFirst ? item.segment.first : item.segment.second,
        );
        return Row(
          spacing: 5,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trUi(
                '${isFirst ? '开始' : '结束'}: $value',
                '${isFirst ? 'Start' : 'End'}: $value',
              ),
            ),
            iconButton(
              context: context,
              size: 26,
              tooltip: trUi('设为当前', 'Use current time'),
              icon: const Icon(Icons.my_location),
              onPressed: () {
                updateSegment(
                  isFirst: isFirst,
                  item: item,
                  value: currentPos(),
                );
                (context as Element).markNeedsBuild();
              },
            ),
            iconButton(
              context: context,
              size: 26,
              tooltip: isFirst
                  ? trUi('视频开头', 'Start of video')
                  : trUi('视频结尾', 'End of video'),
              icon: isFirst
                  ? const Icon(Icons.first_page)
                  : const Icon(Icons.last_page),
              onPressed: () {
                updateSegment(
                  isFirst: isFirst,
                  item: item,
                  value: isFirst ? 0 : videoDuration,
                );
                (context as Element).markNeedsBuild();
              },
            ),
            iconButton(
              context: context,
              size: 26,
              tooltip: trUi('编辑', 'Edit'),
              icon: const Icon(Icons.edit),
              onPressed: () async {
                String initV = value;
                final String? res;
                final textField = TextFormField(
                  initialValue: value,
                  autofocus: true,
                  textInputAction: .done,
                  onChanged: (value) => initV = value,
                  decoration: PlatformUtils.isMobile
                      ? const InputDecoration(
                          border: .none,
                          isDense: true,
                          contentPadding: .zero,
                        )
                      : null,
                  onFieldSubmitted: (value) => Get.back(result: initV),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d:.]+')),
                  ],
                );
                if (PlatformUtils.isDesktop || MediaQuery.isTabletOf(context)) {
                  res = await showDialog<String>(
                    context: context,
                    builder: (context) => AlertDialog(
                      content: textField,
                      title: Text(
                        trUi(
                          '${isFirst ? '开始' : '结束'}: ',
                          '${isFirst ? 'Start' : 'End'}: ',
                        ),
                        style: const TextStyle(fontSize: 16),
                      ),
                      contentPadding: const .fromLTRB(24, 6, 24, 16),
                      actions: [
                        TextButton(
                          onPressed: Get.back,
                          child: Text(
                            trUi('取消', 'Cancel'),
                            style: TextStyle(color: theme.colorScheme.outline),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Get.back(result: initV),
                          child: Text(trUi('确定', 'OK')),
                        ),
                      ],
                    ),
                  );
                } else {
                  res = await showModalBottomSheet<String>(
                    context: context,
                    useSafeArea: true,
                    isScrollControlled: true,
                    constraints: const BoxConstraints(maxWidth: 450),
                    builder: (context) {
                      final colorScheme = ColorScheme.of(context);
                      return Padding(
                        padding: const .symmetric(horizontal: 16, vertical: 10),
                        child: ViewInsetsSafeArea(
                          child: SafeArea(
                            bottom: true,
                            child: Row(
                              spacing: 10,
                              mainAxisSize: .min,
                              children: [
                                Text(
                                  trUi(
                                    '${isFirst ? '开始' : '结束'}: ',
                                    '${isFirst ? 'Start' : 'End'}: ',
                                  ),
                                ),
                                Expanded(child: textField),
                                iconButton(
                                  size: 34,
                                  iconSize: 19,
                                  tooltip: trUi('取消', 'Cancel'),
                                  onPressed: Get.back,
                                  iconColor: colorScheme.outline,
                                  bgColor: colorScheme.onInverseSurface,
                                  icon: const Icon(Icons.clear),
                                ),
                                iconButton(
                                  size: 34,
                                  iconSize: 19,
                                  tooltip: trUi('确定', 'OK'),
                                  onPressed: () => Get.back(result: initV),
                                  iconColor: colorScheme.onSecondaryContainer,
                                  bgColor: colorScheme.secondaryContainer,
                                  icon: const Icon(Icons.check),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                }
                if (res != null) {
                  try {
                    List<num> split = res
                        .split(':')
                        .reversed
                        .map(num.parse)
                        .toList();
                    double duration = 0;
                    for (int i = 0; i < split.length; i++) {
                      duration += split[i] * pow(60, i);
                    }
                    if (duration <= videoDuration) {
                      updateSegment(
                        isFirst: isFirst,
                        item: item,
                        value: duration,
                      );
                      (context as Element).markNeedsBuild();
                    }
                  } catch (e) {
                    if (kDebugMode) debugPrint(e.toString());
                  }
                }
              },
            ),
          ],
        );
      },
    );

    if (item.category != SegmentType.poi_highlight) {
      return Wrap(
        runSpacing: 8,
        spacing: 16,
        children: [segment(true), segment(false)],
      );
    }
    return segment(true);
  }
}

class _PostPanelState extends State<PostPanel>
    with SingleTickerProviderStateMixin, CommonSlideMixin {
  late final VideoDetailController videoDetailController =
      widget.videoDetailController;
  late final PlPlayerController plPlayerController = widget.plPlayerController;
  late final List<PostSegmentModel> list = videoDetailController.postList;

  double get videoDuration => plPlayerController.durationInMilliseconds / 1000;

  double currentPos() => plPlayerController.positionInMilliseconds / 1000;

  @override
  Widget buildPage() {
    return SimpleScaffold(
      appBar: SizedBox(
        height: 45,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                trUi('提交片段', 'Submit segment'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
            iconButton(
              size: 32,
              context: context,
              tooltip: trUi('添加片段', 'Add segment'),
              onPressed: () {
                setState(() {
                  list.insert(
                    0,
                    PostSegmentModel(
                      segment: Pair(
                        first: 0,
                        second: currentPos(),
                      ),
                      category: SegmentType.sponsor,
                      actionType: ActionType.skip,
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add),
            ),
            const SizedBox(width: 10),
            iconButton(
              size: 32,
              context: context,
              tooltip: trUi('关闭', 'Close'),
              onPressed: Get.back,
              icon: const Icon(Icons.close),
            ),
            const SizedBox(width: 16),
          ],
        ),
      ),
      body: enableSlide ? slideList() : buildList(),
      fab: list.isEmpty
          ? null
          : ViewSafeArea.bottom(
              minRight: kFloatingActionButtonMargin,
              minBottom: kFloatingActionButtonMargin,
              child: FloatingActionButton(
                tooltip: trUi('提交', 'Submit'),
                onPressed: () => showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(
                      trUi('确定无误再提交', 'Check the details before submitting'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: Get.back,
                        child: Text(
                          trUi('取消', 'Cancel'),
                          style: TextStyle(color: theme.colorScheme.outline),
                        ),
                      ),
                      TextButton(
                        onPressed: _onPost,
                        child: Text(trUi('确定提交', 'Confirm submission')),
                      ),
                    ],
                  ),
                ),
                child: const Icon(Icons.check),
              ),
            ),
    );
  }

  late Key _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = PrimaryScrollController.of(context);
    _key = ValueKey(controller.hashCode);
  }

  @override
  Widget buildList() {
    if (list.isEmpty) {
      return scrollableError;
    }
    return CustomScrollView(
      key: _key,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        ViewSliverSafeArea.bottom(
          minBottom: 88,
          sliver: SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, index) {
              return _buildItem(index, list[index]);
            },
          ),
        ),
      ],
    );
  }

  Future<void> _onPost() async {
    Get.back();
    final res = await SponsorBlock.postSkipSegments(
      bvid: videoDetailController.bvid,
      cid: videoDetailController.cid.value,
      videoDuration: videoDuration,
      segments: list,
    );

    if (res case Success(:final response)) {
      Get.back();
      SmartDialog.showToast(trUi('提交成功', 'Submitted'));
      list.clear();
      videoDetailController.handleSBData(response);
      if (videoDetailController.blockListener == null) {
        videoDetailController.initSkip();
      }
    } else {
      SmartDialog.showToast(trUi('提交失败: $res', 'Submission failed: $res'));
    }
  }

  Widget _buildItem(int index, PostSegmentModel item) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 5,
          ),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.onInverseSurface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
          ),
          child: Builder(
            builder: (context) => Column(
              spacing: 8,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (item.actionType != ActionType.full)
                  PostPanel.segmentWidget(
                    theme,
                    item: item,
                    currentPos: currentPos,
                    videoDuration: videoDuration,
                  ),
                Wrap(
                  runSpacing: 8,
                  spacing: 16,
                  children: [
                    PopupMenuText(
                      title: trUi('分类', 'Category'),
                      value: () => item.category,
                      onSelected: (e) {
                        bool flag = false;
                        if (item.category == SegmentType.exclusive_access ||
                            item.category == SegmentType.poi_highlight) {
                          flag = true;
                        }
                        item.category = e;
                        List<ActionType> constraintList = e.toActionType;
                        if (!constraintList.contains(item.actionType)) {
                          item.actionType = constraintList.first;
                          flag = true;
                        }
                        switch (e) {
                          case SegmentType.poi_highlight:
                            PostPanel.updateSegment(
                              isFirst: false,
                              item: item,
                              value: item.segment.first,
                            );
                            break;
                          case SegmentType.exclusive_access:
                            PostPanel.updateSegment(
                              isFirst: true,
                              item: item,
                              value: 0,
                            );
                            break;
                          default:
                        }
                        if (flag) {
                          (context as Element).markNeedsBuild();
                        }
                        return flag;
                      },
                      itemBuilder: (context) => SegmentType.values
                          .map(
                            (e) => PopupMenuItem(
                              value: e,
                              child: Text(playerLabel(e.title)),
                            ),
                          )
                          .toList(),
                      getSelectTitle: (category) => playerLabel(category.title),
                    ),
                    PopupMenuText(
                      title: trUi('行为类别', 'Action'),
                      value: () => item.actionType,
                      onSelected: (e) {
                        bool flag = false;
                        if (item.actionType == ActionType.full) {
                          flag = true;
                        }
                        item.actionType = e;
                        if (e == ActionType.full) {
                          flag = true;
                          PostPanel.updateSegment(
                            isFirst: true,
                            item: item,
                            value: 0,
                          );
                        }
                        if (flag) {
                          (context as Element).markNeedsBuild();
                        }
                        return flag;
                      },
                      itemBuilder: (context) => ActionType.values
                          .map(
                            (e) => PopupMenuItem(
                              enabled: item.category.toActionType.contains(e),
                              value: e,
                              child: Text(playerLabel(e.title)),
                            ),
                          )
                          .toList(),
                      getSelectTitle: (i) => playerLabel(i.title),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 4,
          child: iconButton(
            context: context,
            size: 26,
            tooltip: trUi('移除', 'Remove'),
            icon: const Icon(Icons.clear),
            onPressed: () {
              setState(() {
                list.removeAt(index);
              });
            },
          ),
        ),
        Positioned(
          top: 0,
          left: 4,
          child: iconButton(
            context: context,
            size: 26,
            tooltip: trUi('预览', 'Preview'),
            icon: const Icon(Icons.preview_outlined),
            onPressed: () async {
              final player = plPlayerController.videoPlayerController;
              if (player != null) {
                final start = (item.segment.first * 1000).round();
                Future<void> seekTo() => plPlayerController.seekTo(
                  Duration(milliseconds: (item.segment.second * 1000).round()),
                );
                if (start <= 0) {
                  seekTo();
                  if (!player.state.playing) {
                    await plPlayerController.play();
                  }
                  return;
                }
                final seek = max(0, start - 2000);
                await plPlayerController.seekTo(Duration(milliseconds: seek));
                if (!player.state.playing) {
                  await plPlayerController.play();
                }
                if (start > seek) {
                  final posSub = player.stream.position.listen(
                    null,
                    cancelOnError: true,
                  );
                  final timer = Timer(
                    const Duration(seconds: 10),
                    posSub.cancel,
                  );
                  final duration = Duration(milliseconds: start);
                  posSub.onData((pos) {
                    if (pos >= duration) {
                      seekTo();
                      timer.cancel();
                      posSub.cancel();
                    }
                  });
                } else {
                  seekTo();
                }
              }
            },
          ),
        ),
      ],
    );
  }
}
