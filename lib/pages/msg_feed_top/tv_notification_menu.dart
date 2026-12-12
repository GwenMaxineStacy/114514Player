import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

extension TvNotificationMenu on Widget {
  Widget withNotificationMenu({
    required BuildContext context,
    required int? mid,
    required VoidCallback onDelete,
    String? noticeLabel,
    VoidCallback? onNotice,
  }) {
    if (!isTelevision) return this;
    return TvContextMenu(
      openMenu: () async {
        final action = await showDialog<VoidCallback>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            children: [
              if (mid != null)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop<VoidCallback>(
                    dialogContext,
                    () => Get.toNamed('/member?mid=$mid'),
                  ),
                  child: tvMenuAutofocus(const Text('查看主页')),
                ),
              if (onNotice != null)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, onNotice),
                  child: Text(noticeLabel!),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext),
                child: mid == null
                    ? tvMenuAutofocus(const Text('取消'))
                    : const Text('取消'),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, onDelete),
                child: const Text('删除通知'),
              ),
            ],
          ),
        );
        if (context.mounted) action?.call();
      },
      child: this,
    );
  }
}
