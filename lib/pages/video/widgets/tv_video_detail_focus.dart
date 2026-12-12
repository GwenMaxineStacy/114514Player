import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvVideoDetailFocus extends StatefulWidget {
  const TvVideoDetailFocus({
    super.key,
    required this.fullScreen,
    required this.onMenu,
    required this.child,
  });

  final bool fullScreen;
  final ValueChanged<VoidCallback?> onMenu;
  final Widget child;

  @override
  State<TvVideoDetailFocus> createState() => _TvVideoDetailFocusState();
}

class _TvVideoDetailFocusState extends State<TvVideoDetailFocus> {
  final _page = FocusNode(canRequestFocus: false);
  LogicalKeyboardKey? _pressedKey;
  FocusNode? _lastDetail;

  @override
  void didUpdateWidget(TvVideoDetailFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fullScreen == oldWidget.fullScreen) return;
    if (widget.fullScreen && _page.hasFocus) _lastDetail = primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (widget.fullScreen) {
        _surface?.requestFocus();
      } else if (_lastDetail?.context != null && _lastDetail!.canRequestFocus) {
        _lastDetail!.requestFocus();
      } else {
        _page.traversalDescendants
            .where((node) => node is! FocusScopeNode)
            .firstOrNull
            ?.requestFocus();
      }
    });
  }

  FocusNode? get _surface => _page.descendants
      .where((node) => node.context?.widget is TvPlaybackSurface)
      .firstOrNull;

  void _onFocusChange(bool focused) {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    if (focused) {
      FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    } else {
      _pressedKey = null;
    }
  }

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key != .contextMenu &&
        key != .tvContentsMenu &&
        key != .tvMediaContext) {
      return .ignored;
    }
    if (!_page.hasFocus || ModalRoute.isCurrentOf(context) != true) {
      _pressedKey = null;
      return .ignored;
    }
    if (event is KeyDownEvent && !event.synthesized && _pressedKey == null) {
      _pressedKey = key;
    } else if (event is KeyUpEvent && key == _pressedKey) {
      _pressedKey = null;
      if (!event.synthesized) {
        if (!widget.fullScreen) _lastDetail = primaryFocus;
        final itemMenu = primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TvContextMenu>();
        widget.onMenu(itemMenu?.openMenu);
      }
    }
    return .handled;
  }

  @override
  void dispose() {
    _onFocusChange(false);
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _page,
    canRequestFocus: false,
    onFocusChange: _onFocusChange,
    child: widget.child,
  );
}

class TvVideoDetailTabs extends StatefulWidget {
  const TvVideoDetailTabs({
    super.key,
    required this.controller,
    required this.tabs,
    required this.children,
  });

  final TabController controller;
  final List<Widget> tabs;
  final List<Widget> children;

  static const railWidth = 82.0;

  @override
  State<TvVideoDetailTabs> createState() => TvVideoDetailTabsState();
}

class TvVideoDetailTabsState extends State<TvVideoDetailTabs> {
  final _buttons = <FocusNode>[];
  final _content = FocusScopeNode(directionalTraversalEdgeBehavior: .stop);

  @override
  void initState() {
    super.initState();
    _syncButtons();
  }

  @override
  void didUpdateWidget(TvVideoDetailTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncButtons();
  }

  void _syncButtons() {
    while (_buttons.length < widget.tabs.length) {
      _buttons.add(FocusNode());
    }
    while (_buttons.length > widget.tabs.length) {
      _buttons.removeLast().dispose();
    }
  }

  @override
  void dispose() {
    for (final button in _buttons) {
      button.dispose();
    }
    _content.dispose();
    super.dispose();
  }

  void focusTab(int index) {
    if (index < 0 || index >= _buttons.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final button = _buttons.elementAtOrNull(index);
      if (button != null && button.canRequestFocus) {
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(button);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _enterContent() {
    final target = _content.traversalDescendants
        .where(
          (node) =>
              node is! FocusScopeNode && node.rect.overlaps(_content.rect),
        )
        .firstOrNull;
    if (target != null) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(target);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final index = widget.controller.index;
    if (_content.hasFocus) {
      if (key != .arrowLeft) return .ignored;
      if (event is KeyDownEvent &&
          primaryFocus?.focusInDirection(.left) != true) {
        focusTab(index);
      }
      return .handled;
    }
    if (key == .arrowUp || key == .arrowDown) {
      if (event is! KeyUpEvent) {
        focusTab(index + (key == .arrowDown ? 1 : -1));
      }
      return .handled;
    }
    if (key == .arrowRight || key == .arrowLeft) {
      if (event is KeyDownEvent) {
        if (key == .arrowRight) {
          _enterContent();
        }
      }
      return .handled;
    }
    return .ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: _onKey,
    child: Row(
      crossAxisAlignment: .stretch,
      children: [
        SizedBox(
          width: TvVideoDetailTabs.railWidth,
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => Column(
                crossAxisAlignment: .stretch,
                children: [
                  for (final (index, tab) in widget.tabs.indexed)
                    TextButton(
                      autofocus: index == widget.controller.index,
                      focusNode: _buttons[index],
                      style: TextButton.styleFrom(
                        padding: .zero,
                        backgroundColor: widget.controller.index == index
                            ? ColorScheme.of(context).secondaryContainer
                            : null,
                      ),
                      onFocusChange: (focused) {
                        if (focused) widget.controller.index = index;
                      },
                      onPressed: () {
                        widget.controller.index = index;
                        _enterContent();
                      },
                      child: tab,
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: FocusScope(
            node: _content,
            child: TabBarView(
              controller: widget.controller,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final (index, child) in widget.children.indexed)
                  ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, child) => ExcludeFocus(
                      excluding: index != widget.controller.index,
                      child: child!,
                    ),
                    child: child,
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
