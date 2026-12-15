import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/radio_widget.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

typedef ReasonCheck = bool Function(int? reasonType);

bool _kReportCheck(int? reasonType) => reasonType == 0;

typedef OnReport = Future<LoadingState> Function(
  int reasonType,
  String? reasonDesc,
  bool banUid,
);

Future<void> autoWrapReportDialog(
  BuildContext context,
  Map<String, Map<int, String>> options,
  OnReport onReport, {
  ValueGetter<int>? mid,
  VoidCallback? onRemove,
  String? reportUrl,
  ReasonCheck withContent = _kReportCheck,
  ReasonCheck contentRequired = _kReportCheck,
}) {
  int? reasonType;
  String? reasonDesc;
  bool banUid = false;
  final author = mid?.call();
  final canBlock = author != null && author > 0 && author != Accounts.main.mid;
  bool submitting = false;
  late final key = GlobalKey<FormFieldState<String>>();

  bool isWithContent = withContent(reasonType);
  bool isContentRequired = contentRequired(reasonType);

  void updateReasonType(int? value) {
    reasonType = value;
    isWithContent = withContent(reasonType);
    isContentRequired = contentRequired(reasonType);
    if (isWithContent) {
      key.currentState?.clearError();
    }
  }

  Widget title = Text(trUi('举报', 'Report'));
  if (reportUrl != null) {
    title = Row(
      mainAxisAlignment: .spaceBetween,
      children: [
        title,
        iconButton(
          iconSize: 21,
          tooltip: trUi('网页举报', 'Report on the web'),
          onPressed: () =>
              Get.toNamed('/webview', parameters: {'url': reportUrl}),
          icon: const Icon(MdiIcons.web, size: 22),
        ),
      ],
    );
  }

  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: title,
      titlePadding: const .only(left: 22, top: 16, right: 22),
      contentPadding: const .symmetric(vertical: 5),
      actionsPadding: const .only(left: 16, right: 16, bottom: 10),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: Builder(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const .only(left: 22, right: 22, bottom: 5),
                        child: Text(trUi('请选择举报的理由：', 'Select a reason')),
                      ),
                      AppRadioGroup(
                        onChanged: (value) {
                          updateReasonType(value);
                          (context as Element).markNeedsBuild();
                        },
                        groupValue: reasonType,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: options.entries.map((entry) {
                            return WrapRadioOptionsGroup<int>(
                              groupTitle: entry.key,
                              options: entry.value,
                            );
                          }).toList(),
                        ),
                      ),
                      if (isWithContent)
                        Padding(
                          padding: const .only(left: 22, top: 5, right: 22),
                          child: TextFormField(
                            key: key,
                            minLines: 2,
                            maxLines: 4,
                            initialValue: reasonDesc,
                            autofocus: isContentRequired,
                            decoration: InputDecoration(
                              labelText: trUi(
                                '为帮助审核人员更快处理，请补充问题类型和出现位置等详细信息',
                                'Describe the issue and where it appears',
                              ),
                              border: const OutlineInputBorder(),
                              contentPadding: const .all(10),
                              labelStyle: const TextStyle(fontSize: 14),
                              floatingLabelStyle: const TextStyle(fontSize: 14),
                            ),
                            onChanged: (value) => reasonDesc = value,
                            validator: (value) =>
                                isContentRequired && value.isNullOrEmpty
                                ? trUi('理由不能为空', 'Enter a reason')
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (canBlock)
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 6),
              child: CheckBoxText(
                text: trUi('拉黑该用户', 'Block this user'),
                onChanged: (value) => banUid = value,
              ),
            ),
        ],
      ),
      actions: [
        if (canBlock)
          TextButton(
            onPressed: () {
              if (submitting || author == Accounts.main.mid) return;
              Navigator.of(context).pop();
              Pref.setBlackMid(author);
              onRemove?.call();
            },
            child: Text(trUi('本地屏蔽', 'Block on this device')),
          ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            if (submitting ||
                reasonType == null ||
                (isContentRequired && key.currentState?.validate() != true)) {
              return;
            }
            submitting = true;
            SmartDialog.showLoading();
            try {
              final res = await onReport(
                reasonType!,
                isWithContent ? reasonDesc : null,
                canBlock && author != Accounts.main.mid && banUid,
              );
              SmartDialog.dismiss();
              if (res.isSuccess) {
                if (context.mounted &&
                    ModalRoute.isCurrentOf(context) == true) {
                  Navigator.of(context).pop();
                }
                onRemove?.call();
                SmartDialog.showToast(trUi('举报成功', 'Report submitted'));
              } else {
                res.toast();
              }
            } catch (e, s) {
              SmartDialog.dismiss();
              SmartDialog.showToast(trUi('提交失败：$e', 'Submission failed: $e'));
              Utils.reportError(e, s);
            } finally {
              submitting = false;
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}

class CheckBoxText extends StatefulWidget {
  final String text;
  final ValueChanged<bool> onChanged;
  final bool selected;

  const CheckBoxText({
    super.key,
    required this.text,
    required this.onChanged,
    this.selected = false,
  });

  @override
  State<CheckBoxText> createState() => _CheckBoxTextState();
}

class _CheckBoxTextState extends State<CheckBoxText> {
  late bool _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selected;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return InkWell(
      onTap: () {
        setState(() {
          _selected = !_selected;
          widget.onChanged(_selected);
        });
      },
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              size: 22,
              _selected
                  ? Icons.check_box_outlined
                  : Icons.check_box_outline_blank,
              color: _selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            Text(
              ' ${widget.text}',
              style: TextStyle(color: _selected ? colorScheme.primary : null),
            ),
          ],
        ),
      ),
    );
  }
}

