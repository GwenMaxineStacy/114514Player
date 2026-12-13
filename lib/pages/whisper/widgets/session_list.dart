import 'package:PiliPlus/common/skeleton/whisper_item.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart' show ThreeDotItem;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_whisper_controller.dart';
import 'package:PiliPlus/pages/whisper/widgets/item.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/utils/extension/three_dot_ext.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class WhisperSessionList extends StatelessWidget {
  const WhisperSessionList({
    super.key,
    required this.controller,
    required this.menu,
    required this.title,
    this.actions = const [],
    this.header,
  });

  final CommonWhisperController controller;
  final Rx<List<ThreeDotItem>?> menu;
  final String title;
  final List<Widget> actions;
  final Widget? header;

  List<Widget> _options(BuildContext context, {bool autofocus = false}) => [
    for (final (index, item) in (menu.value ?? const <ThreeDotItem>[]).indexed)
      DialogOption(
        onPressed: () {
          Navigator.pop(context);
          item.type.action(
            context: context,
            controller: controller,
            item: item,
          );
        },
        child: Row(
          children: [
            autofocus && index == 0
                ? tvMenuAutofocus(item.type.icon)
                : item.type.icon,
            const SizedBox(width: 12),
            Flexible(child: Text(item.title)),
          ],
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final state = controller.loadingState.value;
      final list = refreshIndicator(
        onRefresh: controller.onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ?header,
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: isTelevision
                    ? 8
                    : MediaQuery.viewPaddingOf(context).bottom + 100,
              ),
              sliver: _sessions(context),
            ),
          ],
        ),
      );
      if (!isTelevision) return list;
      return TvContextMenu(
        openMenu: () {
          final options = _options(context, autofocus: true);
          if (options.isEmpty) return;
          showDialog(
            context: context,
            builder: (_) => SimpleDialog(
              title: Text(title),
              children: options,
            ),
          );
        },
        child: TvMessageColumns(
          title: title,
          actions: actions,
          hasItems: state is Loading
              ? null
              : state.dataOrNull?.isNotEmpty == true,
          body: list,
        ),
      );
    });
  }

  Widget _sessions(BuildContext context) {
    final state = controller.loadingState.value;
    if (state is Loading) {
      return const SliverPrototypeExtentList(
        prototypeItem: WhisperItemSkeleton(),
        delegate: SliverSingleChildDelegate(
          count: 12,
          child: WhisperItemSkeleton(),
        ),
      );
    }
    final sessions = state.dataOrNull;
    if (sessions == null || sessions.isEmpty) {
      return HttpError(
        errMsg: state is Error ? state.errMsg : null,
        onReload: controller.onReload,
      );
    }
    final divider = Divider(
      indent: 72,
      endIndent: 20,
      height: 0,
      color: Colors.grey.withValues(alpha: 0.1),
    );
    return SliverList.separated(
      itemCount: sessions.length,
      itemBuilder: (context, index) {
        if (index == sessions.length - 1) controller.onLoadMore();
        final item = sessions[index];
        return WhisperSessionItem(
          item: item,
          pageOptions: () => _options(context),
          onSetTop: (isTop, id) => controller.onSetTop(item, index, isTop, id),
          onSetMute: (isMuted, talkerUid) =>
              controller.onSetMute(item, isMuted, talkerUid),
          onRemove: (talkerId) => controller.onRemove(index, talkerId),
        );
      },
      separatorBuilder: (context, index) =>
          isTelevision ? const SizedBox.shrink() : divider,
    );
  }
}
