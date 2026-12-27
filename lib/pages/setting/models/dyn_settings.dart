import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart'
    show DynamicsDataModel, ItemModulesModel;
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get dynSettings => [
  SplitModel(
    normalModel: NormalModel.split(
      title: trUi('检查未读动态', 'Check for unread posts'),
      subtitle: trUi('点击设置检查周期(min)', 'Set the check interval in minutes'),
      leading: const Icon(Icons.notifications_none),
    ),
    switchModel: SwitchModel.split(
      defaultVal: true,
      setKey: SettingBoxKey.checkDynamic,
      onChanged: (value) => Get.find<MainController>().checkDynamic = value,
      onTap: _showDynDialog,
    ),
  ),
  SwitchModel(
    title: trUi('显示动态警告/争议信息', 'Show post warnings and controversy notices'),
    leading: const Icon(Icons.warning_amber_rounded),
    setKey: SettingBoxKey.showDynDispute,
    defaultVal: false,
    onChanged: (val) => ItemModulesModel.showDynDispute = val,
  ),
  getBanWordModel(
    title: trUi('动态关键词过滤', 'Filter posts by keyword'),
    key: SettingBoxKey.banWordForDyn,
    onChanged: (value) {
      DynamicsDataModel.banWordForDyn = value;
      DynamicsDataModel.enableFilter = value.pattern.isNotEmpty;
    },
  ),
  SwitchModel(
    title: trUi('发布/转发动态反诈', 'Verify post visibility'),
    subtitle: trUi(
      '发布/转发动态后检查动态是否可见',
      'Check whether others can see your posts and reposts',
    ),
    leading: const Icon(CustomIcons.shield_published),
    setKey: SettingBoxKey.enableCreateDynAntifraud,
    defaultVal: false,
  ),
  SwitchModel(
    title: trUi('屏蔽带货动态', 'Hide shopping posts'),
    leading: const Icon(CustomIcons.shopping_bag_not_interested),
    setKey: SettingBoxKey.antiGoodsDyn,
    defaultVal: false,
    onChanged: (value) => DynamicsDataModel.antiGoodsDyn = value,
  ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi(
        '动态/专栏详情页展示底部操作栏',
        'Show bottom action bar on posts and articles',
      ),
      leading: const Icon(Icons.more_horiz),
      setKey: SettingBoxKey.showDynActionBar,
      defaultVal: true,
    ),
  PopupModel(
    title: trUi('动态展示', 'Feed view'),
    leading: const Icon(Icons.dynamic_feed_rounded),
    value: () => Pref.defaultDynamicType,
    items: DynamicsTabType.values.take(4),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.defaultDynamicType, value.index)
        .whenComplete(setState),
  ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('显示动态互动内容', 'Show interactions on posts'),
      subtitle: trUi(
        '开启后则在动态卡片底部显示互动内容（如关注的人点赞、热评等）',
        'Show likes from people you follow, top comments and other activity below each post',
      ),
      leading: const Icon(Icons.quickreply_outlined),
      setKey: SettingBoxKey.showDynInteraction,
      defaultVal: true,
      onChanged: (val) => ItemModulesModel.showDynInteraction = val,
    ),
];

Future<void> _showDynDialog(BuildContext context) async {
  void save(int minutes) {
    GStorage.setting.put(SettingBoxKey.dynamicPeriod, minutes);
    Get.find<MainController>().dynamicPeriod = minutes * 60 * 1000;
  }

  final title = trUi('检查周期', 'Check interval');
  String dynamicPeriod = Pref.dynamicPeriod.toString();
  if (isTelevision) {
    final minutes = await TvSettingPage.number<int>(
      context,
      title: title,
      initialValue: dynamicPeriod,
      suffix: 'min',
      parse: int.tryParse,
    );
    if (minutes != null) {
      try {
        save(minutes);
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
        initialValue: dynamicPeriod,
        keyboardType: TextInputType.number,
        onChanged: (value) => dynamicPeriod = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(suffixText: 'min'),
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
              final val = int.parse(dynamicPeriod);
              Get.back();
              save(val);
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
