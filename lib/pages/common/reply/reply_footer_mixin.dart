import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show FoldCard;
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/common/reply/fold/reply_fold_mixin.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart';

class ReplyFoldButton extends StatelessWidget {
  const ReplyFoldButton({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: SizedBox(
      width: .infinity,
      child: Padding(
        padding: const .symmetric(vertical: 12),
        child: Text(
          label,
          textAlign: .center,
          style: TextStyle(fontSize: 12, color: color),
        ),
      ),
    ),
  );
}

mixin ReplyFooterMixin<T extends StatefulWidget, R> on State<T> {
  late EdgeInsets padding;
  ColorScheme get colorScheme;
  BaseReplyFoldMixin<R> get controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    padding = MediaQuery.viewPaddingOf(context);
  }

  Widget buildFooter() {
    final fold = controller.foldCard;
    if (fold != null) return _buildFoldItem(fold);

    if (controller.isEnd) return buildEndItem();
    if (controller.loadMoreFailed) {
      return ReplyFoldButton(
        label: trUi('加载失败，点击重试', 'Could not load. Try again'),
        color: colorScheme.primary,
        onTap: controller.onLoadMore,
      );
    }
    controller.onLoadMore();
    return buildEndItem();
  }

  Widget _buildFoldItem(FoldCard fold) {
    return Container(
      height: 125,
      alignment: .topCenter,
      margin: .only(bottom: padding.bottom),
      child: Material(
        type: .transparency,
        child: ReplyFoldButton(
          label: trUi(fold.bottomText, 'Show hidden comments'),
          color: colorScheme.outline,
          onTap: controller.loadFoldList,
        ),
      ),
    );
  }

  Widget buildEndItem() {
    return Container(
      height: 125,
      alignment: .center,
      margin: .only(bottom: padding.bottom),
      child: Text(
        controller.isEnd
            ? trUi('没有更多了', 'No more items')
            : trUi('加载中...', 'Loading…'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: colorScheme.outline),
      ),
    );
  }

  Widget emptyWidget() {
    return HttpError(
      errMsg: trUi('还没有评论', 'No comments yet'),
      onReload: controller.onReload,
    );
  }
}

extension ReplySortTitle on ReplySortType {
  String get localizedTitle => trUi(desc, switch (this) {
    ReplySortType.time => 'Newest',
    ReplySortType.hot => 'Most popular',
    ReplySortType.select => 'Featured',
  });
}
