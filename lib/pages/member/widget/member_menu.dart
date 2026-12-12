import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/pages/member_video/widgets/video_card_h_member_video.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:material_ui/material_ui.dart';

extension MemberCardMenu on InkWell {
  Widget withMemberMenu() {
    if (!isTelevision) return this;
    return Builder(
      builder: (context) {
        final card = context
            .findAncestorWidgetOfExactType<VideoCardHMemberVideo>();
        if (card == null) return withMemberContextMenu(this, onLongPress);
        final item = card.videoItem;
        return withVideoCardMenu(
          context: context,
          child: this,
          onPreview: item.cover?.isNotEmpty == true ? onLongPress : null,
          actions: VideoPopupMenu(iconSize: 17, videoItem: item).actions,
        );
      },
    );
  }
}

Widget withMemberContextMenu(Widget child, VoidCallback? onMenu) {
  if (!isTelevision || onMenu == null) return child;
  return TvContextMenu(openMenu: onMenu, child: child);
}
