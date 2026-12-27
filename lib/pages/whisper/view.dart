import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart' show ThreeDotItem;
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart';
import 'package:PiliPlus/pages/whisper/controller.dart';
import 'package:PiliPlus/pages/whisper/widgets/session_list.dart';
import 'package:PiliPlus/pages/whisper_settings/labels.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/extension/three_dot_ext.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class WhisperPage extends StatefulWidget {
  const WhisperPage({super.key});

  @override
  State<WhisperPage> createState() => _WhisperPageState();
}

class _WhisperPageState extends State<WhisperPage> {
  final _controller = Get.put(WhisperController());
  late ThemeData theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void openFans() => Get.toNamed(
      '/webview',
      parameters: {
        'url':
            'https://www.bilibili.com/h5/follow/newFans?navhide=1&${ThemeUtils.themeUrl(theme.isDark)}',
      },
    );
    if (isTelevision) {
      return WhisperSessionList(
        controller: _controller,
        menu: _controller.threeDotItems,
        title: trUi('消息', 'Messages'),
        actions: [
          for (final (index, item) in _controller.msgFeedTopItems.indexed)
            TextButton.icon(
              onPressed: () => _openEntry(index),
              icon: Obx(() {
                final count = _controller.unreadCounts[index];
                return Badge.count(
                  count: count,
                  isLabelVisible: count > 0,
                  child: Icon(item.icon),
                );
              }),
              label: Text(item.name),
            ),
          TextButton.icon(
            onPressed: openFans,
            icon: const Icon(Icons.account_circle_outlined),
            label: Text(trUi('新增粉丝', 'New followers')),
          ),
          Obx(
            () => Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                for (final item
                    in _controller.outsideItem.value ?? const <ThreeDotItem>[])
                  TextButton.icon(
                    onPressed: () => item.type.action(
                      context: context,
                      controller: _controller,
                      item: item,
                    ),
                    icon: item.type.icon,
                    label: Text(messageSettingLabel(item.title)),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(trUi('消息', 'Messages')),
        actions: [
          IconButton(
            tooltip: trUi('新增粉丝', 'New followers'),
            onPressed: openFans,
            icon: const Icon(Icons.account_circle_outlined),
          ),
          Obx(() {
            final outsideItem = _controller.outsideItem.value;
            if (outsideItem != null && outsideItem.isNotEmpty) {
              return Row(
                mainAxisSize: .min,
                children: outsideItem.map((e) {
                  return IconButton(
                    tooltip: e.hasTitle() ? messageSettingLabel(e.title) : null,
                    onPressed: () => e.type.action(
                      context: context,
                      controller: _controller,
                      item: e,
                    ),
                    icon: e.type.icon,
                  );
                }).toList(),
              );
            }
            return const SizedBox.shrink();
          }),
          Obx(() {
            final threeDotItems = _controller.threeDotItems.value;
            if (threeDotItems != null && threeDotItems.isNotEmpty) {
              return PopupMenuButton(
                itemBuilder: (context) {
                  return threeDotItems
                      .map(
                        (e) => PopupMenuItem(
                          onTap: () => e.type.action(
                            context: context,
                            controller: _controller,
                            item: e,
                          ),
                          child: Row(
                            children: [
                              e.type.icon,
                              Text('  ${messageSettingLabel(e.title)}'),
                            ],
                          ),
                        ),
                      )
                      .toList();
                },
              );
            }
            return const SizedBox.shrink();
          }),
          const SizedBox(width: 5),
        ],
      ),
      body: WhisperSessionList(
        controller: _controller,
        menu: _controller.threeDotItems,
        title: trUi('消息', 'Messages'),
        header: _buildTopItems(),
      ),
    );
  }

  void _openEntry(int index) {
    final item = _controller.msgFeedTopItems[index];
    if (!item.enabled) {
      SmartDialog.showToast(trUi('已禁用', 'Disabled'));
      return;
    }
    _controller.unreadCounts[index] = 0;
    Get.toNamed(item.route);
  }

  Widget _buildTopItems() {
    return ViewSliverSafeArea.horizontal(
      sliver: SliverToBoxAdapter(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(_controller.msgFeedTopItems.length, (index) {
            final item = _controller.msgFeedTopItems[index];
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Obx(
                      () {
                        final count = _controller.unreadCounts[index];
                        return Badge(
                          isLabelVisible: count > 0,
                          label: Text(" $count "),
                          alignment: Alignment.topRight,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: .circle,
                              color: theme.colorScheme.onInverseSurface,
                            ),
                            child: Icon(
                              item.icon,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.name,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              onTap: () => _openEntry(index),
            );
          }),
        ),
      ),
    );
  }
}
