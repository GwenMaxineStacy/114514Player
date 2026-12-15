import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/models_new/live/live_feed_index/card_data_list_item.dart';
import 'package:PiliPlus/models_new/live/live_feed_index/feedback.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 垂直布局
class LiveCardVApp extends StatelessWidget {
  final CardLiveItem item;
  final bool showFirstFrame;

  const LiveCardVApp({
    super.key,
    required this.item,
    this.showFirstFrame = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = showFirstFrame ? item.systemCover : item.cover;
    final hasCover = cover?.isNotEmpty == true;
    void showCover() => imageSaveDialog(title: item.title, cover: cover);
    final roomId = item.roomid;
    final feedback = item.feedback?.where(
      (group) => group.reasons?.any(_validReason) == true,
    );
    final hasFeedback =
        roomId != null && feedback != null && feedback.isNotEmpty;
    void showFeedback() {
      if (!hasFeedback) return;
      showDialog(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          contentPadding: const .fromLTRB(24, 16, 24, 19),
          children: [
            if (isTelevision && hasCover)
              TextButton.icon(
                autofocus: true,
                icon: const Icon(Icons.image_outlined),
                label: Text(
                  showFirstFrame
                      ? trUi('查看直播画面', 'Show live preview')
                      : trUi('查看封面', 'Show cover'),
                ),
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  showCover();
                },
              ),
            for (final group in feedback) ...[
              const SizedBox(height: 5),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: group.title,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (group.subtitle != null)
                      TextSpan(
                        text: '\n${group.subtitle}',
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 8.0,
                runSpacing: 8.0,
                children: [
                  for (final reason in group.reasons!.where(_validReason))
                    SearchText(
                      text: reason.name!,
                      onTap: (_) {
                        Navigator.of(dialogContext).pop();
                        _submitFeedback(roomId, reason);
                      },
                    ),
                ],
              ),
            ],
            const Divider(),
            Center(
              child: FilledButton.tonal(
                autofocus: isTelevision && !hasCover,
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(trUi('取消', 'Cancel')),
              ),
            ),
          ],
        ),
      );
    }

    final card = Stack(
      children: [
        Card(
          child: InkWell(
            onTap: () => PageUtils.toLiveRoom(item.roomid),
            onLongPress: showCover,
            onSecondaryTap: PlatformUtils.isMobile ? null : showCover,
            borderRadius: const .all(.circular(12)),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                AspectRatio(
                  aspectRatio: Style.aspectRatio,
                  child: LayoutBuilder(
                    builder: (context, boxConstraints) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        NetworkImgLayer(
                          src: cover,
                          width: boxConstraints.maxWidth,
                          height: boxConstraints.maxHeight,
                          borderRadius: const .vertical(top: .circular(12)),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: videoStat(),
                        ),
                      ],
                    ),
                  ),
                ),
                liveContent(theme),
              ],
            ),
          ),
        ),
        if (hasFeedback && !isTelevision)
          Positioned(
            right: -5,
            bottom: -2,
            width: 29,
            height: 29,
            child: IconButton(
              padding: .zero,
              onPressed: showFeedback,
              icon: Icon(
                Icons.more_vert_outlined,
                size: 17,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
      ],
    );
    if (!isTelevision || (!hasFeedback && !hasCover)) return card;
    return TvContextMenu(
      openMenu: hasFeedback ? showFeedback : showCover,
      child: card,
    );
  }

  static bool _validReason(Reason reason) =>
      reason.id != null &&
      reason.idType?.isNotEmpty == true &&
      reason.name?.isNotEmpty == true;

  static Future<void> _submitFeedback(int roomId, Reason reason) async {
    SmartDialog.showLoading(msg: trUi('正在提交', 'Submitting…'));
    final res = await LiveHttp.liveFeedback(roomId, reason.id!, reason.idType!);
    SmartDialog.dismiss();
    if (res.isSuccess) {
      SmartDialog.showToast(trUi('提交成功', 'Submitted'));
    } else {
      res.toast();
    }
  }

  Widget liveContent(ThemeData theme) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 8, 5, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              item.title.toString(),
              textAlign: TextAlign.start,
              style: const TextStyle(letterSpacing: 0.3),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              item.uname.toString(),
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: theme.textTheme.labelMedium!.fontSize,
                color: theme.colorScheme.outline,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget videoStat() {
    return Container(
      height: 50,
      padding: const EdgeInsets.only(top: 26, left: 10, right: 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Colors.transparent, Colors.black54],
          tileMode: TileMode.mirror,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            item.areaName.toString(),
            style: const TextStyle(fontSize: 11, color: Colors.white),
          ),
          if (item.watchedShow?.textLarge case final textLarge?)
            Text(
              textLarge,
              style: const TextStyle(fontSize: 11, color: Colors.white),
            ),
        ],
      ),
    );
  }
}
