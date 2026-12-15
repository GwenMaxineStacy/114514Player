import 'package:PiliPlus/common/widgets/custom_toast.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/player_label.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvSegment {
  const TvSegment(this.start, this.title, this.source, [this.range]);
  final int start;
  final String title;
  final String source;
  final SegmentModel? range;
}

List<TvSegment> tvSegments(
  Iterable<ViewPointSegment> chapters,
  Iterable<SegmentModel> blocks,
  int duration,
) {
  final items = <(int, int, String), TvSegment>{};
  bool valid(int ms) => ms >= 0 && (duration <= 0 || ms < duration);
  for (final chapter in chapters) {
    final start = (chapter.from ?? -1) * 1000;
    if (!valid(start)) continue;
    final title = chapter.title?.trim() ?? '';
    items[(start, 0, title)] = TvSegment(
      start,
      title.isEmpty ? trUi('章节', 'Chapter') : title,
      trUi('官方章节', 'Official chapters'),
    );
  }
  for (final block in blocks) {
    final (start, end) = block.segment;
    if (!valid(start)) continue;
    final highlight = block.segmentType == SegmentType.poi_highlight;
    if (!highlight && end <= start) continue;
    final title = playerLabel(block.segmentType.shortTitle);
    items[(start, highlight ? 0 : end, block.segmentType.name)] = TvSegment(
      start,
      title,
      trUi('空降助手', 'SponsorBlock'),
      highlight ? null : block,
    );
  }
  return items.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}

class TvSegments extends StatefulWidget {
  const TvSegments({super.key, required this.items, required this.position});
  final List<TvSegment> items;
  final int position;

  @override
  State<TvSegments> createState() => _TvSegmentsState();
}

class _TvSegmentsState extends State<TvSegments> {
  late int index = widget.items
      .lastIndexWhere((e) => e.start <= widget.position)
      .clamp(0, widget.items.length - 1);
  bool end = false;
  String time(int ms) => DurationUtils.formatDuration(ms ~/ 1000);

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final current = widget.items[index];
    if (key == .arrowLeft || key == .arrowRight) {
      if (event is KeyUpEvent) return .handled;
      setState(() {
        if (key == .arrowRight) {
          if (current.range != null && !end) {
            end = true;
          } else if (index + 1 < widget.items.length) {
            index++;
            end = false;
          }
        } else if (end) {
          end = false;
        } else if (index > 0) {
          index--;
          end = widget.items[index].range != null;
        }
      });
      return .handled;
    }
    if (key == .select || key == .enter || key == .numpadEnter) {
      if (event is KeyDownEvent) {
        Navigator.pop(context, (
          ms: end ? current.range!.segment.$2 : current.start,
          index: index,
        ));
      }
      return .handled;
    }
    if (key == .arrowDown || key == .arrowUp) {
      if (event is KeyDownEvent) Navigator.pop(context);
      return .handled;
    }
    return .ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget card(int i) {
      if (i < 0 || i >= widget.items.length) return const SizedBox.shrink();
      final item = widget.items[i];
      final selected = i == index;
      final range = item.range;
      final stamp = range == null
          ? time(item.start)
          : '${time(item.start)} – ${time(range.segment.$2)}';
      return DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: selected ? Border.all(color: colors.primary, width: 2) : null,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Text(
                '${item.source}   $stamp',
                maxLines: 1,
                overflow: .ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
              Flexible(
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (selected)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      for (final action
                          in range == null ? ['跳转'] : ['从这里看', '跳过这段'])
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (action == '跳过这段') == end
                                ? colors.primary
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            playerLabel(action),
                            style: TextStyle(
                              fontSize: 13,
                              color: (action == '跳过这段') == end
                                  ? colors.onPrimary
                                  : colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
            child: SizedBox(
              height: 118,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  for (var i = index - 1; i <= index + 1; i++)
                    Expanded(flex: i == index ? 4 : 3, child: card(i)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TvSkipHint extends StatefulWidget {
  const TvSkipHint({
    super.key,
    required this.title,
    required this.state,
    required this.redo,
  });
  final String title;
  final TvSkipState state;
  final bool Function() redo;

  @override
  State<TvSkipHint> createState() => _TvSkipHintState();
}

class _TvSkipHintState extends State<TvSkipHint> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    if (widget.state == TvSkipState.skipped ||
        event is! KeyDownEvent ||
        (key != .enter && key != .select && key != .numpadEnter)) {
      return .ignored;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent || route.willHandlePopInternally) {
      return .ignored;
    }
    return widget.redo() ? .handled : .ignored;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TvNotice(switch (widget.state) {
      .manual => trUi(
        '${widget.title} · 按确定跳过',
        '${widget.title} · OK to skip',
      ),
      .undone => trUi('已取消跳过 · 按确定重新跳过', 'Skip undone · OK to skip again'),
      .skipped => trUi(
        '已跳过${widget.title} · 按返回取消',
        'Skipped ${widget.title} · Back to undo',
      ),
    }),
  );
}
