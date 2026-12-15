import 'package:PiliPlus/common/widgets/gesture/tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/scaffold/bottom_sheet.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models_new/video/video_ai_conclusion/model_result.dart';
import 'package:PiliPlus/models_new/video/video_ai_conclusion/part_outline.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, KeyRepeatEvent;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class AiConclusionPanel extends CommonSlidePage {
  final AiConclusionResult item;

  const AiConclusionPanel({
    super.key,
    required this.item,
  });

  @override
  State<AiConclusionPanel> createState() => _AiDetailState();

  static void _seek(int seconds) {
    Get.find<VideoDetailController>(
      tag: Get.arguments['heroTag'],
    ).plPlayerController.seekTo(Duration(seconds: seconds));
  }

  static Widget buildContent(
    BuildContext context,
    ThemeData theme,
    AiConclusionResult res, {
    Key? key,
    bool tap = true,
  }) {
    final outline = res.outline;
    final hasOutline = outline != null && outline.isNotEmpty;
    return SelectionArea(
      child: CustomScrollView(
        key: key,
        shrinkWrap: !tap,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (res.summary?.isNotEmpty == true) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  res.summary!,
                  style: const TextStyle(fontSize: 15, height: 1.5),
                ),
              ),
            ),
            if (hasOutline)
              SliverToBoxAdapter(
                child: Divider(
                  height: 20,
                  color: theme.dividerColor.withValues(alpha: 0.1),
                  thickness: 6,
                ),
              ),
          ],
          if (hasOutline)
            SliverPadding(
              padding: EdgeInsets.only(
                left: 14,
                right: 14,
                bottom: !tap
                    ? 0
                    : MediaQuery.viewPaddingOf(context).bottom + 100,
              ),
              sliver: SliverList.builder(
                itemCount: outline.length,
                itemBuilder: (context, index) {
                  final item = outline[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (index != 0) const SizedBox(height: 10),
                      Text(
                        item.title!,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...?item.partOutline?.map(
                        (item) => Wrap(
                          children: [
                            Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontSize: 14,
                                  color: theme.colorScheme.onSurface,
                                  height: 1.5,
                                ),
                                children: [
                                  TextSpan(
                                    text: DurationUtils.formatDuration(
                                      item.timestamp,
                                    ),
                                    style: tap
                                        ? TextStyle(
                                            color: theme.colorScheme.primary,
                                          )
                                        : null,
                                    recognizer: tap
                                        ? (NoDeadlineTapGestureRecognizer()
                                            ..onTap = () {
                                              try {
                                                _seek(item.timestamp!);
                                              } catch (_) {}
                                            })
                                        : null,
                                  ),
                                  const TextSpan(text: ' '),
                                  TextSpan(text: item.content!),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _AiDetailState extends State<AiConclusionPanel>
    with SingleTickerProviderStateMixin, CommonSlideMixin {
  @override
  Widget buildPage() {
    if (isTelevision) {
      final sheet = context.findAncestorWidgetOfExactType<BottomSheet_>();
      return _TvConclusion(
        item: widget.item,
        onClose: sheet?.onClosing ?? () => Navigator.maybePop(context),
        onSeek: AiConclusionPanel._seek,
      );
    }
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          GestureDetector(
            onTap: Get.back,
            child: SizedBox(
              height: 35,
              child: Center(
                child: Container(
                  width: 32,
                  height: 3,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: const BorderRadius.all(Radius.circular(3)),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: enableSlide ? slideList() : buildList(),
          ),
        ],
      ),
    );
  }

  late Key _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isTelevision) {
      final controller = PrimaryScrollController.of(context);
      _key = ValueKey(controller.hashCode);
    }
  }

  @override
  Widget buildList() {
    return AiConclusionPanel.buildContent(
      context,
      theme,
      widget.item,
      key: _key,
    );
  }
}

class _TvConclusion extends StatefulWidget {
  const _TvConclusion({
    required this.item,
    required this.onClose,
    required this.onSeek,
  });

  final AiConclusionResult item;
  final VoidCallback onClose;
  final ValueChanged<int> onSeek;

  @override
  State<_TvConclusion> createState() => _TvConclusionState();
}

class _TvConclusionState extends State<_TvConclusion> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyRepeatEvent &&
        (key == .select || key == .enter || key == .numpadEnter)) {
      return .handled;
    }
    if (key == .goBack || key == .browserBack || key == .escape) {
      if (event is KeyDownEvent) widget.onClose();
      return .handled;
    }
    if (key != .arrowUp && key != .arrowDown) return .ignored;
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final down = key == .arrowDown;
      final focus = FocusManager.instance.primaryFocus;
      if (focus?.focusInDirection(down ? .down : .up) != true) {
        final position = _scroll.position;
        final step = position.viewportDimension * (down ? 0.8 : -0.8);
        _scroll.jumpTo(
          (position.pixels + step).clamp(0.0, position.maxScrollExtent),
        );
      }
    }
    return .handled;
  }

  Widget _part(PartOutline part) {
    final seconds = part.timestamp;
    final text = Text(part.content ?? '');
    if (seconds == null || seconds < 0) return text;
    void seek() => widget.onSeek(seconds);
    return withTvActivation(
      GestureDetector(
        behavior: .opaque,
        onTap: seek,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: .start,
            children: [
              Text(
                DurationUtils.formatDuration(seconds),
                style: TextStyle(color: ColorScheme.of(context).primary),
              ),
              const SizedBox(width: 8),
              Expanded(child: text),
            ],
          ),
        ),
      ),
      seek,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return FocusScope(
      onKeyEvent: _onKey,
      child: Material(
        color: ColorScheme.of(context).surface,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                autofocus: true,
                tooltip: trUi('关闭AI总结', 'Close AI summary'),
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    if (item.summary?.isNotEmpty == true) Text(item.summary!),
                    for (final section in item.outline ?? const []) ...[
                      const SizedBox(height: 10),
                      Text(
                        section.title ?? '',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      ...?section.partOutline?.map(_part),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
