import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/reorder_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class BarSetPage extends StatefulWidget {
  const BarSetPage({super.key});

  @override
  State<BarSetPage> createState() => _BarSetPageState();
}

class _BarSetPageState extends State<BarSetPage> with ReorderMixin {
  late final String key;
  late final String title;
  late final List<Pair<EnumWithLabel, bool>> list;
  late EdgeInsets padding;

  @override
  void initState() {
    super.initState();
    final Map<String, dynamic> args = Get.arguments;
    key = args['key'];
    title = args['title'];
    final List? cache = GStorage.setting.get(key);
    list = (args['defaultBars'] as List<EnumWithLabel>)
        .map((e) => Pair(first: e, second: cache?.contains(e.index) ?? true))
        .toList();
    if (cache != null && cache.isNotEmpty) {
      final cacheIndex = {for (int i = 0; i < cache.length; i++) cache[i]: i};
      list.sort((a, b) {
        final indexA = cacheIndex[a.first.index] ?? cacheIndex.length;
        final indexB = cacheIndex[b.first.index] ?? cacheIndex.length;
        return indexA.compareTo(indexB);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final viewPad = MediaQuery.viewPaddingOf(context);
    padding = .only(top: 10, right: viewPad.right + 34, bottom: viewPad.bottom);
  }

  void saveEdit() {
    GStorage.setting.put(
      key,
      list.where((e) => e.second).map((e) => e.first.index).toList(),
    );
    SmartDialog.showToast(
      trUi('保存成功，下次启动时生效', 'Saved. Changes take effect on next launch.'),
    );
  }

  void onReset() {
    Get.back();
    GStorage.setting.delete(key);
    SmartDialog.showToast(
      trUi('重置成功，下次启动时生效', 'Reset. Changes take effect on next launch.'),
    );
  }

  void onReorderItem(int oldIndex, int newIndex) {
    list.insert(newIndex, list.removeAt(oldIndex));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(trUi('$title编辑', 'Edit $title')),
        actions: [
          TextButton(onPressed: onReset, child: Text(trUi('重置', 'Reset'))),
          TextButton(onPressed: saveEdit, child: Text(trUi('保存', 'Save'))),
          const SizedBox(width: 12),
        ],
      ),
      body: ReorderableListView(
        onReorderItem: onReorderItem,
        buildDefaultDragHandles: !isTelevision,
        proxyDecorator: proxyDecorator,
        footer: isTelevision
            ? null
            : Padding(
                padding: padding,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(trUi('*长按拖动排序', 'Touch and hold to reorder')),
                ),
              ),
        children: list.indexed.map(
          (entry) {
            final (index, e) = entry;
            final tile = CheckboxListTile(
              key: ValueKey(e.hashCode),
              value: e.second,
              onChanged: (bool? value) {
                e.second = value!;
                setState(() {});
              },
              title: Text(settingLabel(e.first.label)),
              secondary: isTelevision
                  ? null
                  : const Icon(Icons.drag_indicator_rounded),
            );
            if (!isTelevision) return tile;
            return Row(
              key: tile.key,
              children: [
                Expanded(child: tile),
                remoteReorderButtons(
                  index: index,
                  count: list.length,
                  onMove: onReorderItem,
                ),
              ],
            );
          },
        ).toList(),
      ),
    );
  }
}
