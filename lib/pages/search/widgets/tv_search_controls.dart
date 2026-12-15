import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart';

class TvSearchControls extends StatelessWidget {
  const TvSearchControls({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TextButtonTheme(
    data: TextButtonThemeData(
      style: tvRailButtonStyle(context, selected: false, height: 40),
    ),
    child: child,
  );
}

class TvSearchQuery extends StatelessWidget {
  const TvSearchQuery({
    super.key,
    required this.text,
    required this.onPressed,
    this.focusNode,
    this.hint,
  });

  final String text;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: OutlinedButton(
        autofocus: focusNode != null,
        focusNode: focusNode,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surfaceContainerHigh,
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.outlineVariant),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(10)),
          ),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        ),
        child: Row(
          children: [
            Icon(Icons.search, color: colors.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text.isEmpty ? hint ?? trUi('输入关键词', 'Enter keywords') : text,
                maxLines: 2,
                overflow: .ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: .w600,
                  color: text.isEmpty
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
