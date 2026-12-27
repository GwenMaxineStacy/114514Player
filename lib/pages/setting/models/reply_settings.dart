import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get replySettings => [
  SwitchModel(
    title: trUi('显示视频评论', 'Show video comments'),
    leading: const Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showVideoReply,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('显示番剧评论', 'Show anime comments'),
    leading: const Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showBangumiReply,
    defaultVal: true,
  ),
  NormalModel(
    title: trUi('评论折叠行数', 'Collapse comments after this many lines'),
    subtitle: trUi('0行为不折叠', 'Set to 0 to show full comments'),
    leading: const Icon(Icons.compress),
    getTrailing: (theme) => Text(
      trUi(
        '${ReplyItemGrpc.replyLengthLimit}行',
        '${ReplyItemGrpc.replyLengthLimit} lines',
      ),
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showReplyLengthDialog,
  ),
  SwitchModel(
    title: trUi('记录评论', 'Save comment history'),
    leading: const Icon(Icons.message_outlined),
    setKey: SettingBoxKey.saveReply,
    defaultVal: true,
    needReboot: true,
  ),
  SwitchModel(
    title: trUi('发评反诈', 'Verify comment visibility'),
    subtitle: trUi(
      '发送评论后检查评论是否可见',
      'Check whether others can see your comment after posting',
    ),
    leading: const Icon(CustomIcons.shield_reply),
    setKey: SettingBoxKey.enableCommAntifraud,
    defaultVal: false,
  ),
  if (Platform.isAndroid)
    SwitchModel(
      title: trUi('使用「哔哩发评反诈」检查评论', 'Check comments with Bili Comment Checker'),
      leading: const Icon(
        FontAwesomeIcons.b,
        size: 22,
      ),
      setKey: SettingBoxKey.biliSendCommAntifraud,
      defaultVal: false,
    ),
  SwitchModel(
    title: trUi('屏蔽带货评论', 'Hide shopping comments'),
    leading: const Icon(CustomIcons.shopping_bag_not_interested),
    setKey: SettingBoxKey.antiGoodsReply,
    defaultVal: false,
    onChanged: (value) => ReplyGrpc.antiGoodsReply = value,
  ),
  NormalModel(
    title: trUi('屏蔽评论@数量', 'Filter by mention count'),
    getSubtitle: _replyAtBlockSubtitle,
    leading: const Icon(Icons.pin_outlined),
    onTap: _showReplyAtBlockDialog,
  ),
  SwitchModel(
    title: trUi('屏蔽只包含@的评论', 'Hide comments containing only mentions'),
    leading: const Icon(Icons.alternate_email),
    setKey: SettingBoxKey.blockAtOnlyReply,
    onChanged: _onBlockAtOnlyReplyChanged,
  ),
  SwitchModel(
    title: trUi('屏蔽复制简介评论', 'Hide comments copied from the description'),
    leading: const Icon(Icons.summarize),
    setKey: SettingBoxKey.filterIntro,
    defaultVal: false,
  ),
  getBanWordModel(
    title: trUi('评论关键词过滤', 'Filter comments by keyword'),
    key: SettingBoxKey.banWordForReply,
    onChanged: (value) {
      ReplyGrpc.replyRegExp = value;
      ReplyGrpc.enableFilter = value.pattern.isNotEmpty;
    },
  ),
  NormalModel(
    title: trUi('线程式评论折叠阈值', 'Collapse threads at this depth'),
    getSubtitle: () => trUi(
      '当前：「${Pref.foldDepth}」，0为不折叠',
      'Current: ${Pref.foldDepth}. Set to 0 to keep threads expanded.',
    ),
    leading: const Icon(Icons.compress),
    onTap: _showReplyDepthDialog,
  ),
  SwitchModel(
    title: trUi('评论区搜索关键词', 'Comment search keywords'),
    subtitle: trUi('展示评论区搜索关键词', 'Show search keywords in comments'),
    leading: const Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableWordRe,
    defaultVal: false,
    onChanged: (value) => ReplyItemGrpc.enableWordRe = value,
  ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('默认展示评论区', 'Open comments by default'),
      subtitle: trUi(
        '在视频详情页默认切换至评论区页（仅Tab型布局）',
        'Open the comments tab on video details pages with a tabbed layout',
      ),
      leading: const Icon(Icons.mode_comment_outlined),
      setKey: SettingBoxKey.defaultShowComment,
      defaultVal: false,
    ),
  PopupModel(
    title: trUi('评论展示', 'Comment order'),
    leading: const Icon(Icons.whatshot_outlined),
    value: () => Pref.replySortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.replySortType, value.index)
        .whenComplete(setState),
  ),
  PopupModel(
    title: trUi('楼中楼评论展示', 'Reply order'),
    leading: const Icon(Icons.subdirectory_arrow_right_outlined),
    value: () => Pref.reply2SortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.reply2SortType, value.index)
        .whenComplete(setState),
  ),
];

