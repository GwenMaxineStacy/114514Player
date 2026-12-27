import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/video/ai_conclusion/view.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

class VideoCardAction {
  final String title;
  final Widget icon;
  final VoidCallback onTap;
  const VideoCardAction(this.title, this.icon, this.onTap);

  static List<PopupMenuEntry<void>> items(
    List<VideoCardAction> actions, {
    double height = 45,
  }) => actions.indexed.map((entry) {
    final (index, action) = entry;
    final row = Row(
      spacing: 6,
      children: [
        action.icon,
        Text(action.title, style: const TextStyle(fontSize: 13)),
      ],
    );
    return PopupMenuItem<void>(
      height: height,
      onTap: action.onTap,
      child: index == 0 ? tvMenuAutofocus(row) : row,
    );
  }).toList();
}

Widget withVideoCardMenu({
  required BuildContext context,
  required Widget child,
  required VoidCallback? onPreview,
  List<VideoCardAction> Function(BuildContext)? actions,
}) {
  if (!isTelevision || (onPreview == null && actions == null)) return child;
  return TvContextMenu(
    openMenu: () {
      final card = context.findRenderObject() as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()
              as RenderBox;
      final anchor = card.localToGlobal(
        card.size.center(Offset.zero),
        ancestor: overlay,
      );
      showMenu<void>(
        context: context,
        position: RelativeRect.fromSize(anchor & Size.zero, overlay.size),
        requestFocus: true,
        items: VideoCardAction.items([
          if (onPreview != null)
            VideoCardAction(
              trUi('预览封面', 'Preview cover'),
              const Icon(Icons.image_outlined, size: 16),
              onPreview,
            ),
          ...?actions?.call(context),
        ]),
      );
    },
    child: child,
  );
}

class VideoPopupMenu extends StatelessWidget {
  final double? iconSize;
  final double menuItemHeight;
  final BaseSimpleVideoItemModel videoItem;
  final VoidCallback? onRemove;

  const VideoPopupMenu({
    super.key,
    required this.iconSize,
    required this.videoItem,
    this.onRemove,
    this.menuItemHeight = 45,
  });

