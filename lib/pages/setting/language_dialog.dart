import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

Future<void> saveAppLanguage(AppLanguage language) async {
  await language.save(
    (code) => Hive.box('setting').put(SettingBoxKey.appLanguage, code),
  );
  Get.locale = language.locale;
  Get.updateMyAppTheme();
  // Cached routes may read trUi without depending on Localizations.
  void refresh(Element element) {
    element
      ..markNeedsBuild()
      ..visitChildren(refresh);
  }

  Get.key.currentContext?.visitChildElements(refresh);
}

Future<void> showLanguagePicker(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) =>
      LanguageDialog(onSaved: () => Navigator.of(dialogContext).pop()),
);

class LanguageTile extends StatelessWidget {
  const LanguageTile({super.key});

  @override
  Widget build(BuildContext context) {
    final english = Localizations.localeOf(context).languageCode == 'en';
    return ListTile(
      leading: const Icon(Icons.language),
      title: Text(english ? 'Language' : '语言'),
      subtitle: Text(english ? 'English' : '简体中文'),
      onTap: () => showLanguagePicker(context),
    );
  }
}

class LanguageGate extends StatefulWidget {
  const LanguageGate({
    super.key,
    required this.child,
    this.save = saveAppLanguage,
  });
  final Widget child;
  final Future<void> Function(AppLanguage) save;

  @override
  State<LanguageGate> createState() => _LanguageGateState();
}

class _LanguageGateState extends State<LanguageGate> {
  @override
  Widget build(BuildContext context) {
    if (!AppLanguage.needsChoice) return widget.child;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: LanguageDialog(
          save: widget.save,
          onSaved: () => setState(() {}),
        ),
      ),
    );
  }
}

class LanguageDialog extends StatefulWidget {
  const LanguageDialog({
    super.key,
    required this.onSaved,
    this.save = saveAppLanguage,
  });
  final VoidCallback onSaved;
  final Future<void> Function(AppLanguage) save;

  @override
  State<LanguageDialog> createState() => _LanguageDialogState();
}

class _LanguageDialogState extends State<LanguageDialog> {
  bool saving = false;
  bool failed = false;

  Future<void> choose(AppLanguage language) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await widget.save(language);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
      return;
    }
    if (mounted) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final first = AppLanguage.needsChoice;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          first ? '选择语言 / Choose language' : trUi('选择语言', 'Choose language'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final language in AppLanguage.values)
              ListTile(
                autofocus: AppLanguage.current == language,
                selected: AppLanguage.current == language,
                title: Text(
                  language == AppLanguage.chinese
                      ? trUi('简体中文', 'Simplified Chinese')
                      : 'English',
                ),
                trailing: AppLanguage.current == language
                    ? const Icon(Icons.check)
                    : null,
                onTap: saving ? null : () => choose(language),
              ),
            if (failed)
              Text(
                first
                    ? '保存失败，请重试 / Could not save. Try again.'
                    : trUi('保存失败，请重试', 'Could not save. Try again.'),
              ),
          ],
        ),
      ),
    );
  }
}
