import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:material_ui/material_ui.dart';

Widget? mineBadge(Widget? widget) {
  if (widget is! PBadge) return widget;
  final text = switch (widget.text) {
    '已看完' => trUi('已看完', 'Finished'),
    '已收藏' => trUi('已收藏', 'Saved'),
    '充电专属' => trUi('充电专属', 'Supporters only'),
    '合作' => trUi('合作', 'Collab'),
    '课堂' => trUi('课堂', 'Course'),
    _ => widget.text,
  };
  if (text == widget.text) return widget;
  return PBadge(
    text: text,
    top: widget.top,
    bottom: widget.bottom,
    right: widget.right,
    type: widget.type,
  );
}

class MineCard extends StatelessWidget {
  const MineCard({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
  });

  final Widget cover;
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = subtitle == null ? 2 : 1;
    if (!isTelevision) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          cover,
          const SizedBox(height: 8),
          Text(
            ' $title',
            maxLines: lines,
            overflow: .ellipsis,
            style: const TextStyle(height: 1.42, letterSpacing: 0.3),
          ),
          if (subtitle != null)
            Text(
              ' $subtitle',
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: Style.mdRadius,
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          cover,
          Container(
            constraints: BoxConstraints(
              minHeight: MediaQuery.textScalerOf(context).scale(15) * 2.8 + 14,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  title ?? trUi('无标题', 'Untitled'),
                  maxLines: lines,
                  overflow: .ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: .w500,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 21 / 13,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class MineCover extends StatelessWidget {
  const MineCover({super.key, required this.src});

  final String? src;

  @override
  Widget build(BuildContext context) {
    if (!isTelevision) {
      return NetworkImgLayer(src: src, width: 180, height: 110);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return NetworkImgLayer(src: src, width: width, height: width * 9 / 16);
      },
    );
  }
}
