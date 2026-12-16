import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:material_ui/material_ui.dart';

class TvSearchControls extends StatelessWidget {
  const TvSearchControls({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TextButtonTheme(
    data: TextButtonThemeData(
      style: tvRailButtonStyle(context, selected: false, height: 40),
    ),
    child: child,
  );
}

class TvSearchInput extends StatefulWidget {
  const TvSearchInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSearch,
    this.hint,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onSearch;
  final String? hint;

  @override
  State<TvSearchInput> createState() => _TvSearchInputState();
}

class _TvSearchInputState extends State<TvSearchInput> {
  final _editor = FocusNode();
  bool _editing = false;

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  void _finish({bool restoreFocus = true}) {
    if (!_editing) return;
    setState(() => _editing = false);
    if (restoreFocus) widget.focusNode.requestFocus();
  }

  KeyEventResult _handleBack(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .escape && key != .goBack && key != .browserBack) {
      return .ignored;
    }
    if (event is KeyDownEvent) _finish();
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) {
      return ValueListenableBuilder(
        valueListenable: widget.controller,
        builder: (_, value, _) => TvSearchQuery(
          focusNode: widget.focusNode,
          text: value.text,
          hint: widget.hint,
          onPressed: () {
            setState(() => _editing = true);
            _editor.requestFocus();
          },
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: _handleBack,
        onFocusChange: (focused) {
          if (!focused && mounted) _finish(restoreFocus: false);
        },
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            // Handle caret movement before the TV rail sees left/right.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: DefaultTextEditingShortcuts(
                child: TextField(
                  focusNode: _editor,
                  controller: widget.controller,
                  textInputAction: TextInputAction.search,
                  onChanged: widget.onChanged,
                  // Let _finish restore focus instead of unfocusing the rail.
                  onEditingComplete: widget.controller.clearComposing,
                  onSubmitted: (_) {
                    _finish();
                    widget.onSearch();
                  },
                  decoration: InputDecoration(
                    labelText: trUi('编辑关键词', 'Edit keywords'),
                    floatingLabelBehavior: .always,
                    hintText: widget.hint ?? trUi('输入关键词', 'Enter keywords'),
                    border: const OutlineInputBorder(
                      borderRadius: .all(.circular(10)),
                    ),
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: _finish,
              child: Text(trUi('完成输入', 'Done')),
            ),
          ],
        ),
      ),
    );
  }
}

class TvSearchQuery extends StatelessWidget {
  const TvSearchQuery({
    super.key,
    required this.text,
    required this.onPressed,
    this.focusNode,
    this.hint,
  });

  final String text;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: OutlinedButton(
        autofocus: focusNode != null,
        focusNode: focusNode,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surfaceContainerHigh,
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.outlineVariant),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(10)),
          ),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        ),
        child: Row(
          children: [
            Icon(Icons.search, color: colors.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text.isEmpty ? hint ?? trUi('输入关键词', 'Enter keywords') : text,
                maxLines: 2,
                overflow: .ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: .w600,
                  color: text.isEmpty
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
