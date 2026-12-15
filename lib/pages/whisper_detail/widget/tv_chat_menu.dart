import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showTvChatMenu({
  required BuildContext context,
  required Widget profile,
  required VoidCallback openProfile,
  required VoidCallback openSettings,
  required VoidCallback? compose,
  required VoidCallback? messageAction,
  required bool owner,
}) async {
  final action = await showDialog<VoidCallback>(
    context: context,
    builder: (dialog) {
      Widget option(
        Widget title,
        VoidCallback callback, {
        bool first = false,
      }) => ListTile(
        autofocus: first,
        title: title,
        onTap: () => Navigator.pop(dialog, callback),
      );

      return Dialog(
        child: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                option(profile, openProfile, first: true),
                if (compose != null)
                  option(Text(trUi('写消息', 'Write message')), compose),
                option(Text(trUi('设置', 'Settings')), openSettings),
                if (messageAction != null) ...[
                  const Divider(height: 1),
                  option(
                    Text(owner ? trUi('撤回', 'Unsend') : trUi('举报', 'Report')),
                    messageAction,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
  if (context.mounted) action?.call();
}
