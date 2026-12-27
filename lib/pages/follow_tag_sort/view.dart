import 'package:PiliPlus/common/widgets/reorder_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/member/tags.dart';
import 'package:PiliPlus/pages/follow/controller.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FollowTagSortPage extends StatefulWidget {
  const FollowTagSortPage({super.key, required this.controller});

  final FollowController controller;

  @override
  State<FollowTagSortPage> createState() => _FollowTagSortPageState();
}

class _FollowTagSortPageState extends State<FollowTagSortPage>
    with ReorderMixin {
  final List<MemberTagItemModel> _defTags = <MemberTagItemModel>[];
  final List<MemberTagItemModel> _customTags = <MemberTagItemModel>[];

  late EdgeInsets padding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    padding = .only(bottom: MediaQuery.viewPaddingOf(context).bottom + 100);
  }

  @override
  void initState() {
    super.initState();
    for (final e in widget.controller.tabs) {
      if (BiliUtils.isCustomFollowTag(e.tagid)) {
        _customTags.add(e);
      } else {
        _defTags.add(e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(trUi('关注分组排序', 'Reorder following groups')),
        actions: _customTags.isNotEmpty
            ? [
                TextButton(
                  onPressed: () async {
                    final res = await FollowHttp.sortFollowTag(
                      tagids: _customTags.map((e) => e.tagid).join(','),
                    );
                    if (res.isSuccess) {
                      SmartDialog.showToast(trUi('排序完成', 'Order saved'));
                      final tabs = _defTags + _customTags;
                      widget.controller
                        ..tabs.value = tabs
                        ..onInitTab()
                        ..followState.value = Success(tabs.hashCode);
                      if (mounted) {
                        Get.back();
                      }
                    } else {
                      res.toast();
                    }
                  },
                  child: Text(trUi('完成', 'Done')),
                ),
                const SizedBox(width: 16),
              ]
            : null,
      ),
      body: _buildBody,
    );
  }

  void onReorderItem(int oldIndex, int newIndex) {
    _customTags.insert(newIndex, _customTags.removeAt(oldIndex));
    setState(() {});
  }

  Widget get _buildBody {
    return ReorderableListView.builder(
      onReorderItem: onReorderItem,
      buildDefaultDragHandles: !isTelevision,
      proxyDecorator: proxyDecorator,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      header: Column(
        children: _defTags.map((e) => _buildItem(e, enabled: false)).toList(),
      ),
      itemCount: _customTags.length,
      itemBuilder: (context, index) {
        return _buildItem(_customTags[index], index: index);
      },
    );
  }

  Widget _buildItem(
    MemberTagItemModel item, {
    bool enabled = true,
    int? index,
  }) {
    return ListTile(
      textColor: enabled ? null : scheme.outline,
      key: ValueKey(item.tagid),
      leading: enabled
          ? const Icon(Icons.group_outlined)
          : Icon(
              size: 23,
              Icons.lock_outline,
              color: scheme.outline,
            ),
      trailing: isTelevision && index != null
          ? remoteReorderButtons(
              index: index,
              count: _customTags.length,
              onMove: onReorderItem,
            )
          : null,
      minLeadingWidth: 0,
      title: Text('${item.displayName} (${item.count})'),
      subtitle: item.tip?.isNotEmpty == true ? Text(item.tip!) : null,
    );
  }
}
