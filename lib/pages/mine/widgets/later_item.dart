import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/pages/later/widgets/video_card_h_later.dart'
    show onPushLater;
import 'package:PiliPlus/pages/mine/widgets/mine_cover.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:material_ui/material_ui.dart';

class MineLaterItem extends StatelessWidget {
  const MineLaterItem({
    super.key,
    required this.item,
    required this.onPop,
  });

  final LaterItemModel item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onPushLater(item).whenComplete(onPop),
      behavior: .opaque,
      child: MineCard(
        title: item.title,
        cover: Stack(
          clipBehavior: .none,
          children: [
            MineCover(src: item.pic),
            ?(item.pgcLabel != null &&
                    item.isCharging != true &&
                    item.rights?.isCooperation != 1
                ? item.label
                : mineBadge(item.label)),
            for (final part in item.progressIndicator(ColorScheme.of(context)))
              ?mineBadge(part),
          ],
        ),
      ),
    ).withRemoteFocus();
  }
}
