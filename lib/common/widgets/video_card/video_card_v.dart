import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 垂直布局
class VideoCardV extends StatelessWidget {
  final BaseRcmdVideoItemModel videoItem;
  final VoidCallback? onRemove;

  const VideoCardV({
    super.key,
    required this.videoItem,
    this.onRemove,
  });

  Future<void> onPushDetail() async {
    switch (videoItem.goto) {
      case 'bangumi':
        PageUtils.viewPgc(epId: videoItem.param!);
        break;
      case 'av':
        var bvid = videoItem.bvid ?? IdUtils.av2bv(videoItem.aid!);
        var cid = videoItem.cid;
        bool isVertical = false;
        Dimension? dimension;
        if (videoItem is RcmdVideoItemAppModel) {
          if (videoItem.uri case final uri?) {
            isVertical = uri.isVerticalFromUri;
          }
        }
        if (cid == null) {
          if (await SearchHttp.ab2cWithDimension(aid: videoItem.aid, bvid: bvid)
              case final res?) {
            cid = res.cid;
            dimension = res.dimension;
          }
        }
        if (cid != null) {
          PageUtils.toVideoPage(
            aid: videoItem.aid,
            bvid: bvid,
            cid: cid,
            cover: videoItem.cover,
            title: videoItem.title,
            isVertical: isVertical,
            dimension: dimension,
          );
        }
        break;
      // 动态
      case 'picture':
        try {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        } catch (err) {
          SmartDialog.showToast(err.toString());
        }
        break;
      default:
        if (videoItem.uri?.isNotEmpty == true) {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    void onLongPress() => imageSaveDialog(
      title: videoItem.title,
      cover: videoItem.cover,
      bvid: videoItem.bvid,
    );
    final menu = videoItem.goto == 'av'
        ? VideoPopupMenu(iconSize: 17, videoItem: videoItem, onRemove: onRemove)
        : null;
    final card = Stack(
      clipBehavior: Clip.none,
      children: [
        Card(
          child: InkWell(
            focusColor: tvFocusColor(context),
            onTap: onPushDetail,
            onLongPress: onLongPress,
            onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
            borderRadius: const .all(.circular(12)),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                AspectRatio(
                  aspectRatio: isTelevision
                      ? Style.aspectRatio16x9
                      : Style.aspectRatio,
                  child: LayoutBuilder(
                    builder: (context, boxConstraints) {
                      double maxWidth = boxConstraints.maxWidth;
                      double maxHeight = boxConstraints.maxHeight;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          NetworkImgLayer(
                            src: videoItem.cover,
                            width: maxWidth,
                            height: maxHeight,
                            borderRadius: const .vertical(top: .circular(12)),
                          ),
                          if (isTelevision)
                            _tvCoverInfo()
                          else if (videoItem.duration > 0)
                            PBadge(
                              bottom: 6,
                              right: 7,
                              size: .small,
                              type: .gray,
                              text: DurationUtils.formatDuration(
                                videoItem.duration,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (isTelevision) _tvContent(context) else content(context),
              ],
            ),
          ),
        ),
        if (menu != null && !isTelevision)
          Positioned(
            right: -5,
            bottom: -2,
            width: 29,
            height: 29,
            child: menu,
          ),
      ],
    );
    return withVideoCardMenu(
      context: context,
      child: card,
      onPreview: videoItem.cover?.isNotEmpty == true ? onLongPress : null,
      actions: menu?.actions,
    );
  }

  Widget _tvCoverInfo() {
    final stat = videoItem.stat;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const .fromLTRB(10, 20, 10, 7),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: .topCenter,
            end: .bottomCenter,
            colors: [Colors.transparent, Color(0xDC000000)],
          ),
        ),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: FittedBox(
                fit: .scaleDown,
                alignment: .centerLeft,
                child: Row(
                  spacing: 10,
                  children: [
                    if (stat.view != null)
                      StatWidget(
                        type: .play,
                        value: stat.view,
                        color: Colors.white,
                        iconSize: 15,
                      ),
                    if (videoItem.goto != 'picture' && stat.danmu != null)
                      StatWidget(
                        type: .danmaku,
                        value: stat.danmu,
                        color: Colors.white,
                        iconSize: 15,
                      ),
                  ],
                ),
              ),
            ),
            if (videoItem.duration > 0)
              Text(
                DurationUtils.formatDuration(videoItem.duration),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: .w600,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tvContent(BuildContext context) {
    final colors = ColorScheme.of(context);
    final owner = videoItem.owner.name ?? '';
    final date = videoItem.pubdate;
    final reason = switch (videoItem.goto) {
      'bangumi' => videoItem.pgcBadge ?? trUi('番剧', 'Anime'),
      'picture' => trUi('动态', 'Post'),
      _ =>
        videoItem.isFollowed ? trUi('已关注', 'Following') : videoItem.rcmdReason,
    };
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: Text(
                videoItem.title,
                maxLines: 2,
                overflow: .ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.32,
                  fontWeight: .w600,
                ),
              ),
            ),
            DefaultTextStyle(
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                height: 1.3,
              ),
              maxLines: 1,
              overflow: .ellipsis,
              child: Row(
                spacing: 8,
                mainAxisAlignment: .spaceBetween,
                children: [
                  Flexible(
                    child: Text(owner, semanticsLabel: 'UP：$owner'),
                  ),
                  if (reason != null && reason.isNotEmpty)
                    Flexible(
                      child: Text(
                        reason,
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: .w600,
                        ),
                      ),
                    )
                  else if (date != null && date > 0)
                    Flexible(
                      child: Text(
                        DateFormatUtils.dateFormat(
                          date,
                          short: shortFormat,
                          long: longFormat,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget content(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const .fromLTRB(6, 5, 6, 5),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Text(
                videoItem.title,
                maxLines: 2,
                overflow: .ellipsis,
                style: const TextStyle(height: 1.38),
              ),
            ),
            videoStat(theme),
            Row(
              spacing: 2,
              children: [
                if (videoItem.goto == 'bangumi')
                  PBadge(
                    text: videoItem.pgcBadge,
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (videoItem.rcmdReason != null)
                  PBadge(
                    text: videoItem.rcmdReason,
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                if (videoItem.goto == 'picture')
                  PBadge(
                    text: trUi('动态', 'Post'),
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (videoItem.isFollowed)
                  PBadge(
                    text: trUi('已关注', 'Following'),
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                Expanded(
                  flex: 1,
                  child: Text(
                    videoItem.owner.name.toString(),
                    maxLines: 1,
                    overflow: .ellipsis,
                    semanticsLabel: 'UP：${videoItem.owner.name}',
                    style: TextStyle(
                      height: 1.5,
                      fontSize: theme.textTheme.labelMedium!.fontSize,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
                if (videoItem.goto == 'av') const SizedBox(width: 10),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final shortFormat = DateFormat('M-d');
  static final longFormat = DateFormat('yy-M-d');

  Widget videoStat(ThemeData theme) {
    return Row(
      children: [
        StatWidget(
          type: .play,
          value: videoItem.stat.view,
        ),
        if (videoItem.goto != 'picture') ...[
          const SizedBox(width: 4),
          StatWidget(
            type: .danmaku,
            value: videoItem.stat.danmu,
          ),
        ],
        if (videoItem is RcmdVideoItemModel) ...[
          const Spacer(),
          Text.rich(
            maxLines: 1,
            TextSpan(
              style: TextStyle(
                fontSize: theme.textTheme.labelSmall!.fontSize,
                color: theme.colorScheme.outline.withValues(alpha: 0.8),
              ),
              text: DateFormatUtils.dateFormat(
                videoItem.pubdate,
                short: shortFormat,
                long: longFormat,
              ),
            ),
          ),
          const SizedBox(width: 2),
        ],
      ],
    );
  }
}
