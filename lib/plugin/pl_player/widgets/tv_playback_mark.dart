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
      ..strokeWidth = dots == null ? 5.5 : 4;
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTRB(2, 10, 53, 48),
      const Radius.circular(10),
    );
    if (dots == null) {
      final shape = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(body)
        ..moveTo(20, 22)
        ..quadraticBezierTo(20, 17, 25, 20)
        ..lineTo(36, 26)
        ..quadraticBezierTo(41, 29, 36, 32)
        ..lineTo(25, 38)
        ..quadraticBezierTo(20, 41, 20, 36)
        ..close();
      canvas.drawPath(shape, paint);
    } else {
      canvas.drawRRect(body, Paint()..color = const Color(0xFF414244));
      paint.style = PaintingStyle.stroke;
      canvas.drawRRect(body, paint);
    }
    canvas
      ..drawLine(const Offset(17, 3), const Offset(24, 10), paint)
      ..drawLine(const Offset(38, 3), const Offset(31, 10), paint);
    if (dots case final animation?) {
      paint.style = PaintingStyle.fill;
      for (var i = 0; i < 3; i++) {
        final phase = (animation.value - i / 3) % 1;
        paint.color = Colors.white.withValues(alpha: 1 - .85 * phase);
        canvas.drawCircle(Offset(16.5 + i * 11, 29), 3.5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.dots != dots;
}
