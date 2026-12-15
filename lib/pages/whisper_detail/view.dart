import 'dart:async';
import 'dart:io' show File;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/flutter/chat_list_view.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show platformAlwaysClampingPhysics;
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show Msg;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/pages/common/publish/common_rich_text_pub_page.dart';
import 'package:PiliPlus/pages/emote/view.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/tv_chat_menu.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/pages/whisper_detail/controller.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/chat_item.dart';
import 'package:PiliPlus/pages/whisper_link_setting/view.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart' hide TextField;
import 'package:mime/mime.dart';

const _kMaxExtent = 625.0;
const _kConstraints = BoxConstraints(maxWidth: _kMaxExtent);

class WhisperDetailPage extends CommonRichTextPubPage {
  const WhisperDetailPage({
    super.key,
    super.autofocus = false,
  });

  @override
  State<WhisperDetailPage> createState() => _WhisperDetailPageState();
}

class _WhisperDetailPageState
    extends CommonRichTextPubPageState<WhisperDetailPage> {
  final _whisperDetailController = Get.put(
    WhisperDetailController(),
    tag: Utils.makeHeroTag(Get.parameters['talkerId']),
  );

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    late final containerColor = ElevationOverlay.colorWithOverlay(
      theme.colorScheme.surface,
      theme.hoverColor,
      1,
    );
    final profile = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NetworkImgLayer(
          width: 34,
          height: 34,
          type: ImageType.avatar,
          src: _whisperDetailController.face,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _whisperDetailController.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(height: 1, fontSize: 16),
            strutStyle: const StrutStyle(
              leading: 0,
              height: 1,
              fontSize: 16,
            ),
          ),
        ),
        if (_whisperDetailController.isLive) ...[
          const SizedBox(width: 10),
          Image.asset(
            Assets.livingRect,
            height: 16,
            cacheHeight: 16.cacheSize(context),
            filterQuality: FilterQuality.low,
          ),
        ],
      ],
    );
    void openSettings() {
      Get.to(
        WhisperLinkSettingPage(
          talkerUid: _whisperDetailController.talkerId,
        ),
      );
    }

    final mid = _whisperDetailController.mid;
    void openProfile() {
      if (mid == null) return;
      feedBack();
      Get.toNamed('/member?mid=$mid');
    }

    if (isTelevision) {
      void openMenu([VoidCallback? messageAction, bool owner = false]) {
        showTvChatMenu(
          context: context,
          profile: profile,
          openProfile: mid != null
              ? openProfile
              : () => PageUtils.imageView(
                  imgList: [SourceModel(url: _whisperDetailController.face)],
                ),
          openSettings: openSettings,
          compose: mid == null
              ? null
              : () => showDialog(
                  context: context,
                  builder: (_) => Dialog(
                    child: SizedBox(
                      width: 460,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: _buildInputView(containerColor),
                      ),
                    ),
                  ),
                ),
          messageAction: messageAction,
          owner: owner,
        );
      }

      return Obx(() {
        final state = _whisperDetailController.loadingState.value;
        return TvContextMenu(
          openMenu: openMenu,
          child: TvMessageColumns(
            title: trUi('私信', 'Direct messages'),
            header: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    trUi('按菜单键查看更多功能', 'Press Menu for more options'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: 0.5,
                  child: Center(child: profile),
                ),
              ],
            ),
            actions: const [],
            hasItems: state is Loading
                ? null
                : state.dataOrNull?.isNotEmpty == true,
            body: _buildBody(state, onMenu: openMenu),
          ),
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: openProfile,
          child: profile,
        ),
        actions: [
          IconButton(
            tooltip: trUi('设置', 'Settings'),
            onPressed: openSettings,
            icon: Icon(
              size: 22,
              Icons.settings,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(width: 5),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.only(left: padding.left, right: padding.right),
        child: Column(
          children: [
            Expanded(
              child: Listener(
                onPointerDown: hidePanel,
                behavior: .opaque,
                child: Obx(
                  () => _buildBody(_whisperDetailController.loadingState.value),
                ),
              ),
            ),
            if (_whisperDetailController.mid != null) ...[
              ConstrainedBox(
                constraints: _kConstraints,
                child: _buildInputView(containerColor),
              ),
              ConstrainedBox(
                constraints: _kConstraints,
                child: buildPanelContainer(containerColor),
              ),
            ] else
              SizedBox(height: padding.bottom),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    LoadingState<List<Msg>?> loadingState, {
    void Function(VoidCallback, bool)? onMenu,
  }) {
    return switch (loadingState) {
      Loading() => m3eLoading,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? ChatListView.separated(
                maxExtent: _kMaxExtent,
                itemCount: response.length,
                padding: const .all(kChatListPadding),
                physics: platformAlwaysClampingPhysics,
                controller: _whisperDetailController.scrollController,
                itemBuilder: (context, int index) {
                  if (index == response.length - 1) {
                    _whisperDetailController.onLoadMore();
                  }
                  final item = response[index];
                  final isOwner =
                      item.senderUid.toInt() ==
                      _whisperDetailController.account.mid;
                  final chat = ChatItem(
                    item: item,
                    eInfos: _whisperDetailController.eInfos,
                    onLongPress: () {
                      void action() {
                        if (isTelevision && !isOwner) return onReport(item);
                        onLongPress(index, item, isOwner);
                      }

                      if (onMenu == null) return action();
                      onMenu(action, isOwner);
                    },
                    onSecondaryTapUp: PlatformUtils.isDesktop
                        ? (e) =>
                              _showMenu(e.globalPosition, index, item, isOwner)
                        : null,
                    isOwner: isOwner,
                  );
                  if (!isTelevision) return chat;
                  return TvContextMenu(openMenu: chat.onLongPress, child: chat);
                },
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 12),
              )
            : scrollErrorWidget(onReload: _whisperDetailController.onReload),
      Error(:final errMsg) => scrollErrorWidget(
        errMsg: errMsg,
        onReload: _whisperDetailController.onReload,
      ),
    };
  }

  void _showMenu(Offset offset, int index, Msg item, bool isOwner) {
    showMenu(
      context: context,
      position: PageUtils.menuPosition(offset),
      items: [
        if (isOwner)
          PopupMenuItem(
            height: 42,
            onTap: () => _whisperDetailController.sendMsg(
              message: '${item.msgKey}',
              onClearText: editController.clear,
              msgType: .EN_MSG_TYPE_DRAW_BACK,
              index: index,
            ),
            child: Text(
              trUi('撤回', 'Unsend'),
              style: const TextStyle(fontSize: 14),
            ),
          )
        else
          PopupMenuItem(
            height: 42,
            onTap: () => onReport(item),
            child: Text(
              trUi('举报', 'Report'),
              style: const TextStyle(fontSize: 14),
            ),
          ),
      ],
    );
  }

  void onReport(Msg item) {
    autoWrapReportDialog(
      context,
      ReportOptions.imMsgReport,
      (reasonType, reasonDesc, banUid) => _whisperDetailController.onReport(
        item,
        reasonType,
        reasonDesc ?? ReportOptions.imMsgReport['']![reasonType]!,
      ),
    );
  }

  void onLongPress(int index, Msg item, bool isOwner) {
    Feedback.forLongPress(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        clipBehavior: Clip.hardEdge,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        content: isOwner
            ? ListTile(
                autofocus: isTelevision,
                onTap: () {
                  Get.back();
                  _whisperDetailController.sendMsg(
                    message: '${item.msgKey}',
                    onClearText: editController.clear,
                    msgType: .EN_MSG_TYPE_DRAW_BACK,
                    index: index,
                  );
                },
                dense: true,
                title: Text(
                  trUi('撤回', 'Unsend'),
                  style: const TextStyle(fontSize: 14),
                ),
              )
            : ListTile(
                autofocus: isTelevision,
                onTap: () {
                  Get.back();
                  onReport(item);
                },
                dense: true,
                title: Text(
                  trUi('举报', 'Report'),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
      ),
    );
  }

  Widget _buildInputView(Color containerColor) {
    final emoji = IconButton(
      onPressed: isTelevision
          ? _showEmoji
          : () =>
                updatePanelType(panelType.value == .emoji ? .keyboard : .emoji),
      icon: const Icon(Icons.emoji_emotions),
      tooltip: trUi('表情', 'Emoji'),
    );
    final editor = RichTextField(
      autofocus: isTelevision,
      key: key,
      focusNode: focusNode,
      controller: editController,
      minLines: 1,
      maxLines: 4,
      onChanged: onChanged,
      onSubmitted: isTelevision ? null : onSubmitted,
      textInputAction: TextInputAction.newline,
      decoration: InputDecoration(
        filled: true,
        hintText: trUi('发个消息聊聊呗~', 'Write a message'),
        fillColor: theme.colorScheme.surface,
        border: const OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.all(Radius.circular(6)),
          gapPadding: 0,
        ),
        contentPadding: const EdgeInsets.all(10),
      ),
      // inputFormatters: [LengthLimitingTextInputFormatter(500)],
    );
    final send = Obx(
      () {
        final enablePublish = this.enablePublish.value;
        return IconButton(
          onPressed: () async {
            if (enablePublish) {
              _whisperDetailController.sendMsg(
                message: editController.rawText,
                onClearText: () {
                  editController.clear();
                  this.enablePublish.value = false;
                },
              );
            } else {
              try {
                final pickedFile = await imagePicker.pickImage(
                  source: ImageSource.gallery,
                  imageQuality: 100,
                  requestFullMetadata: false,
                );
                if (pickedFile != null) {
                  final path = pickedFile.path;
                  SmartDialog.showLoading(
                    msg: trUi('正在上传图片', 'Uploading image…'),
                  );
                  final result = await MsgHttp.uploadBfs(
                    path: path,
                    biz: 'im',
                  );
                  if (result case Success(:final response)) {
                    final mimeType =
                        lookupMimeType(
                          path,
                        )?.split('/').elementAtOrNull(1) ??
                        'jpg';
                    final picMsg = {
                      'url': response.imageUrl,
                      'height': response.imageHeight,
                      'width': response.imageWidth,
                      'imageType': mimeType,
                      'original': 1,
                      'size': response.imgSize,
                    };
                    SmartDialog.showLoading(msg: trUi('正在发送', 'Sending…'));
                    await _whisperDetailController
                        .sendMsg(
                          picMsg: picMsg,
                          onClearText: editController.clear,
                        )
                        .whenComplete(() {
                          if (PlatformUtils.isMobile) {
                            File(path).tryDel();
                          }
                        });
                  } else {
                    SmartDialog.dismiss();
                    result.toast();
                    return;
                  }
                }
              } catch (e) {
                SmartDialog.showToast(e.toString());
              }
            }
          },
          icon: Icon(
            enablePublish ? Icons.send : Icons.add_photo_alternate_outlined,
          ),
          tooltip: enablePublish ? trUi('发送', 'Send') : trUi('图片', 'Image'),
        );
      },
    );
    if (isTelevision) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: .stretch,
        spacing: 4,
        children: [editor, emoji, send],
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          emoji,
          Expanded(child: editor),
          send,
        ],
      ),
    );
  }

  void _showEmoji() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 480,
          height: 300,
          child: EmotePanel(
            onChoose: (emote, width, height) {
              onChooseEmote(emote, width, height);
              Navigator.pop(context);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget? get customPanel => EmotePanel(onChoose: onChooseEmote);

  @override
  Future<void> onCustomPublish({List? pictures}) {
    throw UnimplementedError();
  }

  @override
  Future<void>? onMention([bool fromClick = false]) => null;

  @override
  void onSave() {}
}
