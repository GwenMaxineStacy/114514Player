import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicItemModel;
import 'package:PiliPlus/pages/dynamics/widgets/author_panel.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:material_ui/material_ui.dart';

class TvDynamicCard extends StatelessWidget {
  const TvDynamicCard({
    super.key,
    required this.item,
    required this.onRemove,
    required this.onBlock,
    required this.onUnfold,
  });

  final DynamicItemModel item;
  final ValueChanged<Object> onRemove;
  final VoidCallback onBlock;
  final VoidCallback onUnfold;

  void _open() {
    final major = item.modules.moduleDynamic?.major;
    if (item.orig == null && major?.pgc?.epid != null) {
      PageUtils.viewPgc(epId: major!.pgc!.epid);
      return;
    }
    final playable = switch (item.type) {
      'DYNAMIC_TYPE_AV' => major?.archive?.bvid != null,
      'DYNAMIC_TYPE_UGC_SEASON' => major?.ugcSeason?.aid != null,
      'DYNAMIC_TYPE_LIVE_RCMD' => major?.liveRcmd?.roomId != null,
      'DYNAMIC_TYPE_LIVE' => major?.live?.id != null,
      _ => false,
    };
    PageUtils.pushDynDetail(item, isPush: item.orig != null || !playable);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final author = item.modules.moduleAuthor;
    final content = item.modules.moduleDynamic;
    final source = item.orig?.modules.moduleDynamic ?? content;
    final major = source?.major;
    final video = major?.archive ?? major?.ugcSeason ?? major?.pgc;
    final picture = major?.opus?.pics?.firstOrNull;
    final cover =
        video?.cover ??
        major?.liveRcmd?.cover ??
        major?.live?.cover ??
        picture?.url ??
        picture?.src;
    final title = [
      if (item.orig != null) content?.desc?.text,
      video?.title,
      major?.liveRcmd?.title,
      major?.live?.title,
      major?.opus?.title,
      major?.opus?.summary?.text,
      source?.desc?.text,
    ].whereType<String>().where((text) => text.trim().isNotEmpty).join('  ');
    final stamp = author?.pubTs;
    void more() => AuthorPanel(
      item: item,
      onRemove: onRemove,
      onBlock: onBlock,
    ).morePanel(context);
    return TvContextMenu(
      openMenu: author == null ? _open : more,
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _open,
          onLongPress: author == null ? null : more,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    NetworkImgLayer(
                      src: author?.face,
                      type: .avatar,
                      width: 26,
                      height: 26,
                    ),
                    Expanded(
                      child: Text(
                        author?.name ?? '动态',
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                    Text(
                      stamp == null
                          ? author?.pubTime ?? ''
                          : DateFormatUtils.dateFormat(stamp),
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
                if (cover != null)
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, bounds) => NetworkImgLayer(
                        src: cover,
                        width: bounds.maxWidth,
                        height: bounds.maxHeight,
                      ),
                    ),
                  ),
                if (item.modules.moduleFold != null)
                  TextButton(onPressed: onUnfold, child: const Text('展开折叠动态')),
                Flexible(
                  fit: cover == null ? FlexFit.tight : FlexFit.loose,
                  flex: cover == null ? 1 : 0,
                  child: Text(
                    title.isEmpty ? author?.pubAction ?? '查看动态' : title,
                    style: theme.textTheme.bodyMedium,
                    maxLines: cover == null ? 7 : 2,
                    overflow: .ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
