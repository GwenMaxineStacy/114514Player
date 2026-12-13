import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvMineColumns extends StatefulWidget {
  const TvMineColumns({
    super.key,
    required this.account,
    required this.categories,
  }) : _guest = false;

  TvMineColumns.guest({
    super.key,
    required this.account,
    required Widget localActions,
  }) : categories = [localActions],
       _guest = true;

  final Widget account;
  final List<Widget> categories;
  final bool _guest;

  @override
  State<TvMineColumns> createState() => _TvMineColumnsState();
}

class _TvMineColumnsState extends State<TvMineColumns> {
  final _columns = <FocusNode>[];
  final _previous = <FocusNode, FocusNode>{};

  @override
  void initState() {
    super.initState();
    _syncColumns();
  }

  @override
  void didUpdateWidget(TvMineColumns oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncColumns();
  }

  void _syncColumns() {
    final count = widget.categories.length + 1;
    while (_columns.length < count) {
      _columns.add(FocusNode(canRequestFocus: false));
    }
    while (_columns.length > count) {
      final column = _columns.removeLast();
      _previous.remove(column);
      column.dispose();
    }
  }

  @override
  void dispose() {
    for (final column in _columns) {
      column.dispose();
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode column, KeyEvent event) {
    final key = event.logicalKey;
    final current = primaryFocus;
    if (current == null || event is KeyUpEvent) return .ignored;
    final index = _columns.indexOf(column);
    final target = switch (key) {
      LogicalKeyboardKey.arrowLeft => index - 1,
      LogicalKeyboardKey.arrowRight => index + 1,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown => index,
      _ => -1,
    };
    if (target < 0) return .ignored;
    if (target >= _columns.length) return .handled;

    final destination = _columns[target];
    final changingColumn = target != index;
    if (changingColumn) _previous[column] = current;
    final bounds = destination.rect;
    final origin = widget._guest && changingColumn
        ? bounds.top
        : current.rect.center.dy;
    final onHeading =
        index > 0 &&
        Scrollable.maybeOf(current.context!, axis: .vertical) == null;
    if (onHeading && key == .arrowUp) return .handled;
    FocusNode? nearest;
    FocusNode? heading;
    var distance = double.infinity;
    for (final node in destination.traversalDescendants) {
      if (node == current || node is FocusScopeNode) continue;
      final rect = node.rect;
      if (rect.isEmpty || !rect.isFinite) continue;
      final list = Scrollable.maybeOf(node.context!, axis: .vertical);
      final delta = rect.center.dy - origin;
      if (!changingColumn) {
        if (index > 0 && list == null) {
          heading = node;
          continue;
        }
        if (key == .arrowUp ? delta >= 0 : delta <= 0) continue;
      }
      if (changingColumn || onHeading) {
        final top = list == null
            ? bounds.top
            : bounds.bottom - list.position.viewportDimension;
        if (rect.bottom <= top || rect.top >= bounds.bottom) continue;
        if (changingColumn && node == _previous[destination]) {
          nearest = node;
          break;
        }
      }
      if (delta.abs() < distance) {
        distance = delta.abs();
        nearest = node;
      }
    }
    if (key == .arrowUp) nearest ??= heading;
    if (nearest != null) {
      final list = Scrollable.maybeOf(nearest.context!, axis: .vertical);
      if (key == .arrowUp && list != null) {
        final position = list.position;
        // ensureVisible stops at the card edge, leaving the top padding hidden.
        final top = list.context.findRenderObject()! as RenderBox;
        final offset = nearest.rect.top - top.localToGlobal(Offset.zero).dy;
        if (position.pixels + offset <= position.minScrollExtent + 12.5) {
          position.jumpTo(position.minScrollExtent);
          nearest.requestFocus();
          return .handled;
        }
      }
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
        nearest,
        alignmentPolicy: key == .arrowUp || key == .arrowLeft
            ? .keepVisibleAtStart
            : .keepVisibleAtEnd,
      );
    }
    return .handled;
  }

  Widget _column(int index, Widget child, double width) => Focus(
    focusNode: _columns[index],
    canRequestFocus: false,
    onKeyEvent: _onKey,
    child: SizedBox(width: width, child: child),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final accountWidth = widget._guest
          ? width * 0.54
          : math.min(width, (width * 0.23).clamp(168.0, 248.0));
      final gap = widget._guest ? 0.0 : (width * 0.012).clamp(6.0, 16.0);
      final categoryWidth = math.max(
        136.0,
        (width - accountWidth) / math.max(1, widget.categories.length) - gap,
      );
      return Row(
        crossAxisAlignment: .stretch,
        children: [
          TvRailColumn(
            grid: true,
            child: _column(0, widget.account, accountWidth),
          ),
          if (widget.categories.isNotEmpty)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: .horizontal,
                primary: false,
                child: Row(
                  crossAxisAlignment: .stretch,
                  children: [
                    for (final (index, category)
                        in widget.categories.indexed) ...[
                      SizedBox(width: gap),
                      _column(index + 1, category, categoryWidth),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
