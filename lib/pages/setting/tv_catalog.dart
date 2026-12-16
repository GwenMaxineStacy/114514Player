import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/language_dialog.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/pages/tv_diagnostics.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart';

String tvCategoryTitle(SettingType type) => switch (type) {
  .videoSetting => trUi('网络与 CDN', 'Network & CDN'),
  .extraSetting => trUi('搜索与互动', 'Search & activity'),
  .styleSetting => trUi('显示与主题', 'Display & theme'),
  _ => type.title,
};

NormalModel get diagnosticsSetting => NormalModel(
  title: trUi('设备诊断', 'Diagnostics'),
  leading: const Icon(Icons.monitor_heart_outlined),
  onTap: (context, _) => showTvDiagnostics(context),
);

List<SettingsModel> get tvSearchSettings => [
  NormalModel(
    title: trUi('语言', 'Language'),
    subtitle: '简体中文 · English',
    leading: const Icon(Icons.language),
    onTap: (context, _) => showLanguagePicker(context),
  ),
  diagnosticsSetting,
  for (final type in SettingType.values)
    if (type != SettingType.webdavSetting && type != SettingType.about)
      ...type.settings,
];
