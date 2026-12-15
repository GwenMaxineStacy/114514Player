import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/models_new/sub/sub/list.dart';
import 'package:PiliPlus/pages/mine/widgets/mine_cover.dart';
import 'package:PiliPlus/pages/subscription/widgets/item.dart' show onPushSub;
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:material_ui/material_ui.dart';

class MineSubItem extends StatelessWidget {
  const MineSubItem({
    super.key,
    required this.item,
    required this.onPop,
  });

  final SubItemModel item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    final heroTag = Utils.makeHeroTag(item.id);
    final label = item.type2Label;
    return GestureDetector(
      onTap: () => onPushSub(label, heroTag, item)?.whenComplete(onPop),
      behavior: .opaque,
      child: MineCard(
        title: item.title,
        cover: Stack(
          clipBehavior: .none,
          children: [
            Hero(
              tag: heroTag,
              child: MineCover(src: item.cover),
            ),
            PBadge(
              right: 6,
              top: 6,
              text: trUi(label, switch (item.type) {
                11 => 'Favorites folder',
                21 => 'Collection',
                _ => 'Other (${item.type})',
              }),
            ),
          ],
        ),
      ),
    ).withRemoteFocus();
  }
}
