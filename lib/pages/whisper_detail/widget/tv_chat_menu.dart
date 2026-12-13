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
                if (compose != null) option(const Text('写消息'), compose),
                option(const Text('设置'), openSettings),
                if (messageAction != null) ...[
                  const Divider(height: 1),
                  option(Text(owner ? '撤回' : '举报'), messageAction),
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
