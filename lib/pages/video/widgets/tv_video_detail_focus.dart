import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvVideoDetailFocus extends StatefulWidget {
  const TvVideoDetailFocus({
    super.key,
    required this.fullScreen,
    this.ended = false,
    required this.onMenu,
    required this.child,
  });

  final bool fullScreen;
  final bool ended;
  final ValueChanged<VoidCallback?> onMenu;
  final Widget child;

  static Widget sidebarMenuItem({
    required bool fullScreen,
    required VoidCallback onTap,
  }) => ListTile(
    dense: true,
    autofocus: true,
    leading: const Icon(Icons.view_sidebar_outlined),
    title: Text(
      fullScreen ? trUi('侧边栏', 'Show sidebar') : trUi('收起侧边栏', 'Hide sidebar'),
    ),
    onTap: onTap,
  );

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
    if (widget.fullScreen == oldWidget.fullScreen &&
        (!widget.fullScreen || widget.ended == oldWidget.ended)) {
      return;
    }
    if (widget.fullScreen && !oldWidget.fullScreen && _page.hasFocus) {
      _lastDetail = primaryFocus;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (widget.fullScreen) {
        _surface?.requestFocus();
      } else if (_lastDetail?.context != null && _lastDetail!.canRequestFocus) {
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(_lastDetail!);
      } else {
        _page.traversalDescendants
            .where((node) => node is! FocusScopeNode)
            .firstOrNull
            ?.requestFocus();
      }
    });
  }

  FocusNode? get _surface => _page.descendants
      .where(
        (node) =>
            node.canRequestFocus && node.context?.widget is TvPlaybackSurface,
      )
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
    if (!_page.hasFocus ||
        ModalRoute.isCurrentOf(context) != true ||
        primaryFocus?.context
                ?.findAncestorWidgetOfExactType<ReplyItemGrpc>()
                ?.tvDetail ==
            true) {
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
    this.onEnterFullScreen,
    required this.controller,
    required this.tabs,
    required this.children,
  });

  final TabController controller;
  final VoidCallback? onEnterFullScreen;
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
    final page = context.findAncestorStateOfType<_TvVideoDetailFocusState>();
    if (page != null && page.widget.fullScreen) {
      page._lastDetail = _buttons[index];
      widget.controller.index = index;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final button = _buttons.elementAtOrNull(index);
      if (button != null && button.canRequestFocus) {
        widget.controller.index = index;
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(button);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _isReply(FocusNode node) =>
      node.context
          ?.findAncestorWidgetOfExactType<ReplyItemGrpc>()
          ?.actionsInMenu ==
      true;

  Iterable<FocusNode> get _items => _content.traversalDescendants.where((node) {
    if (node is FocusScopeNode) return false;
    final box = node.context?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty;
  });

  void _enterContent() {
    final viewport = _content.rect;
    FocusNode? first;
    FocusNode? reply;
    for (final node in _items) {
      final rect = node.rect;
      if (!rect.isFinite || !rect.overlaps(viewport)) continue;
      first ??= node;
      if (_isReply(node) && (reply == null || rect.top < reply.rect.top)) {
        reply = node;
      }
    }
    if (reply != null) {
      reply.requestFocus();
    } else if (first != null) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(first);
    }
  }

  void _moveReply(FocusNode current, {required bool down}) {
    final viewport = _content.rect;
    final origin = current.rect;
    final position = Scrollable.of(
      current.context!,
      axis: Axis.vertical,
    ).position;
    final remaining = down
        ? origin.bottom - viewport.bottom
        : viewport.top - origin.top;
    if (origin.height > viewport.height && remaining > 0.5) {
      final step = remaining.clamp(0.0, viewport.height * 0.85);
      final offset = position.pixels + (down ? step : -step);
      position.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      return;
    }

    FocusNode? next;
    var distance = double.infinity;
    for (final node in _items) {
      if (node == current || !_isReply(node)) continue;
      final rect = node.rect;
      if (!rect.isFinite || rect.isEmpty) continue;
      final delta = (rect.top - origin.top) * (down ? 1 : -1);
      if (delta > 0 && delta < distance) {
        next = node;
        distance = delta;
      }
    }
    if (next == null) return;
    next.requestFocus();
    final alignmentPolicy = down
        ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
        : ScrollPositionAlignmentPolicy.keepVisibleAtStart;
    position.ensureVisible(
      next.context!.findRenderObject()!,
      alignment: down ? 0 : 1,
      alignmentPolicy: next.rect.height > viewport.height
          ? .explicit
          : alignmentPolicy,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final index = widget.controller.index;
    if (_content.hasFocus) {
      final current = primaryFocus;
      if (current != null && _isReply(current)) {
        if (key == .arrowUp || key == .arrowDown) {
          if (event is! KeyUpEvent) {
            _moveReply(current, down: key == .arrowDown);
          }
          return .handled;
        }
        if (key == .arrowLeft || key == .arrowRight) {
          if (key == .arrowLeft && event is KeyDownEvent) focusTab(index);
          return .handled;
        }
      }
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
        } else {
          widget.onEnterFullScreen?.call();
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
