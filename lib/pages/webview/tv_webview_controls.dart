import 'package:PiliPlus/utils/tv.dart' show enableTvPointer;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

class TvWebviewControls extends StatefulWidget {
  const TvWebviewControls({super.key, this.controller, this.hasAppBar = false});

  final InAppWebViewController? Function()? controller;
  final bool hasAppBar;

  @override
  State<TvWebviewControls> createState() => _TvWebviewControlsState();
}

class _TvWebviewControlsState extends State<TvWebviewControls> {
  final _focus = FocusNode();
  bool _goingBack = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _page(bool up, bool repeat) async {
    final controller = widget.controller!();
    if (controller == null) return;
    final moved = up
        ? await controller.pageUp(top: false)
        : await controller.pageDown(bottom: false);
    if (mounted && up && !moved && !repeat && widget.hasAppBar && _focus.hasPrimaryFocus) {
      _focus.focusInDirection(TraversalDirection.up);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .select || key == .enter || key == .numpadEnter) {
      if (event is KeyDownEvent) enableTvPointer();
      return .handled;
    }
    if (widget.controller == null || (key != .arrowUp && key != .arrowDown)) {
      return .ignored;
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _page(key == .arrowUp, event is KeyRepeatEvent);
    }
    return .handled;
  }

  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop || _goingBack) return;
    _goingBack = true;
    try {
      final controller = widget.controller!();
      final hasHistory = await controller?.canGoBack() ?? false;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (hasHistory) {
        await controller!.goBack();
      } else {
        Navigator.of(context).pop(result);
      }
    } finally {
      _goingBack = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controls = Material(
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: _handleKey,
            child: TextButton.icon(
              focusNode: _focus,
              autofocus: widget.controller == null,
              onPressed: enableTvPointer,
              icon: const Icon(Icons.ads_click),
              label: Text(
                widget.controller == null ? '网页指针（点击或拖动）' : '↑↓ 翻页　确定键打开指针',
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.controller == null ||
        (!widget.hasAppBar && ModalRoute.of(context) is! PopupRoute)) {
      return controls;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPop,
      child: controls,
    );
  }
}
