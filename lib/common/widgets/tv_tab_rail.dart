import 'package:flutter/services.dart' show KeyEvent, KeyUpEvent;
import 'package:material_ui/material_ui.dart';

// Kept-alive pages still have focus nodes and layout coordinates. Focusing
// one of them can scroll the enclosing TabBarView back to that page.
Widget tvTabContent(TabController controller, int index, Widget child) =>
    ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, child) => ExcludeFocus(
        excluding: controller.index != index,
        child: child!,
      ),
    );

ButtonStyle tvRailButtonStyle(
  BuildContext context, {
  required bool selected,
  double height = 46,
}) {
  final colors = ColorScheme.of(context);
  return TextButton.styleFrom(
    minimumSize: Size(60, height),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
    shape: const RoundedRectangleBorder(borderRadius: .all(.circular(10))),
    textStyle: TextStyle(fontSize: 15, fontWeight: selected ? .w700 : .w500),
    tapTargetSize: .shrinkWrap,
    animationDuration: Duration.zero,
    splashFactory: NoSplash.splashFactory,
  ).copyWith(
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) return colors.onPrimary;
      return selected ? colors.onSecondaryContainer : colors.onSurfaceVariant;
    }),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) return colors.primary;
      return selected ? colors.secondaryContainer : Colors.transparent;
    }),
  );
}

class TvRailColumn extends StatelessWidget {
  const TvRailColumn({
    super.key,
    required this.child,
    this.tabs = false,
    this.grid = false,
  });

  final Widget child;
  final bool tabs;
  final bool grid;

  static FocusNode? _rail(FocusNode? node) => node?.ancestors
      .where((parent) => parent.context?.widget is _ColumnFocus)
      .firstOrNull;

  static FocusNode? firstVisible(FocusNode rail) {
    final viewport = rail.rect;
    FocusNode? first;
    FocusNode? partial;
    for (final candidate in rail.traversalDescendants) {
      if (candidate is FocusScopeNode) continue;
      final box = candidate.context?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final rect = candidate.rect;
      if (!rect.isFinite || rect.isEmpty || !viewport.overlaps(rect)) continue;
      if (!viewport.contains(rect.center)) {
        partial ??= candidate;
        continue;
      }
      if (first == null ||
          rect.top < first.rect.top ||
          (rect.top == first.rect.top && rect.left < first.rect.left)) {
        first = candidate;
      }
    }
    return first ?? partial;
  }

  static FocusNode? selectedTab(FocusNode rail) {
    for (final candidate in rail.traversalDescendants) {
      if (candidate is FocusScopeNode) continue;
      var selected = false;
      candidate.context?.visitAncestorElements((element) {
        if (element == rail.context) return false;
        final widget = element.widget;
        selected = widget is Semantics && widget.properties.selected == true;
        return !selected;
      });
      if (selected) return candidate;
    }
    return null;
  }

  // The default traversal callback scrolls every enclosing viewport,
  // including the horizontal home pager that contains the ranking rail.
  static void _focusTab(FocusNode node, ScrollPositionAlignmentPolicy policy) {
    node.requestFocus();
    final context = node.context!;
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    scrollable?.position.ensureVisible(
      context.findRenderObject()!,
      alignmentPolicy: policy,
    );
  }

  static KeyEventResult _horizontal(
    FocusNode column,
    FocusNode current,
    bool right,
  ) {
    final origin = current.rect;
    final bounds = column.rect;
    final source = column.context!.widget as _ColumnFocus;
    if (!source.grid && !source.tabs) return .ignored;
    FocusNode? next;
    var distance = double.infinity;
    for (final node in current.nearestScope!.traversalDescendants) {
      if (node is FocusScopeNode || node == current) continue;
      final rect = node.rect;
      if (!rect.isFinite || rect.isEmpty) continue;
      final delta = (rect.center.dx - origin.center.dx) * (right ? 1 : -1);
      if (delta <= 0 || delta >= distance) continue;
      if (bounds.overlaps(rect)) {
        if (source.tabs || !bounds.contains(rect.center)) continue;
        if (rect.top >= origin.bottom || rect.bottom <= origin.top) continue;
      } else if (right ? rect.left < bounds.right : rect.right > bounds.left) {
        continue;
      }
      next = node;
      distance = delta;
    }
    if (next == null) return source.grid && right ? .handled : .ignored;
    final target = _rail(next);
    if (target != null && target != column) {
      if ((target.context!.widget as _ColumnFocus).tabs) {
        final tab = selectedTab(target) ?? firstVisible(target) ?? next;
        _focusTab(
          tab,
          tab.rect.top < target.rect.top
              ? .keepVisibleAtStart
              : .keepVisibleAtEnd,
        );
        return .handled;
      } else if (source.tabs) {
        (firstVisible(target) ?? next).requestFocus();
        return .handled;
      } else {
        return .ignored;
      }
    }
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(next);
    return .handled;
  }

  static KeyEventResult _move(FocusNode column, KeyEvent event) {
    final key = event.logicalKey;
    final horizontal = key == .arrowLeft || key == .arrowRight;
    if (!horizontal && key != .arrowUp && key != .arrowDown) return .ignored;
    final current = primaryFocus;
    if (current == null || event is KeyUpEvent) return .handled;
    if (horizontal) return _horizontal(column, current, key == .arrowRight);
    final down = key == .arrowDown;
    final origin = current.rect;
    var distance = double.infinity;
    FocusNode? next;
    for (final node in column.traversalDescendants) {
      if (node is FocusScopeNode || node == current) continue;
      final rect = node.rect;
      if (!rect.isFinite || rect.isEmpty) continue;
      if (rect.right <= origin.left || rect.left >= origin.right) continue;
      final delta = (rect.center.dy - origin.center.dy) * (down ? 1 : -1);
      if (delta > 0 && delta < distance) {
        distance = delta;
        next = node;
      }
    }
    if (next != null && (column.context!.widget as _ColumnFocus).tabs) {
      _focusTab(next, down ? .keepVisibleAtEnd : .keepVisibleAtStart);
    } else if (next != null) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
        next,
        alignmentPolicy: down ? .keepVisibleAtEnd : .keepVisibleAtStart,
      );
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) =>
      _ColumnFocus(tabs: tabs, grid: grid, child: child);
}

class _ColumnFocus extends Focus {
  const _ColumnFocus({
    required this.tabs,
    required this.grid,
    required super.child,
  }) : super(canRequestFocus: false, onKeyEvent: TvRailColumn._move);

  final bool tabs;
  final bool grid;
}

class TvTabRail extends StatelessWidget {
  const TvTabRail({
    super.key,
    required this.controller,
    required this.labels,
    required this.onReselect,
    this.actions = const [],
  });

  final TabController controller;
  final List<String> labels;
  final VoidCallback onReselect;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return TvRailColumn(
      tabs: true,
      child: SizedBox(
        width: 76,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, label) in labels.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Semantics(
                      selected: index == controller.index,
                      child: TextButton(
                        style: tvRailButtonStyle(
                          context,
                          selected: index == controller.index,
                        ),
                        onPressed: () {
                          if (controller.index == index) {
                            onReselect();
                          } else {
                            controller.animateTo(index);
                          }
                        },
                        child: Text(label, textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                if (actions.isNotEmpty) ...[
                  const Divider(height: 20, indent: 10, endIndent: 10),
                  ...actions,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
