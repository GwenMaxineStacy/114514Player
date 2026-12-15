import 'package:PiliPlus/common/dial_prefix.dart';
import 'package:PiliPlus/pages/setting/language_dialog.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Box<dynamic> settings;
  setUpAll(() async {
    settings = GStorage.setting = await Hive.openBox(
      'setting',
      bytes: Uint8List(0),
    );
  });
  tearDownAll(() => settings.close());
  tearDown(() {
    AppLanguage.restore(null);
    Get.reset();
  });

  test(
    'missing or invalid preferences default to Chinese and request a choice',
    () {
      for (final value in [null, '', 'fr', 1]) {
        AppLanguage.restore(value);
        expect(AppLanguage.needsChoice, isTrue);
        expect(trUi('设置', 'Settings'), '设置');
      }
      AppLanguage.restore('zh');
      expect(AppLanguage.needsChoice, isFalse);
      expect(isEnglish, isFalse);
      AppLanguage.restore('en');
      expect(AppLanguage.needsChoice, isFalse);
      expect(trUi('设置', 'Settings'), 'Settings');
    },
  );

  test('region labels change without changing login identifiers', () {
    final chinese = Login.dialPrefix;
    AppLanguage.restore('en');
    final english = Login.dialPrefix;
    expect(english.first.cname, 'Mainland China');
    expect(chinese.first.cname, '中国大陆');
    expect(
      english.map((item) => (item.id, item.countryId)),
      chinese.map((item) => (item.id, item.countryId)),
    );
    for (final item in english) {
      expect(item.cname, isNot(matches(RegExp('[一-龥]'))));
    }
  });

  testWidgets(
    'first choice persists and settings switch both locales immediately',
    (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          locale: AppLanguage.current.locale,
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const LanguageGate(
            child: Scaffold(
              body: Column(children: [LanguageTile(), _CachedLabel()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('选择语言 / Choose language'), findsOneWidget);
      expect(find.byType(LanguageTile), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      final loader = FontLoader('PlayerRoboto')
        ..addFont(rootBundle.load('assets/fonts/Roboto.ttf'));
      await tester.runAsync(loader.load);
      expect(
        await rootBundle.loadString('assets/fonts/Roboto.OFL.txt'),
        contains('SIL Open Font License, Version 1.1'),
      );
      expect(settings.get(SettingBoxKey.appLanguage), 'en');
      AppLanguage.restore(settings.get(SettingBoxKey.appLanguage));
      expect(AppLanguage.needsChoice, isFalse);
      expect(isEnglish, isTrue);
      for (final english in [false, true]) {
        await tester.tap(find.byType(LanguageTile));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(english ? 'English' : 'Simplified Chinese'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(english ? 'Language' : '语言'), findsOneWidget);
        expect(find.text(english ? 'Settings' : '设置'), findsOneWidget);
        expect(
          settings.get(SettingBoxKey.appLanguage),
          english ? 'en' : 'zh',
        );
        expect(isEnglish, english);
        final theme = Theme.of(tester.element(find.byType(LanguageTile)));
        expect(
          theme.textTheme.bodyMedium?.fontFamily,
          english ? 'PlayerRoboto' : isNot('PlayerRoboto'),
        );
      }
    },
  );

  testWidgets('failed save can be retried and saved choices skip the prompt', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LanguageGate(
          save: (language) => language.save((code) async {
            if (++attempts == 1) throw StateError('write failed');
            expect(code, 'zh');
          }),
          child: const Text('home'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(AppLanguage.needsChoice, isTrue);
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: LanguageGate(key: ValueKey('restart'), child: Text('again')),
      ),
    );
    expect(find.text('again'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });
}

class _CachedLabel extends StatelessWidget {
  const _CachedLabel();

  @override
  Widget build(BuildContext context) => Text(trUi('设置', 'Settings'));
}