Future<void> _showReplyLengthDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  Future<void> save(int lines) async {
    ReplyItemGrpc.replyLengthLimit = lines == 0 ? null : lines;
    await GStorage.setting.put(SettingBoxKey.replyLengthLimit, lines);
    setState();
  }

  final title = trUi('评论折叠行数', 'Collapse comments after this many lines');
  final suffix = trUi('行', 'lines');
  if (isTelevision) {
    final lines = await TvSettingPage.number<int>(
      context,
      title: title,
      initialValue: (ReplyItemGrpc.replyLengthLimit ?? 0).toString(),
      suffix: suffix,
      parse: int.tryParse,
    );
    if (lines != null) {
      try {
        await save(lines);
      } catch (e) {
        SmartDialog.showToast(e.toString());
      }
    }
    return;
  }
  String replyLengthLimit = ReplyItemGrpc.replyLengthLimit.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        initialValue: replyLengthLimit,
        keyboardType: TextInputType.number,
        onChanged: (value) => replyLengthLimit = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(suffixText: suffix),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = int.parse(replyLengthLimit);
              Get.back();
              await save(val);
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}

String _replyAtBlockSubtitle() {
  final blockReplyAtCount = Pref.blockReplyAtCount;
  if (blockReplyAtCount == null) {
    return trUi('禁用', 'Disabled');
  }
  return trUi(
    '屏蔽$blockReplyAtCount个@及以上的评论',
    'Hide comments with $blockReplyAtCount or more mentions',
  );
}

Future<void> _showReplyAtBlockDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  void save(int? value) {
    ReplyGrpc.blockReplyAtCount = value;
    GStorage.setting
        .put(SettingBoxKey.blockReplyAtCount, value)
        .whenComplete(setState);
  }

  var countStr = Pref.blockReplyAtCount?.toString();
  final title = trUi('屏蔽@的数量', 'Mention threshold');
  if (isTelevision) {
    int? count;
    final result = await TvSettingPage.edit<int>(
      context,
      title: title,
      clearValue: 0,
      readValue: () => count!,
      fields: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          helperText: trUi('清除或输入 0 可禁用', 'Clear or enter 0 to disable'),
        ),
        validator: (text) {
          count = int.tryParse(text ?? '');
          return count == null ? trUi('请输入有效数字', 'Enter a valid number') : null;
        },
      ),
    );
    if (result != null) save(result > 0 ? result : null);
    return;
  }

  void onChanged([int? value]) {
    Get.back();
    save(value);
  }

  await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        onChanged: (value) => countStr = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      actions: [
        TextButton(
          onPressed: onChanged,
          child: Text(trUi('禁用', 'Disabled')),
        ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            try {
              final count = int.parse(countStr!);
              onChanged(count > 0 ? count : null);
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确认', 'Confirm')),
        ),
      ],
    ),
  );
}

void _onBlockAtOnlyReplyChanged(bool value) =>
    ReplyGrpc.blockAtOnlyReply = value;

Future<void> _showReplyDepthDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: Text(trUi('线程式评论折叠阈值', 'Collapse threads at this depth')),
      min: 0,
      max: 18,
      divisions: 19,
      precise: 0,
      value: Pref.foldDepth.toDouble(),
    ),
  );
  if (res != null) {
    GStorage.setting.put(SettingBoxKey.foldDepth, res.toInt());
    setState();
  }
}
