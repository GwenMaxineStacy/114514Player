import 'package:PiliPlus/common/widgets/tv_focus.dart' show TvContextMenu;
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/widgets.dart';

extension TvCoverMenu on Widget {
  Widget withTvCoverMenu(
    String? cover,
    VoidCallback openMenu, {
    bool canWatchLater = false,
  }) {
    if (!isTelevision || (!canWatchLater && cover?.trim().isNotEmpty != true)) {
      return this;
    }
    return TvContextMenu(openMenu: openMenu, child: this);
  }
}
