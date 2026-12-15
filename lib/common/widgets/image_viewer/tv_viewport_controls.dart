import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart';

/// Remote controls shared by the image and video viewports.
class TvViewportControls extends StatelessWidget {
  const TvViewportControls({
    super.key,
    this.visible = true,
    this.top = 68,
    required this.child,
    required this.onZoom,
    required this.onPan,
    required this.onReset,
  });

  final Widget child;
  final bool visible;
  final double top;
  final ValueChanged<double> onZoom;
  final ValueChanged<Offset> onPan;
  final VoidCallback onReset;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) {
        Widget action(
          String label,
          IconData icon,
          VoidCallback callback, {
          bool autofocus = false,
        }) => IconButton(
          tooltip: label,
          autofocus: autofocus,
          onPressed: callback,
          icon: Icon(icon),
        );

        return SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              borderRadius: BorderRadius.circular(12),
              child: Wrap(
                alignment: WrapAlignment.center,
                children: [
                  action(
                    trUi('放大', 'Zoom in'),
                    Icons.zoom_in,
                    () => onZoom(1.25),
                    autofocus: true,
                  ),
                  action(
                    trUi('缩小', 'Zoom out'),
                    Icons.zoom_out,
                    () => onZoom(1 / 1.25),
                  ),
                  action(
                    trUi('向左查看', 'Pan left'),
                    Icons.arrow_back,
                    () => onPan(const Offset(-1, 0)),
                  ),
                  action(
                    trUi('向右查看', 'Pan right'),
                    Icons.arrow_forward,
                    () => onPan(const Offset(1, 0)),
                  ),
                  action(
                    trUi('向上查看', 'Pan up'),
                    Icons.arrow_upward,
                    () => onPan(const Offset(0, -1)),
                  ),
                  action(
                    trUi('向下查看', 'Pan down'),
                    Icons.arrow_downward,
                    () => onPan(const Offset(0, 1)),
                  ),
                  action(trUi('还原画面', 'Reset view'), Icons.fit_screen, onReset),
                  action(
                    trUi('完成', 'Done'),
                    Icons.done,
                    () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (visible)
        Positioned(
          top: top,
          right: 12,
          child: SafeArea(
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: trUi('画面缩放与平移', 'Zoom and pan'),
                color: Colors.white,
                onPressed: () => _open(context),
                icon: const Icon(Icons.zoom_in_map),
              ),
            ),
          ),
        ),
    ],
  );
}
