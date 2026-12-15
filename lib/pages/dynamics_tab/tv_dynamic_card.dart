import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicItemModel;
import 'package:PiliPlus/pages/dynamics/widgets/author_panel.dart';
import 'package:PiliPlus/utils/app_language.dart';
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

  bool get playable {
    if (item.orig != null) return false;
    final major = item.modules.moduleDynamic?.major;
    if (major?.pgc?.epid != null) return true;
    return switch (item.type) {
      'DYNAMIC_TYPE_AV' => major?.archive?.bvid?.startsWith('BV') == true,
      'DYNAMIC_TYPE_UGC_SEASON' => major?.ugcSeason?.aid != null,
      'DYNAMIC_TYPE_LIVE_RCMD' => major?.liveRcmd?.roomId != null,
      'DYNAMIC_TYPE_LIVE' => major?.live?.id != null,
      'DYNAMIC_TYPE_SUBSCRIPTION_NEW' =>
        major?.subscriptionNew?.liveRcmd?.content?.livePlayInfo?.roomId != null,
      _ => false,
    };
  }

  void _open() {
    final episode = item.modules.moduleDynamic?.major?.pgc?.epid;
    if (item.orig == null && episode != null) {
      PageUtils.viewPgc(epId: episode);
      return;
    }
    PageUtils.pushDynDetail(item, isPush: !playable);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final author = item.modules.moduleAuthor;
    final content = item.modules.moduleDynamic;
    final source = item.orig?.modules.moduleDynamic ?? content;
    final major = source?.major;
    final video = major?.archive ?? major?.ugcSeason ?? major?.pgc;
    final subscription =
        major?.subscriptionNew?.liveRcmd?.content?.livePlayInfo;
    final pictures = major?.opus?.pics;
    final picture = pictures?.firstOrNull;
    final cover = [
      video?.cover,
      major?.liveRcmd?.cover,
      major?.live?.cover,
      subscription?.cover,
      picture?.url,
      picture?.src,
    ].whereType<String>().where((url) => url.isNotEmpty).firstOrNull;
    final title = <String?>{
      if (item.orig != null) content?.desc?.text,
      video?.title,
      major?.liveRcmd?.title,
      major?.live?.title,
      subscription?.title,
      major?.opus?.title,
      major?.opus?.summary?.text,
      source?.desc?.text,
      major?.none?.tips,
    }.whereType<String>().where((text) => text.trim().isNotEmpty).join('  ');
    final type = switch (item.type) {
      _ when item.orig != null => (Icons.repeat_rounded, trUi('转发', 'Repost')),
      _ when major?.pgc?.epid != null => (
        Icons.movie_outlined,
        trUi('番剧', 'Anime'),
      ),
      _ when playable && video != null => (
        Icons.play_arrow_rounded,
        trUi('视频', 'Video'),
      ),
      _ when playable => (Icons.live_tv_rounded, trUi('直播', 'Live')),
      'DYNAMIC_TYPE_ARTICLE' => (Icons.article_outlined, trUi('专栏', 'Article')),
      _ when picture != null => (Icons.photo_outlined, trUi('图文', 'Photos')),
      _ => (Icons.chat_bubble_outline_rounded, trUi('动态', 'Post')),
    };
    final detail = item.orig != null
        ? item.orig?.modules.moduleAuthor?.name
        : video?.durationText ??
              (pictures != null && pictures.length > 1
                  ? trUi('${pictures.length} 张', '${pictures.length} photos')
                  : null);
    final folded = item.modules.moduleFold != null;
    final stamp = author?.pubTs;
    void more() =>
        AuthorPanel(
          item: item,
          onRemove: onRemove,
          onBlock: onBlock,
        ).morePanel(
          context,
          onUnfold: folded ? onUnfold : null,
          showDetail: playable,
        );
    final caption = Text(
      title.isEmpty ? author?.pubAction ?? trUi('查看动态', 'View post') : title,
      style: TextStyle(
        fontSize: cover == null ? 16 : 15,
        height: cover == null ? 1.48 : 1.35,
        fontWeight: cover == null ? .normal : .w600,
      ),
      maxLines: cover == null ? 7 : 2,
      overflow: .ellipsis,
    );
    final info = Row(
      spacing: 4,
      children: [
        Icon(type.$1, size: 17),
        Text(type.$2),
        const Spacer(),
        if (folded)
          Text(trUi('菜单展开', 'Expand via menu'))
        else if (detail != null && detail.isNotEmpty)
          Flexible(child: Text(detail, overflow: .ellipsis)),
      ],
    );
    return TvContextMenu(
      openMenu: author == null ? (folded ? onUnfold : _open) : more,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _open,
          onLongPress: author == null ? null : more,
          focusColor: colors.primary.withValues(alpha: 0.16),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                Row(
                  spacing: 7,
                  children: [
                    NetworkImgLayer(
                      src: author?.face,
                      type: .avatar,
                      width: 28,
                      height: 28,
                    ),
                    Expanded(
                      child: Text(
                        author?.name ?? trUi('动态', 'Post'),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: const TextStyle(fontWeight: .w600, fontSize: 15),
                      ),
                    ),
                    Text(
                      stamp == null
                          ? author?.pubTime ?? ''
                          : DateFormatUtils.dateFormat(stamp),
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                if (cover != null) ...[
                  Expanded(
                    child: Stack(
                      fit: .expand,
                      children: [
                        LayoutBuilder(
                          builder: (context, bounds) => NetworkImgLayer(
                            src: cover,
                            width: bounds.maxWidth,
                            height: bounds.maxHeight,
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(7, 18, 7, 5),
                            decoration: const BoxDecoration(
                              borderRadius: .vertical(bottom: .circular(8)),
                              gradient: LinearGradient(
                                begin: .topCenter,
                                end: .bottomCenter,
                                colors: [Colors.transparent, Color(0xE0000000)],
                              ),
                            ),
                            child: IconTheme.merge(
                              data: const IconThemeData(color: Colors.white),
                              child: DefaultTextStyle(
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: .w600,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                child: info,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(15) * 2.8,
                    child: caption,
                  ),
                ] else ...[
                  Expanded(child: caption),
                  IconTheme.merge(
                    data: IconThemeData(color: colors.primary),
                    child: DefaultTextStyle(
                      style: TextStyle(color: colors.primary, fontSize: 13),
                      maxLines: 1,
                      child: info,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
