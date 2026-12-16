import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/pages/setting/pages/tv_setting_editor.dart';
import 'package:PiliPlus/pages/setting/widgets/normal_item.dart';
import 'package:PiliPlus/pages/setting/widgets/popup_item.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide PopupMenuItemSelected;

export 'package:PiliPlus/pages/setting/pages/tv_setting_editor.dart';

@immutable
sealed class SettingsModel {
  final String? subtitle;
  final Widget? leading;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;

  String? get title;
  Widget get widget;
  String get effectiveTitle;
  String? get effectiveSubtitle;

  const SettingsModel({
    this.subtitle,
    this.leading,
    this.contentPadding,
    this.titleStyle,
  });
}

class SplitModel extends SettingsModel {
  const SplitModel({
    super.contentPadding,
    super.titleStyle,
    required this.normalModel,
    required this.switchModel,
  });

  @override
  String? get effectiveSubtitle => normalModel.effectiveSubtitle;

  @override
  String get effectiveTitle => normalModel.effectiveTitle;

  @override
  String? get title => normalModel.title;

  final NormalModel normalModel;

  final SwitchModel switchModel;

  @override
  Widget get widget => SetSwitchItem(
    title: effectiveTitle,
    subtitle: effectiveSubtitle,
    setKey: switchModel.setKey,
    defaultVal: switchModel.defaultVal,
    onChanged: switchModel.onChanged,
    needReboot: switchModel.needReboot,
    leading: normalModel.leading,
    onTap: switchModel.onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
    isSplit: true,
  );
}

class PopupModel<T extends EnumWithLabel> extends SettingsModel {
  const PopupModel({
    required this.title,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    required this.value,
    required this.items,
    required this.onSelected,
  });

  @override
  String? get effectiveSubtitle => null;

  @override
  String get effectiveTitle => title;

  @override
  final String title;

  final ValueGetter<T> value;
  final Iterable<T> items;
  final PopupMenuItemSelected<T> onSelected;

  @override
  Widget get widget => PopupListTile<T>(
    safeArea: false,
    leading: leading,
    title: Text(title),
    value: () {
      final v = value();
      return (v, settingLabel(v.label));
    },
    itemBuilder: (_) => items
        .map(
          (item) =>
              PopupMenuItem(value: item, child: Text(settingLabel(item.label))),
        )
        .toList(),
    onSelected: onSelected,
  );
}

class NormalModel extends SettingsModel {
  @override
  final String? title;
  final ValueGetter<String>? getTitle;
  final ValueGetter<String>? getSubtitle;
  final Widget Function(ThemeData theme)? getTrailing;
  final void Function(BuildContext context, VoidCallback setState)? onTap;

  const NormalModel({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    this.title,
    this.getTitle,
    this.getSubtitle,
    this.getTrailing,
    this.onTap,
  }) : assert(title != null || getTitle != null);

  const NormalModel.split({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    this.title,
    this.getTitle,
    this.getSubtitle,
    this.getTrailing,
  }) : onTap = null,
       assert(title != null || getTitle != null);

  @override
  String get effectiveTitle => title ?? getTitle!();
  @override
  String? get effectiveSubtitle => subtitle ?? getSubtitle?.call();

  @override
  Widget get widget => NormalItem(
    title: title,
    getTitle: getTitle,
    subtitle: subtitle,
    getSubtitle: getSubtitle,
    leading: leading,
    getTrailing: getTrailing,
    onTap: onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
  );
}

class SwitchModel extends SettingsModel {
  @override
  final String? title;
  final String setKey;
  final bool defaultVal;
  final ValueChanged<bool>? onChanged;
  final bool needReboot;
  final void Function(BuildContext context)? onTap;

  const SwitchModel({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    required String this.title,
    required this.setKey,
    this.defaultVal = false,
    this.onChanged,
    this.needReboot = false,
    this.onTap,
  });

  const SwitchModel.split({
    required this.setKey,
    this.defaultVal = false,
    this.needReboot = false,
    this.onChanged,
    this.onTap,
  }) : title = null;

  @override
  String get effectiveTitle => title!;
  @override
  String? get effectiveSubtitle => subtitle;

  @override
  Widget get widget => SetSwitchItem(
    title: title!,
    subtitle: subtitle,
    setKey: setKey,
    defaultVal: defaultVal,
    onChanged: onChanged,
    needReboot: needReboot,
    leading: leading,
    onTap: onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
  );
}

