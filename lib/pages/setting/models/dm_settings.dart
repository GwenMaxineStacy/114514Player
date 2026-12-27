import 'dart:math' show max;

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get dmSettings => [
  SwitchModel(
    title: trUi('弹幕开关', 'Danmaku'),
    subtitle: trUi('是否展示弹幕', 'Show comments over the video'),
    leading: const Icon(CustomIcons.dm_settings),
    setKey: SettingBoxKey.enableShowDanmaku,
    defaultVal: true,
  ),
  if (Pref.showMobileFeatures && PlatformUtils.isMobile) ...[
    SwitchModel(
      title: trUi('启用点击弹幕', 'Interactive danmaku'),
      subtitle: trUi(
        '点击弹幕悬停，支持点赞、复制、举报操作',
        'Tap a comment to pause it and like, copy or report it',
      ),
      leading: Icon(Icons.touch_app_outlined),
      setKey: SettingBoxKey.enableTapDm,
      defaultVal: true,
    ),
    const SwitchModel(
      title: '双指双击开关弹幕',
      subtitle: '播放页双指双击屏幕快捷开启或关闭弹幕',
      leading: Icon(CustomIcons.dm_settings),
      setKey: SettingBoxKey.enableTwoFingerDoubleTapDm,
      defaultVal: true,
    ),
  ],
  NormalModel(
    title: trUi('弹幕行高', 'Danmaku line height'),
    subtitle: trUi('默认1.6', 'Default is 1.6'),
    leading: const Icon(CustomIcons.dm_settings),
    getTrailing: (theme) => Text(
      Pref.danmakuLineHeight.toString(),
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showDmHeightDialog,
  ),
  SwitchModel(
    title: trUi('显示会员彩色弹幕', 'Show colorful Premium danmaku'),
    leading: const Icon(MdiIcons.gradientHorizontal),
    setKey: SettingBoxKey.showVipDanmaku,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('合并弹幕', 'Merge danmaku'),
    subtitle: trUi(
      '合并一段时间内获取到的相同弹幕',
      'Combine identical comments posted close together',
    ),
    leading: const Icon(Icons.merge),
    setKey: SettingBoxKey.mergeDanmaku,
    defaultVal: false,
  ),
];

Future<void> _showDmHeightDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  Future<void> save(double height) async {
    final value = max(1.0, height.toPrecision(1));
    await GStorage.setting.put(SettingBoxKey.danmakuLineHeight, value);
    setState();
  }

  final title = trUi('弹幕行高', 'Danmaku line height');
  String danmakuLineHeight = Pref.danmakuLineHeight.toString();
  if (isTelevision) {
    final height = await TvSettingPage.number<double>(
      context,
      title: title,
      initialValue: danmakuLineHeight,
      decimal: true,
      parse: double.tryParse,
    );
    if (height != null) {
      try {
        await save(height);
      } catch (e) {
        SmartDialog.showToast(e.toString());
      }
    }
    return;
  }
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        initialValue: danmakuLineHeight,
        keyboardType: const .numberWithOptions(decimal: true),
        onChanged: (value) => danmakuLineHeight = value,
        inputFormatters: FilteringText.decimal,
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
              final val = double.parse(danmakuLineHeight);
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
