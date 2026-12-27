import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/modal_bottom_sheet_layout.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/pages/setting/pages/tv_setting_editor.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class PlaySpeedPage extends StatefulWidget {
  const PlaySpeedPage({super.key});

  @override
  State<PlaySpeedPage> createState() => _PlaySpeedPageState();
}

class _PlaySpeedPageState extends State<PlaySpeedPage> {
  late double playSpeedDefault = Pref.playSpeedDefault;
  late double longPressSpeedDefault = Pref.longPressSpeedDefault;
  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  List<({int id, String title, Icon icon})> get sheetMenu => [
    (
      id: 1,
      title: trUi('设置为默认倍速', 'Set as default speed'),
      icon: const Icon(
        Icons.speed,
        size: 21,
      ),
    ),
    (
      id: 2,
      title: trUi('设置为默认长按倍速', 'Set as default hold speed'),
      icon: const Icon(
        Icons.speed_sharp,
        size: 21,
      ),
    ),
    (
      id: -1,
      title: trUi('删除该项', 'Remove this speed'),
      icon: const Icon(
        Icons.delete_outline,
        size: 21,
      ),
    ),
  ];

  Box video = GStorage.video;

  // 添加自定义倍速
  Future<void> onAddSpeed() async {
    if (isTelevision) {
      final speed = await TvSettingPage.number<double>(
        context,
        title: trUi('添加倍速', 'Add speed'),
        decimal: true,
        suffix: '×',
        parse: (text) {
          final value = double.tryParse(text);
          return value != null && value.isFinite && value > 0 ? value : null;
        },
      );
      if (!mounted || speed == null) return;
      if (speedList.contains(speed)) {
        SmartDialog.showToast(trUi('该倍速已存在', 'This speed already exists'));
        return;
      }
      _addSpeed(speed);
      return;
    }
    String initialValue = '';
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(trUi('添加倍速', 'Add speed')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            TextFormField(
              autofocus: true,
              initialValue: initialValue,
              keyboardType: const .numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: trUi('自定义倍速', 'Custom speed'),
                border: const OutlineInputBorder(
                  borderRadius: .all(.circular(6)),
                ),
              ),
              onChanged: (value) => initialValue = value,

              inputFormatters: FilteringText.decimal,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              trUi('取消', 'Cancel'),
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () {
              try {
                final val = double.parse(initialValue);
                if (!val.isFinite || val <= 0) {
                  SmartDialog.showToast(
                    trUi('请输入大于零的倍速', 'Enter a speed greater than zero'),
                  );
                } else if (speedList.contains(val)) {
                  SmartDialog.showToast(
                    trUi('该倍速已存在', 'This speed already exists'),
                  );
                } else {
                  Get.back();
                  _addSpeed(val);
                }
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

  // 设定倍速弹窗
  void showBottomSheet(ThemeData theme, int index) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints(),
      builder: (context) {
        final child = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            ...sheetMenu.map(
              (item) => ListTile(
                autofocus: isTelevision && item.id == 1,
                enabled: enableAutoLongPressSpeed && item.id == 2
                    ? false
                    : true,
                onTap: () {
                  Get.back();
                  menuAction(index, item.id);
                },
                minLeadingWidth: 0,
                iconColor: theme.colorScheme.onSurface,
                leading: item.icon,
                title: Text(
                  item.title,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
            const ViewSafeArea.bottom(minBottom: 25),
          ],
        );
        return ModalBottomSheetLayout.width(child: child);
      },
    );
  }

  void _addSpeed(double value) {
    speedList
      ..add(value)
      ..sort();
    video.put(VideoBoxKey.speedsList, speedList);
    setState(() {});
  }

  void _setDefault(double speed, {required bool longPress}) {
    if (longPress) {
      longPressSpeedDefault = speed;
      video.put(VideoBoxKey.longPressSpeedDefault, speed);
    } else {
      playSpeedDefault = speed;
      video.put(VideoBoxKey.playSpeedDefault, speed);
    }
  }

  bool _canRemove(double speed) =>
      speed != 1 && speed != playSpeedDefault && speed != longPressSpeedDefault;

  void menuAction(int index, int id) {
    double speed = speedList[index];
    if (id == 1 || id == 2) {
      _setDefault(speed, longPress: id == 2);
    } else if (id == -1) {
      if (!_canRemove(speed)) {
        SmartDialog.showToast(
          trUi('不支持删除默认倍速', 'The default speed cannot be removed'),
        );
        return;
      }
      speedList.removeAt(index);
      video.put(VideoBoxKey.speedsList, speedList);
    }
    setState(() {});
  }

  Future<void> _resetSpeeds() async {
    await video.delete(VideoBoxKey.speedsList);
    if (mounted) setState(() => speedList = Pref.speedList);
  }

  Future<void> _chooseTvSpeed(
    String title,
    List<double> choices, {
    double? current,
    required ValueChanged<double> onSelected,
  }) async {
    final speed = await TvSettingPage.choose<double>(
      context,
      title: title,
      current: current ?? choices.first,
      options: [for (final value in choices) (value, '$value×')],
    );
    if (mounted && speed != null) onSelected(speed);
  }

  Widget _tvSpeedRow({required bool longPress}) {
    final title = longPress
        ? trUi('长按确认键倍速', 'Speed while holding OK')
        : trUi('默认播放倍速', 'Default playback speed');
    final current = longPress ? longPressSpeedDefault : playSpeedDefault;
    return ListTile(
      autofocus: longPress || enableAutoLongPressSpeed,
      leading: Icon(longPress ? Icons.fast_forward_outlined : Icons.speed),
      title: Text(title),
      trailing: Text('$current×'),
      onTap: () => _chooseTvSpeed(
        title,
        {...speedList, current}.toList()..sort(),
        current: current,
        onSelected: (value) =>
            setState(() => _setDefault(value, longPress: longPress)),
      ),
    );
  }

  Widget _tvSpeeds() {
    final removable = speedList.where(_canRemove).toList();
    return SimpleScaffold(
      appBar: AppBar(title: Text(trUi('倍速设置', 'Playback speed'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!enableAutoLongPressSpeed) _tvSpeedRow(longPress: true),
              _tvSpeedRow(longPress: false),
              if (Pref.showMobileFeatures)
                SetSwitchItem(
                  title: trUi(
                    '长按时使用当前播放速度的两倍',
                    'Double the current speed while holding',
                  ),
                  setKey: SettingBoxKey.enableAutoLongPressSpeed,
                  defaultVal: enableAutoLongPressSpeed,
                  onChanged: (value) =>
                      setState(() => enableAutoLongPressSpeed = value),
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(trUi('添加倍速', 'Add speed')),
                onTap: onAddSpeed,
              ),
              if (removable.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.remove_circle_outline),
                  title: Text(trUi('删除倍速', 'Remove speed')),
                  onTap: () => _chooseTvSpeed(
                    trUi('删除倍速', 'Remove speed'),
                    removable,
                    onSelected: (value) =>
                        menuAction(speedList.indexOf(value), -1),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.restore),
                title: Text(trUi('重置倍速列表', 'Reset speed list')),
                onTap: _resetSpeeds,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision) return _tvSpeeds();
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(trUi('倍速设置', 'Playback speed')),
        actions: [
          TextButton(
            onPressed: _resetSpeeds,
            child: Text(trUi('重置', 'Reset')),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: ViewSafeArea.horizontal(
        child: ListView(
          padding: .only(
            bottom: MediaQuery.viewPaddingOf(context).bottom + 100,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: 14,
                right: 14,
                top: 6,
                bottom: 0,
              ),
              child: Text(
                trUi(
                  '点击下方按钮设置默认（长按）倍速',
                  'Use the buttons below to set the default playback and hold speeds',
                ),
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            ListTile(
              title: Text(trUi('默认倍速', 'Default speed')),
              subtitle: Text(playSpeedDefault.toString()),
            ),
            SetSwitchItem(
              title: trUi('动态长按倍速', 'Dynamic hold speed'),
              subtitle: trUi(
                '根据默认倍速长按时自动双倍',
                'Double the default speed while holding',
              ),
              setKey: SettingBoxKey.enableAutoLongPressSpeed,
              defaultVal: enableAutoLongPressSpeed,
              onChanged: (val) =>
                  setState(() => enableAutoLongPressSpeed = val),
            ),
            if (!enableAutoLongPressSpeed)
              ListTile(
                title: Text(trUi('默认长按倍速', 'Default hold speed')),
                subtitle: Text(longPressSpeedDefault.toString()),
              ),
            Padding(
              padding: const EdgeInsets.only(
                left: 14,
                right: 14,
                bottom: 10,
                top: 20,
              ),
              child: Row(
                children: [
                  Text(
                    trUi('倍速列表', 'Available speeds'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: onAddSpeed,
                    child: Text(trUi('添加', 'Add')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: 18,
                right: 18,
                bottom: 30,
              ),
              child: Wrap(
                alignment: WrapAlignment.start,
                spacing: 8,
                runSpacing: 2,
                children: List.generate(
                  speedList.length,
                  (index) => FilledButton.tonal(
                    style: FilledButton.styleFrom(tapTargetSize: .padded),
                    onPressed: () => showBottomSheet(theme, index),
                    child: Text(speedList[index].toString()),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
