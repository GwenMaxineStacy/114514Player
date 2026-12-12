import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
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

      Widget section(String title, List<Widget> children) => Expanded(
        child: TvRailColumn(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: Theme.of(dialog).textTheme.titleSmall),
              ...children,
            ],
          ),
        ),
      );

      return Dialog(
        child: SizedBox(
          width: messageAction == null ? 300 : 540,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section('会话', [
                  option(profile, openProfile, first: true),
                  if (compose != null) option(const Text('写消息'), compose),
                  option(const Text('设置'), openSettings),
                ]),
                if (messageAction != null)
                  section('当前消息', [
                    option(Text(owner ? '撤回' : '举报'), messageAction),
                  ]),
              ],
            ),
          ),
        ),
      );
    },
  );
  if (context.mounted) action?.call();
}
