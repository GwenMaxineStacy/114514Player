import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/mine/widgets/mine_cover.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavFolderItem extends StatelessWidget {
  const FavFolderItem({
    super.key,
    required this.item,
    required this.onPop,
  });

  final FavFolderInfo item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heroTag = Utils.makeHeroTag(item.id);
    final cover = Hero(
      tag: heroTag,
      child: MineCover(src: item.cover),
    );
    return GestureDetector(
      onTap: () => Get.toNamed(
        '/favDetail',
        arguments: item,
        parameters: {
          'mediaId': item.id.toString(),
          'heroTag': heroTag,
        },
      )?.whenComplete(onPop),
      behavior: HitTestBehavior.opaque,
      child: MineCard(
        title: item.title,
        subtitle: trUi(
          '共${item.mediaCount}条视频 · ${BiliUtils.isPublicFavText(item.attr)}',
          '${item.mediaCount} ${item.mediaCount == 1 ? 'video' : 'videos'} · ${BiliUtils.isPublicFav(item.attr) ? 'Public' : 'Private'}',
        ),
        cover: isTelevision
            ? cover
            : DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(12)),
                  boxShadow: [
                    BoxShadow(
                      color: theme.colorScheme.onInverseSurface.withValues(
                        alpha: 0.4,
                      ),
                      offset: const Offset(6, -8),
                      blurRadius: 0.0,
                      spreadRadius: 0.0,
                    ),
                  ],
                ),
                child: cover,
              ),
      ),
    ).withRemoteFocus();
  }
}
