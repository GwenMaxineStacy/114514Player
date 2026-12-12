import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:material_ui/material_ui.dart';

extension MessageColumn on Widget {
  Widget asMessageColumn() => isTelevision ? TvRailColumn(child: this) : this;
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
  final _back = FocusNode();

  @override
  void dispose() {
    _back.dispose();
    _actions.dispose();
    _content.dispose();
    super.dispose();
  }

  bool _enter(FocusScopeNode column) {
    final nodes = column.traversalDescendants;
    final target =
        column.focusedChild ??
        nodes.where((node) => node != _back).firstOrNull ??
        nodes.firstOrNull;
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
    final content = FocusScope(node: _content, child: widget.body);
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
                        TextButton.icon(
                          focusNode: _back,
                          onPressed: () => Navigator.maybePop(context),
                          icon: const BackButtonIcon(),
                          label: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: .ellipsis,
                          ),
                        ),
                        ...widget.actions,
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