abstract final class ReportOptions {
  // from https://s1.hdslb.com/bfs/seed/jinkela/comment-h5/static/js/605.chunks.js
  static Map<String, Map<int, String>> get commentReport => {
    trUi('违反法律法规', 'Illegal activity'): {
      9: trUi('违法违规', 'Illegal activity'),
      2: trUi('色情', 'Pornography'),
      10: trUi('低俗', 'Vulgar content'),
      12: trUi('赌博诈骗', 'Gambling or fraud'),
      23: trUi('违法信息外链', 'Links to illegal content'),
    },
    trUi('谣言类不实信息', 'Misinformation'): {
      19: trUi('涉政谣言', 'Political misinformation'),
      22: trUi('虚假不实信息*', 'False information*'),
      20: trUi('涉社会事件谣言', 'False claims about public events'),
    },
    trUi('侵犯个人权益', 'Personal rights'): {
      7: trUi('人身攻击', 'Personal attacks'),
      15: trUi('侵犯隐私', 'Privacy violation'),
    },
    trUi('有害社区环境', 'Community violations'): {
      1: trUi('垃圾广告', 'Spam or advertising'),
      4: trUi('引战', 'Provocation'),
      5: trUi('剧透', 'Spoilers'),
      3: trUi('刷屏', 'Flooding'),
      8: trUi('视频不相关', 'Off topic'),
      18: trUi('违规抽奖', 'Prohibited giveaway'),
      17: trUi('青少年不良信息', 'Harmful to minors'),
    },
    trUi('其他', 'Other'): {0: trUi('其他*', 'Other*')},
  };
  static bool withContentReply(int? reasonType) => reasonType != null;
  static bool contentRequiredReply(int? reasonType) =>
      reasonType == 0 || reasonType == 22;

  static Map<String, Map<int, String>> get dynamicReport => {
    '': {
      4: trUi('垃圾广告', 'Spam or advertising'),
      8: trUi('引战', 'Provocation'),
      1: trUi('色情', 'Pornography'),
      5: trUi('人身攻击', 'Personal attacks'),
      3: trUi('违法信息', 'Illegal content'),
      9: trUi('涉政谣言', 'Political misinformation'),
      10: trUi('涉社会事件谣言', 'False claims about public events'),
      12: trUi('虚假不实信息', 'False information'),
      13: trUi('违法信息外链', 'Links to illegal content'),
      0: trUi('其他*', 'Other*'),
    },
  };

  static Map<String, Map<int, String>> get danmakuReport => {
    '': {
      1: trUi('违法违禁', 'Prohibited content'),
      2: trUi('色情低俗', 'Sexual or vulgar content'),
      3: trUi('赌博诈骗', 'Gambling or fraud'),
      4: trUi('人身攻击', 'Personal attacks'),
      5: trUi('侵犯隐私', 'Privacy violation'),
      6: trUi('垃圾广告', 'Spam or advertising'),
      7: trUi('引战', 'Provocation'),
      8: trUi('剧透', 'Spoilers'),
      9: trUi('恶意刷屏', 'Flooding'),
      10: trUi('视频无关', 'Off topic'),
      12: trUi('青少年不良信息', 'Harmful to minors'),
      13: trUi('违法信息外链', 'Links to illegal content'),
      11: trUi('其它*', 'Other*'),
    },
  };
  static bool danmakuReportCheck(int? reasonType) => reasonType == 11;

  static Map<String, Map<int, String>> get liveDanmakuReport => {
    '': {
      1: trUi('违法违规', 'Illegal activity'),
      2: trUi('低俗色情', 'Sexual or vulgar content'),
      3: trUi('垃圾广告', 'Spam or advertising'),
      4: trUi('辱骂引战', 'Abuse or provocation'),
      5: trUi('政治敏感', 'Sensitive political content'),
      6: trUi('青少年不良信息', 'Harmful to minors'),
      0: trUi('其他', 'Other'),
    },
  };
  static bool liveDanmakuReportCheck(int? _) => false;

  static Map<String, Map<int, String>> get imMsgReport => {
    '': {
      1: trUi('色情低俗', 'Sexual or vulgar content'),
      2: trUi('政治敏感', 'Sensitive political content'),
      3: trUi('违法有害', 'Illegal or harmful content'),
      4: trUi('广告骚扰', 'Advertising or harassment'),
      5: trUi('人身攻击', 'Personal attacks'),
      6: trUi('诈骗', 'Fraud'),
      0: trUi('其他问题*', 'Other issue*'),
    },
  };
}
