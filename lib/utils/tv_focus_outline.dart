import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A playback surface handles remote commands even while its controls are hidden.
/// Only its descendant buttons should draw a focus indicator.
class TvPlaybackSurface extends Focus {
  const TvPlaybackSurface({
    super.key,
    required super.onKeyEvent,
    required super.child,
  }) : super(autofocus: true);
}

/// Keeps the current control visible even on pages with a transparent focus
/// colour. Observe completed layout so the outline follows scrolling and tabs.
class TvFocusOutline extends StatefulWidget {
  const TvFocusOutline({super.key, required this.child});

  final Widget child;

  @override
  State<TvFocusOutline> createState() => _TvFocusOutlineState();
}

class _TvFocusOutlineState extends State<TvFocusOutline> {
  final _bounds = ValueNotifier<Rect?>(null);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handleEditor);
    WidgetsBinding.instance.addPostFrameCallback(_afterLayout);
  }

  KeyEventResult _handleEditor(KeyEvent event) {
    final key = event.logicalKey;
    if (key != .select &&
        key != .enter &&
        key != .numpadEnter &&
        key != .arrowDown &&
        key != .arrowUp) {
      return .ignored;
    }
    final field = primaryFocus;
    final editor = field?.context?.findAncestorStateOfType<EditableTextState>();
    if (field == null ||
        editor == null ||
        editor.widget.readOnly ||
        !editor.widget.controller.value.composing.isCollapsed) {
      return .ignored;
    }
    if (key != .select && editor.widget.maxLines != 1) return .ignored;
    if (key == .select || key == .enter || key == .numpadEnter) {
      if (event is KeyDownEvent) editor.requestKeyboard();
      return .handled;
    }
    if (event is KeyUpEvent) return .ignored;
    return field.focusInDirection(key == .arrowDown ? .down : .up)
        ? .handled
        : .ignored;
  }

  void _afterLayout(Duration _) {
    if (!mounted) return;
    final focus = FocusManager.instance.primaryFocus;
    final target = focus?.context?.findRenderObject();
    final surface = context.findRenderObject();
    Rect? rect;
    if (focus is! FocusScopeNode &&
        focus?.context?.widget is! TvPlaybackSurface &&
        target is RenderBox &&
        target.attached &&
        target.hasSize &&
        surface is RenderBox &&
        surface.hasSize &&
        focus?.context?.widget is! EditableText) {
      final area = Offset.zero & surface.size;
      final bounds = MatrixUtils.transformRect(
        target.getTransformTo(surface),
        target.paintBounds,
      ).intersect(area);
      if (!bounds.isEmpty && bounds.isFinite && bounds != area) rect = bounds;
    }
    _bounds.value = rect;
    // Recheck on the next application frame without scheduling idle frames.
    WidgetsBinding.instance.addPostFrameCallback(_afterLayout);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handleEditor);
    _bounds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    fit: StackFit.expand,
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(painter: _FocusPainter(_bounds)),
        ),
      ),
    ],
  );
}

class _FocusPainter extends CustomPainter {
  _FocusPainter(this.bounds) : super(repaint: bounds);

  final ValueNotifier<Rect?> bounds;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = bounds.value;
    if (rect == null || rect.shortestSide < 5) return;
    final outline = RRect.fromRectAndRadius(
      rect.deflate(2),
      const Radius.circular(6),
    );
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawRRect(
        outline,
        paint
          ..color = const Color(0xCC121212)
          ..strokeWidth = 4,
      )
      ..drawRRect(
        outline,
        paint
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) => oldDelegate.bounds != bounds;
}
