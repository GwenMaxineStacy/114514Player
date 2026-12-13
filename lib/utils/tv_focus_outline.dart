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
  Iterable<FocusNode>? _checkedScope;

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
    if (key == .select || key == .enter || key == .numpadEnter) {
      if (key != .select && editor.widget.maxLines != 1) return .ignored;
      if (event is KeyDownEvent) editor.requestKeyboard();
      return .handled;
    }
    if (event is KeyUpEvent) return .ignored;
    if (editor.widget.maxLines != 1) {
      final value = editor.widget.controller.value;
      if (!value.selection.isValid || !value.selection.isCollapsed) {
        return .ignored;
      }
      final line = editor.renderEditable.getLineAtOffset(
        value.selection.extent,
      );
      if (key == .arrowUp ? line.start > 0 : line.end < value.text.length) {
        return .ignored;
      }
    }
    return field.focusInDirection(key == .arrowDown ? .down : .up)
        ? .handled
        : .ignored;
  }

  bool _ready(BuildContext? target) {
    if (target == null || !target.mounted) return false;
    final route = ModalRoute.of(target);
    return route == null ||
        (route.isCurrent &&
            (route.animation?.isCompleted ?? true) &&
            (route.secondaryAnimation?.isDismissed ?? true));
  }

  void _afterLayout(Duration _) {
    if (!mounted) return;
    final focus = FocusManager.instance.primaryFocus;
    final ready = _ready(focus?.context);
    final target = ready ? focus?.context?.findRenderObject() : null;
    final surface = context.findRenderObject();
    if (ready &&
        focus is FocusScopeNode &&
        surface is RenderBox &&
        surface.hasSize) {
      if (!identical(_checkedScope, focus.descendants)) {
        _checkedScope = focus.descendants;
        _focusVisibleControl(focus, surface);
      }
    } else {
      _checkedScope = null;
    }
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

  void _focusVisibleControl(FocusScopeNode scope, RenderBox surface) {
    FocusNode? fallback;
    for (final node in scope.traversalDescendants) {
      final target = node.context;
      if (node is FocusScopeNode || target == null || !target.mounted) continue;
      if (ModalRoute.of(target) == null || !_ready(target)) continue;
      final box = target.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final bounds = MatrixUtils.transformRect(
        box.getTransformTo(surface),
        box.paintBounds,
      );
      if (!bounds.isFinite ||
          bounds.isEmpty ||
          !(Offset.zero & surface.size).contains(bounds.center))
        continue;
      if (target.findAncestorWidgetOfExactType<EditableText>() != null)
        continue;
      fallback ??= node;
      if (target.findAncestorWidgetOfExactType<SliverGrid>() != null ||
          target.findAncestorWidgetOfExactType<SliverList>() != null) {
        fallback = node;
        break;
      }
    }
    fallback?.requestFocus();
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
      const Radius.circular(9),
    );
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawRRect(
        outline,
        paint
          ..color = const Color(0xCC121212)
          ..strokeWidth = 4.5,
      )
      ..drawRRect(
        outline,
        paint
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = 2.5,
      );
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) => oldDelegate.bounds != bounds;
}
