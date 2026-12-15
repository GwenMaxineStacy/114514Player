import 'dart:ui' show Locale;

enum AppLanguage {
  chinese(Locale('zh', 'CN')),
  english(Locale('en', 'US'));

  const AppLanguage(this.locale);
  final Locale locale;

  static AppLanguage? _choice;
  static bool get needsChoice => _choice == null;
  static AppLanguage get current => _choice ?? chinese;

  static void restore(Object? code) {
    _choice = switch (code) {
      'en' => english,
      'zh' => chinese,
      _ => null,
    };
  }

  Future<void> save(Future<void> Function(String) write) async {
    await write(locale.languageCode);
    _choice = this;
  }
}

bool get isEnglish => AppLanguage.current == AppLanguage.english;

String trUi(String chinese, String english) => isEnglish ? english : chinese;
