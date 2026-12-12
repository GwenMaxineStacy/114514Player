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
                    '放大',
                    Icons.zoom_in,
                    () => onZoom(1.25),
                    autofocus: true,
                  ),
                  action('缩小', Icons.zoom_out, () => onZoom(1 / 1.25)),
                  action(
                    '向左查看',
                    Icons.arrow_back,
                    () => onPan(const Offset(-1, 0)),
                  ),
                  action(
                    '向右查看',
                    Icons.arrow_forward,
                    () => onPan(const Offset(1, 0)),
                  ),
                  action(
                    '向上查看',
                    Icons.arrow_upward,
                    () => onPan(const Offset(0, -1)),
                  ),
                  action(
                    '向下查看',
                    Icons.arrow_downward,
                    () => onPan(const Offset(0, 1)),
                  ),
                  action('还原画面', Icons.fit_screen, onReset),
                  action('完成', Icons.done, () => Navigator.of(context).pop()),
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
                tooltip: '画面缩放与平移',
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
