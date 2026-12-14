import 'package:flutter/material.dart';

class TvPlaybackMark extends StatefulWidget {
  const TvPlaybackMark.loading({super.key}) : loading = true;
  const TvPlaybackMark.paused({super.key}) : loading = false;

  final bool loading;

  @override
  State<TvPlaybackMark> createState() => _TvPlaybackMarkState();
}

class _TvPlaybackMarkState extends State<TvPlaybackMark>
    with SingleTickerProviderStateMixin {
  late final _dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void dispose() {
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading && !_dots.isAnimating) _dots.repeat();
    if (!widget.loading) _dots.stop();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: widget.loading ? const Size(88, 80) : const Size(55, 50),
          painter: _MarkPainter(widget.loading ? _dots : null),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.dots) : super(repaint: dots);
  final Animation<double>? dots;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 55, size.height / 50);
    final paint = Paint()
      ..color = dots == null ? Colors.white.withValues(alpha: .8) : Colors.white
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.5;
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTRB(2, 10, 53, 48),
      const Radius.circular(10),
    );
    canvas
      ..drawRRect(body, paint)
      ..drawLine(const Offset(17, 3), const Offset(24, 10), paint)
      ..drawLine(const Offset(38, 3), const Offset(31, 10), paint);
    if (dots case final animation?) {
      for (var i = 0; i < 3; i++) {
        final phase = (animation.value - i / 3) % 1;
        paint.color = Colors.white.withValues(alpha: 1 - .85 * phase);
        final x = 17.5 + i * 10;
        final height = 2 + 6 * (1 - (phase * 2 - 1).abs());
        canvas.drawLine(Offset(x, 29 - height), Offset(x, 29 + height), paint);
      }
    } else {
      canvas
        ..drawLine(const Offset(22, 21), const Offset(22, 37), paint)
        ..drawLine(const Offset(33, 21), const Offset(33, 37), paint);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.dots != dots;
}
