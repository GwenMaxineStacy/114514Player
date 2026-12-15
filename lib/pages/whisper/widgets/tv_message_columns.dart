import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:material_ui/material_ui.dart';

extension MessageColumn on Widget {
  Widget asMessageColumn() => isTelevision
      ? TvRailColumn(
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: _scrollMessage,
            child: this,
          ),
        )
      : this;
}

KeyEventResult _scrollMessage(FocusNode column, KeyEvent event) {
  final key = event.logicalKey;
  if (event is KeyUpEvent || (key != .arrowUp && key != .arrowDown)) {
    return .ignored;
  }
  final focus = primaryFocus;
  if (focus == null || focus.context == null) return .ignored;
  final scroll = Scrollable.maybeOf(focus.context!, axis: Axis.vertical);
  final box = scroll?.context.findRenderObject();
  if (scroll == null || box is! RenderBox || !box.hasSize) return .ignored;
  final viewport = box.localToGlobal(Offset.zero) & box.size;
  final down = key == .arrowDown;
  final position = scroll.position;
  // A link inside the bubble may own focus. Scroll the whole message.
  for (final node in [focus, ...focus.ancestors]) {
    if (node == column || node is FocusScopeNode) break;
    if (!node.canRequestFocus) continue;
    final rect = node.rect;
    if (rect.height <= viewport.height) continue;
    final remaining = down
        ? rect.bottom - viewport.bottom
        : viewport.top - rect.top;
    if (remaining <= 0.5) continue;
    final step = remaining.clamp(0.0, viewport.height * 0.8);
    final forward = down == (position.axisDirection == AxisDirection.down);
    final target = (position.pixels + (forward ? step : -step)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() <= 0.5) continue;
    position.jumpTo(target);
    return .handled;
  }
  return .ignored;
}

class TvMessageColumns extends StatefulWidget {
  const TvMessageColumns({
    super.key,
    required this.title,
    required this.actions,
    required this.body,
    required this.hasItems,
    this.width = 160,
    this.header,
  });

  final String title;
  final List<Widget> actions;
  final Widget body;
  final bool? hasItems;
  final double width;
  final Widget? header;

  @override
  State<TvMessageColumns> createState() => _TvMessageColumnsState();
}

class _TvMessageColumnsState extends State<TvMessageColumns> {
  final _actions = FocusScopeNode();
  final _content = FocusScopeNode();

  @override
  void dispose() {
    _actions.dispose();
    _content.dispose();
    super.dispose();
  }

  bool _enter(FocusScopeNode column) {
    final nodes = column.traversalDescendants;
    final target = column.focusedChild ?? nodes.firstOrNull;
    if (target == null) return false;
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(target);
    return true;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    final target = key == .arrowLeft ? _actions : _content;
    if (event is! KeyUpEvent && !target.hasFocus) _enter(target);
    return .handled;
  }

  void _restoreFocus(Duration _) {
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    if ((_actions.hasFocus || _content.hasFocus) &&
        primaryFocus is! FocusScopeNode) {
      return;
    }
    if (widget.hasItems == true && _enter(_content)) return;
    if (widget.actions.isEmpty) {
      if (!_enter(_content)) _content.requestFocus();
    } else {
      _enter(_actions);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.isCurrentOf(context) != false && widget.hasItems != null) {
      WidgetsBinding.instance.addPostFrameCallback(_restoreFocus);
    }
    final content = FocusScope(
      node: _content,
      onKeyEvent: _scrollMessage,
      child: widget.body,
    );
    if (widget.actions.isEmpty) {
      return SimpleScaffold(
        body: SafeArea(
          child: TvReadOnlyHeader(
            title: widget.header ?? Text(widget.title),
            body: content,
          ),
        ),
      );
    }
    return SimpleScaffold(
      appBar: null,
      body: SafeArea(
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: _onKey,
          child: Row(
            children: [
              SizedBox(
                width: widget.width,
                child: FocusScope(
                  node: _actions,
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: 4,
                      children: [
                        ...widget.actions,
                        const SizedBox(height: 8),
                        Text(
                          trUi('按菜单键查看更多功能', 'Press Menu for more options'),
                          textAlign: .center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          ),
        ),
      ),
    );
  }
}
