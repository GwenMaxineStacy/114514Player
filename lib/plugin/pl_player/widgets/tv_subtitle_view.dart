import 'package:PiliPlus/pages/video/controller.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart' show Obx;

class TvSubtitleView extends StatefulWidget {
  const TvSubtitleView({
    super.key,
    required this.controller,
    this.primaryText = '',
  });

  final VideoDetailController controller;
  final String primaryText;

  @override
  State<TvSubtitleView> createState() => _TvSubtitleViewState();
}

class _TvSubtitleViewState extends State<TvSubtitleView> {
  EdgeInsets? _dragPadding;

  @override
  Widget build(BuildContext context) => Obx(() {
    final player = widget.controller.plPlayerController;
    final text = TvSubtitleTimeline.combine(
      widget.primaryText,
      widget.controller.tvSubtitleText.value,
    );
    final config = player.subtitleConfig.value;
    if (text.isEmpty) return const SizedBox.shrink();

    Widget label(TextStyle style) => Text(
      text,
      style: style,
      textAlign: TextAlign.center,
      textScaler: TextScaler.noScaling,
    );

    Widget child = label(config.style);
    if (config.strokeStyle case final stroke?) {
      child = Stack(clipBehavior: Clip.none, children: [label(stroke), child]);
    }
    if (player.enableDragSubtitle) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (details) {
          final padding = _dragPadding ?? config.padding;
          setState(() {
            _dragPadding = padding.copyWith(
              bottom: (padding.bottom - details.delta.dy).clamp(0.0, 200.0),
            );
          });
        },
        onVerticalDragCancel: () => setState(() => _dragPadding = null),
        onVerticalDragEnd: (_) {
          if (_dragPadding case final padding?) {
            setState(() => _dragPadding = null);
            player.onUpdatePadding(padding);
          }
        },
        child: child,
      );
    }
    return Padding(
      padding: _dragPadding ?? config.padding,
      child: Align(alignment: Alignment.bottomCenter, child: child),
    );
  });
}
