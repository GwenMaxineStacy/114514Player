import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:material_ui/material_ui.dart';

extension MemberCardMenu on InkWell {
  Widget withMemberMenu() => withMemberContextMenu(this, onLongPress);
}

Widget withMemberContextMenu(Widget child, VoidCallback? onMenu) {
  if (!isTelevision || onMenu == null) return child;
  return TvContextMenu(openMenu: onMenu, child: child);
}
