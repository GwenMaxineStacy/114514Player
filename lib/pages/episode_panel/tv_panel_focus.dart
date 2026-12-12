import 'package:PiliPlus/common/widgets/scaffold/bottom_sheet.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent;
import 'package:material_ui/material_ui.dart';

extension TvPanelFocus on Widget {
  Widget withPanelMenu(VoidCallback openMenu) {
    if (!isTelevision) return this;
    return TvContextMenu(openMenu: openMenu, child: this);
  }

  Widget withPanelFocus(BuildContext context) {
    if (!isTelevision) return this;
    final sheet = context.findAncestorWidgetOfExactType<BottomSheet_>();
    return FocusScope(
      onKeyEvent: (node, event) {
        final key = event.logicalKey;
        if (event is KeyRepeatEvent &&
            (key == .select || key == .enter || key == .numpadEnter)) {
          return .handled;
        }
        if (key == .contextMenu ||
            key == .tvContentsMenu ||
            key == .tvMediaContext) {
          return .handled;
        }
        if (key != .goBack && key != .browserBack && key != .escape) {
          return .ignored;
        }
        if (event is KeyDownEvent && ModalRoute.isCurrentOf(context) == true) {
          if (sheet != null) {
            sheet.onClosing();
          } else {
            Navigator.maybePop(context);
          }
        }
        return .handled;
      },
      child: this,
    );
  }
}
