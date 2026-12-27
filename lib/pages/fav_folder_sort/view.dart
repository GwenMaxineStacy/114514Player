import 'package:PiliPlus/common/widgets/reorder_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/fav/video/controller.dart';
import 'package:PiliPlus/pages/fav/video/widgets/item.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavFolderSortPage extends StatefulWidget {
  const FavFolderSortPage({super.key, required this.favController});

  final FavController favController;

  @override
  State<FavFolderSortPage> createState() => _FavFolderSortPageState();
}

class _FavFolderSortPageState extends State<FavFolderSortPage>
    with ReorderMixin {
  FavController get _favController => widget.favController;

  late List<FavFolderInfo> sortList = List<FavFolderInfo>.from(
    _favController.loadingState.value.data!,
  );

  late EdgeInsets padding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    padding =
        MediaQuery.viewPaddingOf(context).copyWith(top: 0) +
        const .only(bottom: 100);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(trUi('收藏夹排序', 'Reorder folders')),
        actions: [
          TextButton(
            onPressed: () async {
              final res = await FavHttp.sortFavFolder(
                sort: sortList.map((item) => item.id).join(','),
              );
              if (res.isSuccess) {
                SmartDialog.showToast(trUi('排序完成', 'Order saved'));
                _favController.loadingState.value = Success(sortList);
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
        ],
      ),
      body: _buildBody,
    );
  }

  void onReorderItem(int oldIndex, int newIndex) {
    if (oldIndex == 0 || newIndex == 0) {
      SmartDialog.showToast(
        trUi('默认收藏夹不支持排序', 'The default folder cannot be moved.'),
      );
      return;
    }

    sortList.insert(newIndex, sortList.removeAt(oldIndex));

    setState(() {});
  }

  Widget get _buildBody {
    return ReorderableListView.builder(
      onReorderItem: onReorderItem,
      buildDefaultDragHandles: !isTelevision,
      proxyDecorator: proxyDecorator,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: sortList.length,
      padding: padding,
      itemBuilder: (context, index) {
        final item = sortList[index];
        final key = item.id.toString();
        final card = SizedBox(
          key: Key(key),
          height: 110,
          child: FavVideoItem(
            heroTag: key,
            item: item,
            onLongPress: index == 0
                ? () => SmartDialog.showToast(
                    trUi('默认收藏夹不支持排序', 'The default folder cannot be moved.'),
                  )
                : null,
          ),
        );
        if (!isTelevision) return card;
        return Row(
          key: card.key,
          children: [
            Expanded(child: card),
            remoteReorderButtons(
              index: index,
              count: sortList.length,
              onMove: onReorderItem,
              firstMovable: 1,
            ),
          ],
        );
      },
    );
  }
}
