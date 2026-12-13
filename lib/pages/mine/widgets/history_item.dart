import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart' show onPushHistory;
import 'package:PiliPlus/pages/mine/widgets/mine_cover.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:material_ui/material_ui.dart';

class MineHistoryItem extends StatelessWidget {
  const MineHistoryItem({
    super.key,
    required this.item,
    required this.onPop,
  });

  final HistoryItemModel item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    final hasDuration = item.hasDuration;
    return GestureDetector(
      onTap: () => onPushHistory(item).whenComplete(onPop),
      behavior: .opaque,
      child: MineCard(
        title: item.title,
        cover: Stack(
          clipBehavior: .none,
          children: [
            MineCover(src: item.cover),
            if (hasDuration) ...item.progressIndicator(ColorScheme.of(context)),
            ?item.label,
          ],
        ),
      ),
    ).withRemoteFocus();
  }
}