SettingsModel getBanWordModel({
  required String title,
  required String key,
  required ValueChanged<RegExp> onChanged,
  String? banScope,
}) {
  String banWord = GStorage.setting.get(key, defaultValue: '');
  return NormalModel(
    leading: const Icon(Icons.filter_alt_outlined),
    title: title,
    getSubtitle: () {
      final subtitle = banWord.isEmpty ? trUi("点击添加", 'Tap to add') : banWord;
      if (banScope != null) {
        return trUi(
          '作用域: $banScope\n$subtitle',
          'Applies to: $banScope\n$subtitle',
        );
      }
      return subtitle;
    },
    onTap: (context, setState) async {
      String editValue = banWord;
      void save(RegExp pattern) {
        banWord = pattern.pattern;
        setState();
        onChanged(pattern);
        SmartDialog.showToast(trUi('已保存', 'Saved'));
        GStorage.setting.put(key, banWord);
      }

      final help = trUi(
        '使用|隔开，如：尝试|测试',
        'Separate terms with |, for example: sample|test',
      );
      if (isTelevision) {
        final pattern = await TvSettingPage.edit<RegExp>(
          context,
          title: title,
          readValue: () => RegExp(editValue, caseSensitive: false),
          fields: TextFormField(
            autofocus: true,
            initialValue: editValue,
            textInputAction: TextInputAction.newline,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(helperText: help, helperMaxLines: 3),
            onChanged: (value) => editValue = value,
            validator: (value) {
              try {
                RegExp(value ?? '', caseSensitive: false);
                return null;
              } on FormatException {
                return trUi('正则表达式无效', 'Invalid regular expression');
              }
            },
          ),
        );
        if (pattern != null) save(pattern);
        return;
      }
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          constraints: Style.dialogFixedConstraints,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(help),
              TextFormField(
                autofocus: true,
                initialValue: editValue,
                textInputAction: TextInputAction.newline,
                minLines: 1,
                maxLines: 4,
                onChanged: (value) => editValue = value,
              ),
            ],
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
              child: Text(trUi('保存', 'Save')),
              onPressed: () {
                Get.back();
                save(RegExp(editValue, caseSensitive: false));
              },
            ),
          ],
        ),
      );
    },
  );
}

SettingsModel getVideoFilterSelectModel({
  required String title,
  String? subtitle,
  String? suffix,
  required String key,
  required List<int> values,
  int defaultValue = 0,
  bool isFilter = true,
  String? filterScope,
  ValueChanged<int>? onChanged,
}) {
  assert(!isFilter || onChanged != null);
  int value = GStorage.setting.get(key, defaultValue: defaultValue);
  return NormalModel(
    title: trUi(
      '$title${isFilter ? '过滤' : ''}',
      '$title${isFilter ? ' filter' : ''}',
    ),
    leading: const Icon(Icons.timelapse_outlined),
    subtitle: subtitle,
    getSubtitle: subtitle == null
        ? () {
            if (isFilter) {
              final subtitle = trUi(
                '过滤掉$title小于「$value${suffix ?? ""}」的视频',
                'Hide videos with $title below $value${suffix ?? ""}',
              );
              if (filterScope != null) {
                return trUi(
                  '作用域: $filterScope\n$subtitle',
                  'Applies to: $filterScope\n$subtitle',
                );
              }
              return subtitle;
            }
            return trUi(
              '当前$title:「$value${suffix ?? ""}」',
              'Current $title: $value${suffix ?? ""}',
            );
          }
        : null,
    onTap: (context, setState) async {
      final heading = trUi(
        '选择$title${isFilter ? '（0即不过滤）' : ''}',
        'Select $title${isFilter ? ' (0 disables filtering)' : ''}',
      );
      final choices = {...values, value}.toList()..sort();
      final options = [
        for (final e in choices) (e, suffix == null ? '$e' : '$e $suffix'),
        (-1, trUi('自定义', 'Custom')),
      ];
      var result = isTelevision
          ? await TvSettingPage.choose<int>(
              context,
              title: heading,
              current: value,
              options: options,
            )
          : await showDialog<int>(
              context: context,
              builder: (context) => SelectDialog<int>(
                title: heading,
                value: value,
                values: options,
              ),
            );
      if (result == -1 && context.mounted) {
        if (isTelevision) {
          result = await TvSettingPage.number<int>(
            context,
            title: trUi('自定义$title', 'Custom $title'),
            parse: int.tryParse,
            suffix: suffix,
          );
        } else {
          String valueStr = '';
          await showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(trUi('自定义$title', 'Custom $title')),
              content: TextField(
                autofocus: true,
                onChanged: (value) => valueStr = value,
                keyboardType: TextInputType.number,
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
                  onPressed: () {
                    try {
                      result = int.parse(valueStr);
                      Get.back();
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
      }
      if (result == null || result == -1) return;
      value = result!;
      setState();
      onChanged?.call(value);
      GStorage.setting.put(key, value);
    },
  );
}
