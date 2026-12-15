import 'package:PiliPlus/models/common/fav_order_type.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/data.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/pages/common/search/common_search_page.dart';
import 'package:PiliPlus/pages/dynamics_create/tv_form_focus.dart';
import 'package:PiliPlus/pages/fav_detail/controller.dart' show FavOrderLabel;
import 'package:PiliPlus/pages/fav_detail/widget/fav_video_card.dart';
import 'package:PiliPlus/pages/fav_search/controller.dart';
import 'package:PiliPlus/pages/main/tv_browse_focus.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavSearchPage extends StatefulWidget {
  const FavSearchPage({super.key});

  @override
  State<FavSearchPage> createState() => _FavSearchPageState();
}

class _FavSearchPageState
    extends
        CommonSearchPageState<FavSearchPage, FavDetailData, FavDetailItemModel>
    with GridMixin {
  @override
  final FavSearchController controller = Get.put(
    FavSearchController(),
    tag: Utils.generateRandomString(8),
  );

  @override
  Widget build(BuildContext context) {
    final page = super.build(context);
    if (!isTelevision) return page;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        final field = controller.focusNode;
        if (!field.hasPrimaryFocus || event is KeyUpEvent) return .ignored;
        final value = controller.editController.value;
        if (!value.composing.isCollapsed) return .ignored;
        if (event.logicalKey == .arrowRight &&
            value.selection.isCollapsed &&
            value.selection.end == value.text.length) {
          return field.focusInDirection(.right) ? .handled : .ignored;
        }
        if (event.logicalKey == .arrowDown) {
          return field.focusInDirection(.down) ? .handled : .ignored;
        }
        return .ignored;
      },
      child: page.withBrowseFocus(priority: favVideoPriority),
    );
  }

  @override
  List<Widget>? get multiSelectActions {
    final btnStyle = TextButton.styleFrom(visualDensity: .compact);
    final textStyle = TextStyle(
      color: ColorScheme.of(context).onSurfaceVariant,
    );
    return [
      TextButton(
        style: btnStyle,
        onPressed: () => RequestUtils.onCopyOrMove<FavDetailItemModel>(
          context: context,
          isCopy: true,
          ctr: controller,
          mediaId: controller.mediaId,
          mid: Accounts.main.mid,
        ),
        child: Text(trUi('复制', 'Copy'), style: textStyle),
      ),
      TextButton(
        style: btnStyle,
        onPressed: () => RequestUtils.onCopyOrMove<FavDetailItemModel>(
          context: context,
          isCopy: false,
          ctr: controller,
          mediaId: controller.mediaId,
          mid: Accounts.main.mid,
        ),
        child: Text(trUi('移动', 'Move'), style: textStyle),
      ),
    ];
  }

  @override
  List<Widget>? get extraActions => [
    Obx(
      () {
        return PopupMenuButton<FavOrderType>(
          icon: Icon(Icons.sort, key: controller.sortIconKey),
          requestFocus: isTelevision,
          initialValue: controller.order.value,
          tooltip: trUi('排序方式', 'Sort by'),
          onSelected: (value) => controller
            ..order.value = value
            ..onReload(),
          itemBuilder: (context) => FavOrderType.values
              .map(
                (e) => formMenuItem(
                  value: e,
                  selected: controller.order.value,
                  child: Text(e.displayLabel),
                ),
              )
              .toList(),
        );
      },
    ),
  ];

  @override
  Widget buildList(List<FavDetailItemModel> list) {
    return SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemBuilder: (context, index) {
        if (index == list.length - 1) {
          controller.onLoadMore();
        }
        final item = list[index];
        return FavVideoCardH(
          item: item,
          index: index,
          ctr: controller,
        );
      },
      itemCount: list.length,
    );
  }
}
