import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:material_ui/material_ui.dart';

Future<T?> showTvPageMenu<T>(
  BuildContext context,
  List<PopupMenuEntry<T>> items,
) => showMenu<T>(
  context: context,
  requestFocus: true,
  position: RelativeRect.fromLTRB(0, 0, MediaQuery.sizeOf(context).width, 0),
  items: items,
);

class TvPageColumns extends StatefulWidget {
  const TvPageColumns({
    super.key,
    required this.width,
    required this.actions,
    required this.body,
  });

  final double width;
  final List<Widget> actions;
  final Widget body;

  @override
  State<TvPageColumns> createState() => _TvPageColumnsState();
}

class _TvPageColumnsState extends State<TvPageColumns> {
  final _rail = FocusScopeNode(traversalEdgeBehavior: .stop);
  final _content = FocusScopeNode();

  @override
  void dispose() {
    _rail.dispose();
    _content.dispose();
    super.dispose();
  }

  Iterable<FocusNode> _targets(FocusScopeNode scope) sync* {
    final bounds = scope.rect;
    for (final node in scope.traversalDescendants) {
      if (node is FocusScopeNode) continue;
      final box = node.context?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final rect = node.rect;
      if (rect.isFinite && !rect.isEmpty && rect.overlaps(bounds)) yield node;
    }
  }

  void _enter(FocusScopeNode scope) {
    if (scope == _rail) {
      final selected = TvRailColumn.selectedTab(scope);
      if (selected != null) {
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(selected);
        return;
      }
      final previous = scope.focusedChild;
      if (previous != null && _targets(scope).contains(previous)) {
        previous.requestFocus();
        return;
      }
    }
    TvRailColumn.firstVisible(scope)?.requestFocus();
  }

  void _moveAcross(bool left) {
    final current = primaryFocus;
    if (current == null || current is FocusScopeNode) {
      _enter(left ? _rail : _content);
      return;
    }
    final origin = current.rect;
    FocusNode? next;
    var distance = double.infinity;
    for (final node in _targets(_content)) {
      final rect = node.rect;
      if (rect.bottom <= origin.top || rect.top >= origin.bottom) continue;
      final delta = (rect.center.dx - origin.center.dx) * (left ? -1 : 1);
      if (delta > 0 && delta < distance) {
        distance = delta;
        next = node;
      }
    }
    if (next != null) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(next);
    } else if (left) {
      _enter(_rail);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    if (event is KeyUpEvent) return .handled;
    if (_rail.hasFocus) {
      if (key == .arrowRight) _enter(_content);
    } else {
      _moveAcross(key == .arrowLeft);
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) => Material(
    child: SafeArea(
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: _handleKey,
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            Container(
              color: ColorScheme.of(context).surfaceContainerLow,
              width: widget.width,
              child: FocusScope(
                node: _rail,
                child: TvRailColumn(
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: widget.actions,
                    ),
                  ),
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              color: ColorScheme.of(context).outlineVariant,
            ),
            Expanded(
              child: FocusScope(
                node: _content,
                child: TvRailColumn(child: widget.body),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class TvPageTabs extends StatelessWidget {
  const TvPageTabs({
    super.key,
    required this.controller,
    required this.labels,
    required this.onReselect,
  });

  final TabController controller;
  final List<String> labels;
  final ValueChanged<int> onReselect;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Column(
      crossAxisAlignment: .stretch,
      children: [
        for (final (index, label) in labels.indexed)
          Semantics(
            selected: controller.index == index,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: TextButton(
                style: tvRailButtonStyle(
                  context,
                  selected: controller.index == index,
                ),
                onPressed: () {
                  if (controller.index == index) {
                    onReselect(index);
                  } else {
                    controller.animateTo(index);
                  }
                },
                child: Text(label, textAlign: .center),
              ),
            ),
          ),
      ],
    ),
  );
}
