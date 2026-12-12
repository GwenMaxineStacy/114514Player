import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent;
import 'package:material_ui/material_ui.dart';

extension TvSettingsEditor on Widget {
  Widget withTvEditing({FocusNode? clearButton}) {
    if (!isTelevision) return this;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return .ignored;
        }
        final field = primaryFocus;
        final editor = field?.context
            ?.findAncestorStateOfType<EditableTextState>();
        if (field == null || editor == null) return .ignored;
        final value = editor.widget.controller.value;
        if (!value.composing.isCollapsed) return .ignored;
        final key = event.logicalKey;
        if (key == .arrowDown) {
          if (field.focusInDirection(.down)) return .handled;
          if (clearButton == null) return .ignored;
          clearButton.requestFocus();
          return .handled;
        }
        if (key == .arrowRight &&
            clearButton != null &&
            value.selection.isCollapsed &&
            (value.text.isEmpty || value.selection.end == value.text.length)) {
          clearButton.requestFocus();
          return .handled;
        }
        if (key == .select || key == .enter || key == .numpadEnter) {
          if (event is KeyDownEvent) editor.requestKeyboard();
          return .handled;
        }
        return .ignored;
      },
      child: this,
    );
  }
}

class TvSettingsReader extends StatefulWidget {
  const TvSettingsReader({super.key, required this.child});

  final Widget child;

  @override
  State<TvSettingsReader> createState() => _TvSettingsReaderState();
}

class _TvSettingsReaderState extends State<TvSettingsReader> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      descendantsAreFocusable: false,
      onKeyEvent: (_, event) {
        final key = event.logicalKey;
        if (key != .arrowUp && key != .arrowDown) return .ignored;
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return .ignored;
        }
        final position = _controller.position;
        final down = key == .arrowDown;
        if ((down ? position.extentAfter : position.extentBefore) == 0) {
          return .ignored;
        }
        final step = position.viewportDimension * (down ? 0.75 : -0.75);
        position.jumpTo(
          (position.pixels + step).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
        return .handled;
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: SingleChildScrollView(
          controller: _controller,
          child: widget.child,
        ),
      ),
    );
  }
}