  @override
  Widget build(BuildContext context) {
    if (isTelevision) return const SizedBox.shrink();
    return PopupMenuButton<void>(
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.more_vert_outlined,
        color: Theme.of(context).colorScheme.outline,
        size: iconSize,
      ),
      position: PopupMenuPosition.under,
      itemBuilder: (context) =>
          VideoCardAction.items(actions(context), height: menuItemHeight),
    );
  }

  List<VideoCardAction> actions(BuildContext context) => [
    if (videoItem.bvid?.isNotEmpty == true) ...[
      VideoCardAction(
        videoItem.bvid!,
        const Icon(CustomIcons.identifier_circle, size: 16),
        () => Utils.copyText(videoItem.bvid!),
      ),
      if (Accounts.main.isLogin)
        VideoCardAction(
          trUi('稍后再看', 'Watch later'),
          const Icon(MdiIcons.clockTimeEightOutline, size: 16),
          () => UserHttp.toViewLater(bvid: videoItem.bvid),
        ),
      if (videoItem.cid != null && Pref.enableAi)
        VideoCardAction(
          trUi('AI总结', 'AI summary'),
          const Icon(CustomIcons.ai_circle, size: 16),
          () async {
            final res = await UgcIntroController.getAiConclusion(
              videoItem.bvid!,
              videoItem.cid!,
              videoItem.owner.mid,
            );
            if (res != null && context.mounted) {
              showDialog(
                context: context,
                builder: (context) => Dialog(
                  child: Padding(
                    padding: const .symmetric(vertical: 14),
                    child: AiConclusionPanel.buildContent(
                      context,
                      Theme.of(context),
                      res,
                      tap: false,
                    ),
                  ),
                ),
              );
            }
          },
        ),
    ],
    if (videoItem is! SpaceArchiveItem) ...[
      VideoCardAction(
        (isEnglish
            ? 'Visit ${videoItem.owner.name}'
            : '访问：${videoItem.owner.name}'),
        const Icon(MdiIcons.accountCircleOutline, size: 16),
        () => Get.toNamed('/member?mid=${videoItem.owner.mid}'),
      ),
      VideoCardAction(
        trUi('不感兴趣', 'Not interested'),
        const Icon(MdiIcons.thumbDownOutline, size: 16),
        () {
          final rcmd = Accounts.get(.recommend);
          if (rcmd.accessKey == null || rcmd.accessKey == "") {
            SmartDialog.showToast(
              rcmd.isLogin
                  ? trUi('请退出账号后重新登录', 'Sign out and sign in again')
                  : trUi('账号未登录', 'Sign in first'),
            );
            return;
          }
          if (videoItem case final RcmdVideoItemAppModel item) {
            ThreePoint? tp = item.threePoint;
            if (tp == null) {
              SmartDialog.showToast(
                trUi("未能获取threePoint", 'Could not load menu'),
              );
              return;
            }
            if (tp.dislikeReasons == null && tp.feedbacks == null) {
              SmartDialog.showToast(
                trUi(
                  "未能获取dislikeReasons或feedbacks",
                  'Could not load feedback options',
                ),
              );
              return;
            }
            Widget actionButton(Reason? r, Reason? f) {
              return SearchText(
                text: r?.name ?? f?.name ?? trUi('未知', 'Unknown'),
                onTap: (_) async {
                  Get.back();
                  SmartDialog.showLoading(msg: trUi('正在提交', 'Submitting'));
                  final res = await VideoHttp.feedDislike(
                    reasonId: r?.id,
                    feedbackId: f?.id,
                    id: item.param!,
                    goto: item.goto!,
                  );
                  SmartDialog.dismiss();
                  if (res.isSuccess) {
                    SmartDialog.showToast(
                      r?.toast ?? f!.toast!,
                    );
                    onRemove?.call();
                  } else {
                    res.toast();
                  }
                },
              );
            }

            showDialog(
              context: context,
              builder: (context) {
                return SimpleDialog(
                  contentPadding: const .fromLTRB(24, 16, 24, 24),
                  children: [
                    if (tp.dislikeReasons != null) ...[
                      Text(trUi('我不想看', 'Show less')),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 8.0,
                        runSpacing: 8.0,
                        children: tp.dislikeReasons!
                            .map((item) => actionButton(item, null))
                            .toList(),
                      ),
                    ],
                    if (tp.feedbacks != null) ...[
                      const SizedBox(height: 5),
                      Text(trUi('反馈', 'Feedback')),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 8.0,
                        runSpacing: 8.0,
                        children: tp.feedbacks!
                            .map((item) => actionButton(null, item))
                            .toList(),
                      ),
                    ],
                    const Divider(),
                    Center(
                      child: FilledButton.tonal(
                        onPressed: () async {
                          SmartDialog.showLoading(
                            msg: trUi('正在提交', 'Submitting'),
                          );
                          final res = await VideoHttp.feedDislikeCancel(
                            id: item.param!,
                            goto: item.goto!,
                          );
                          SmartDialog.dismiss();
                          SmartDialog.showToast(
                            res.isSuccess
                                ? trUi("成功", 'Success')
                                : res.toString(),
                          );
                          Get.back();
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(trUi("撤销", 'Undo')),
                      ),
                    ),
                  ],
                );
              },
            );
          } else {
            showDialog(
              context: context,
              builder: (context) => SimpleDialog(
                contentPadding: const .all(24),
                children: [
                  Center(
                    child: Text(
                      trUi(
                        "web端暂不支持精细选择",
                        'Detailed choices are unavailable on the web',
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5.0,
                    runSpacing: 2.0,
                    alignment: .center,
                    children: [
                      FilledButton.tonal(
                        onPressed: () async {
                          Get.back();
                          SmartDialog.showLoading(
                            msg: trUi('正在提交', 'Submitting'),
                          );
                          final res = await VideoHttp.dislikeVideo(
                            bvid: videoItem.bvid!,
                            type: true,
                          );
                          SmartDialog.dismiss();
                          if (res.isSuccess) {
                            SmartDialog.showToast(trUi('点踩成功', 'Disliked'));
                            onRemove?.call();
                          } else {
                            res.toast();
                          }
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: .compact,
                        ),
                        child: Text(trUi("点踩", 'Dislike')),
                      ),
                      FilledButton.tonal(
                        onPressed: () async {
                          Get.back();
                          SmartDialog.showLoading(
                            msg: trUi('正在提交', 'Submitting'),
                          );
                          final res = await VideoHttp.dislikeVideo(
                            bvid: videoItem.bvid!,
                            type: false,
                          );
                          SmartDialog.dismiss();
                          SmartDialog.showToast(
                            res.isSuccess
                                ? trUi('取消踩', 'Dislike removed')
                                : res.toString(),
                          );
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: .compact,
                        ),
                        child: Text(trUi("撤销", 'Undo')),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }
        },
      ),
      VideoCardAction(
        (isEnglish
            ? 'Block ${videoItem.owner.name}'
            : '拉黑：${videoItem.owner.name}'),
        const Icon(MdiIcons.cancel, size: 16),
        () => showDialog(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: Text(trUi('提示', 'Notice')),
              content: Text(
                (isEnglish
                    ? 'Block ${videoItem.owner.name} (${videoItem.owner.mid})?\n\nYou can unblock this creator in Privacy > Blocklist.'
                    : '确定拉黑:${videoItem.owner.name}(${videoItem.owner.mid})?'
                          '\n\n注：被拉黑的Up可以在隐私设置-黑名单管理中解除'),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Get.back();
                    Pref.setBlackMid(videoItem.owner.mid!);
                    onRemove?.call();
                  },
                  child: Text(trUi('本地屏蔽', 'Block locally')),
                ),
                TextButton(
                  onPressed: Get.back,
                  child: Text(
                    trUi('取消', 'Cancel'),
                    style: TextStyle(
                      color: ColorScheme.of(context).outline,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    Get.back();
                    final res = await VideoHttp.relationMod(
                      mid: videoItem.owner.mid!,
                      act: 5,
                      reSrc: 11,
                    );
                    if (res.isSuccess) {
                      onRemove?.call();
                    } else {
                      res.toast();
                    }
                  },
                  child: Text(trUi('确认', 'Confirm')),
                ),
              ],
            );
          },
        ),
      ),
    ],
    VideoCardAction(
      (isEnglish
          ? '${MineController.anonymity.value ? "Exit" : "Enter"} incognito mode'
          : "${MineController.anonymity.value ? '退出' : '进入'}无痕模式"),
      MineController.anonymity.value
          ? const Icon(MdiIcons.incognitoOff, size: 16)
          : const Icon(MdiIcons.incognito, size: 16),
      MineController.onChangeAnonymity,
    ),
  ];
}
