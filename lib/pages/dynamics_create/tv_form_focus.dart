import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

PopupMenuItem<T> formMenuItem<T>({
  required T value,
  required T selected,
  required Widget child,
  bool enabled = true,
}) {
  return PopupMenuItem<T>(
    value: value,
    enabled: enabled,
    child: enabled && value == selected ? tvMenuAutofocus(child) : child,
  );
}

extension TvFormFieldTraversal on Widget {
  Widget withTvFieldTraversal() {
    if (!isTelevision) return this;
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
          .up,
          ignoreTextFields: false,
        ),
        SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
          .down,
          ignoreTextFields: false,
        ),
      },
      child: this,
    );
  }
}
