import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:material_ui/material_ui.dart';

class TvContextMenu extends StatelessWidget {
  const TvContextMenu({super.key, required this.openMenu, required this.child});

  final VoidCallback openMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: (node, event) {
      final key = event.logicalKey;
      if (key != .contextMenu &&
          key != .tvContentsMenu &&
          key != .tvMediaContext) {
        return .ignored;
      }
      if (event is KeyDownEvent && ModalRoute.isCurrentOf(context) == true) {
        openMenu();
      }
      return .handled;
    },
    child: child,
  );
}

Widget tvMenuAutofocus(Widget child) {
  if (!isTelevision) return child;
  return Builder(
    builder: (context) {
      final item = Focus.of(context, createDependency: false);
      item.enclosingScope?.autofocus(item);
      return child;
    },
  );
}

Widget withTvActivation(Widget child, VoidCallback? onActivate) {
  if (!isTelevision || onActivate == null) return child;
  return Focus(
    onKeyEvent: (node, event) {
      if (!node.hasPrimaryFocus) return .ignored;
      final key = event.logicalKey;
      if (key != .select && key != .enter && key != .numpadEnter) {
        return .ignored;
      }
      if (event is KeyDownEvent) onActivate();
      return .handled;
    },
    child: child,
  );
}

Color? tvFocusColor(BuildContext context) => isTelevision
    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.32)
    : null;
