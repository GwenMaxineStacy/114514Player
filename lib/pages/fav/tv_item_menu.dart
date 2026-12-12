import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:material_ui/material_ui.dart';

bool hasCoverActions(String? cover, [String? bvid]) =>
    cover?.trim().isNotEmpty == true || bvid?.trim().isNotEmpty == true;

extension TvItemMenu on Widget {
  Widget withItemMenu(VoidCallback? openMenu) {
    if (!isTelevision || openMenu == null) return this;
    return TvContextMenu(openMenu: openMenu, child: this);
  }
}

Future<void> showItemActions(
  BuildContext context,
  Map<String, VoidCallback> actions,
) async {
  final selected = await showDialog<VoidCallback>(
    context: context,
    builder: (context) => SimpleDialog(
      children: [
        for (final entry in actions.entries)
          ListTile(
            autofocus: entry.key == actions.keys.first,
            title: Text(entry.key),
            onTap: () => Navigator.of(context).pop(entry.value),
          ),
      ],
    ),
  );
  if (context.mounted) selected?.call();
}
