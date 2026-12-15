import 'package:PiliPlus/models_new/live/live_config_plugs/data.dart';
import 'package:PiliPlus/pages/fans_medal/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

mixin MedalSettingMixin<T extends StatefulWidget> on State<T> {
  FansMedalController get medalController;
  ThemeData? get pageTheme => null;

  Future<void> showMedalSettingDialog() async {
    if (medalController.config == null) {
      final res = await medalController.getConfigPlus();
      if (!res || !mounted) return;
    }
    final config = medalController.config!;
    showDialog(
      context: context,
      builder: (context) {
        void onChanged(String key, bool value) => medalController
            .setConfigPlus(key: key, status: !value)
            .then((success) {
              if (success && context.mounted) {
                (context as Element).markNeedsBuild();
              }
            });

        final child = SimpleDialog(
          clipBehavior: .hardEdge,
          title: Text(trUi('展示设置', 'Display settings')),
          children: [
            SwitchListTile(
              dense: true,
              controlAffinity: .trailing,
              title: Text(
                trUi(
                  '个人空间公开显示佩戴的粉丝勋章',
                  'Show my active fan badge on my profile',
                ),
                style: const TextStyle(fontSize: 14),
              ),
              value: !config.closeSpaceMedal,
              onChanged: (value) =>
                  onChanged(ConfigPlusData.kCloseSpaceMedalKey, value),
            ),
            SwitchListTile(
              dense: true,
              controlAffinity: .trailing,
              title: Text(
                trUi(
                  '勋章墙公开显示所有的粉丝勋章',
                  'Show all my fan badges on my badge wall',
                ),
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Text(
                trUi(
                  '关闭后，勋章墙仅显示佩戴中的勋章',
                  'When off, only your active badge is visible.',
                ),
              ),
              value: !config.closeSpaceMedal && !config.onlyShowWearing,
              onChanged: (value) => !config.closeSpaceMedal
                  ? onChanged(ConfigPlusData.kOnlyShowWearingKey, value)
                  : SmartDialog.showToast(
                      trUi(
                        '需先开启"个人空间公开显示佩戴的粉丝勋章"',
                        'Show your active badge on your profile first.',
                      ),
                    ),
            ),
          ],
        );
        final theme = pageTheme;
        if (theme != null) {
          return Theme(data: theme, child: child);
        }
        return child;
      },
    );
  }
}
