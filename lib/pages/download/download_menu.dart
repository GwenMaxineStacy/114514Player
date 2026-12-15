import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:material_ui/material_ui.dart';

class DownloadInkWell extends StatelessWidget {
  const DownloadInkWell({
    super.key,
    this.entry,
    required this.autofocus,
    required this.onDelete,
    this.deleteTitle,
    required this.managementOptions,
    required this.onTap,
    required this.child,
  });

  final BiliDownloadEntryInfo? entry;
  final bool autofocus;
  final VoidCallback? onDelete;
  final String? deleteTitle;
  final Map<String, VoidCallback> Function() managementOptions;
  final VoidCallback onTap;
  final Widget child;

  void _showMenu(BuildContext context) {
    void confirmDelete() => showConfirmDialog(
      context: context,
      title: Text(deleteTitle ?? trUi('确定删除？', 'Delete this item?')),
      onConfirm: onDelete,
    );

    final actions = {
      if (isTelevision) ...?entry?.moreActions,
      if (onDelete != null) ...{
        if (!isTelevision) trUi('删除', 'Delete'): confirmDelete,
        ...managementOptions(),
        if (isTelevision) trUi('删除', 'Delete'): confirmDelete,
      },
    };
    if (actions.isEmpty) return;
    showDialog(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          clipBehavior: Clip.hardEdge,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final (index, action) in actions.entries.indexed)
              DialogOption(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  if (context.mounted) action.value();
                },
                child: index == 0
                    ? tvMenuAutofocus(Text(action.key))
                    : Text(action.key),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    void openMenu() => _showMenu(context);
    final card = InkWell(
      autofocus: isTelevision && autofocus,
      focusColor: tvFocusColor(context),
      onTap: onTap,
      onLongPress: openMenu,
      onSecondaryTap: PlatformUtils.isMobile ? null : openMenu,
      child: child,
    );
    if (!isTelevision || (onDelete == null && entry == null)) return card;
    return TvContextMenu(openMenu: openMenu, child: card);
  }
}
