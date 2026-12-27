import 'package:PiliPlus/pages/setting/pages/tv_settings_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

abstract final class TvSettingPage {
  static Future<T?> _open<T>(
    BuildContext context,
    String title,
    WidgetBuilder content,
  ) {
    if (!isTelevision) {
      return showDialog<T>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: SizedBox(width: 360, child: content(context)),
        ),
      );
    }
    return Navigator.of(context).push<T>(
      PageRouteBuilder<T>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: TextTheme.of(context).headlineSmall),
                      const SizedBox(height: 24),
                      content(context),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Future<T?> choose<T>(
    BuildContext context, {
    required String title,
    required T current,
    required List<(T, String)> options,
  }) {
    return _open<T>(
      context,
      title,
      (page) => Column(
        children: [
          for (final (value, label) in options)
            ListTile(
              autofocus: value == current,
              selected: value == current,
              title: Text(label),
              trailing: value == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(page, value),
            ),
          ListTile(
            title: Text(trUi('取消', 'Cancel')),
            onTap: () => Navigator.pop(page),
          ),
        ],
      ),
    );
  }

  static Future<T?> number<T extends num>(
    BuildContext context, {
    required String title,
    required T? Function(String) parse,
    String initialValue = '',
    String? suffix,
    int? maxLength,
    bool decimal = false,
  }) {
    T? value;
    return edit<T>(
      context,
      title: title,
      readValue: () => value!,
      fields: TextFormField(
        autofocus: true,
        initialValue: initialValue,
        maxLength: maxLength,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        inputFormatters: decimal
            ? FilteringText.decimal
            : [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(suffixText: suffix),
        validator: (text) {
          value = parse(text ?? '');
          return value == null
              ? trUi('请输入有效数字', 'Enter a valid number')
              : null;
        },
      ),
    );
  }

  static Future<T?> edit<T extends Object>(
    BuildContext context, {
    required String title,
    required Widget fields,
    required ValueGetter<T> readValue,
    T? clearValue,
  }) {
    final form = GlobalKey<FormState>();
    return _open<T>(
      context,
      title,
      (page) => Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isTelevision) fields.withTvEditing() else fields,
            const SizedBox(height: 24),
            // Give downward D-pad traversal a single target, even on wide TVs.
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(page, readValue());
                }
              },
              child: Text(trUi('保存', 'Save')),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(page),
                  child: Text(trUi('取消', 'Cancel')),
                ),
                if (clearValue != null)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(page, clearValue),
                    child: Text(trUi('清除', 'Clear')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
