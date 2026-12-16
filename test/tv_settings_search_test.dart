import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/normal_item.dart';
import 'package:PiliPlus/pages/settings_search/view.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final previousTv = isTelevision;
  final previousLanguage = AppLanguage.needsChoice
      ? null
      : AppLanguage.current.locale.languageCode;
  final field = find.byType(TextField);
  final taps = <String>[];

  setUp(() {
    isTelevision = true;
    AppLanguage.restore('zh');
    taps.clear();
  });
  tearDown(() {
    isTelevision = previousTv;
    AppLanguage.restore(previousLanguage);
  });

  Future<void> showSearch(WidgetTester tester) async {
    final catalog = [
      for (final title in [
        trUi('检查更新', 'Check for updates'),
        trUi('语言', 'Language'),
        trUi('整体音量', 'Master volume'),
        trUi('播放器诊断', 'Player diagnostics'),
        trUi('默认画质', 'Default video quality'),
      ])
        NormalModel(title: title, onTap: (_, _) => taps.add(title)),
      NormalModel(title: 'CDN', subtitle: '线路测速', onTap: (_, _) {}),
    ];
    await tester.pumpWidget(
      MaterialApp(home: TvSettingsSearch(catalog: catalog)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(field, query);
    await tester.pumpAndSettle();
  }

  testWidgets('common settings, no matches and clearing stay local', (
    tester,
  ) async {
    await showSearch(tester);
    expect(find.text('常用设置'), findsOneWidget);
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('CDN'), findsNothing);
    expect(find.byType(HttpError), findsNothing);
    await search(tester, 'xxxzzz');
    expect(find.text('未找到匹配的设置'), findsOneWidget);
    expect(find.byType(HttpError), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).focusNode!.hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('常用设置'), findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
  });

  testWidgets('aliases, partial titles, subtitles and language changes', (
    tester,
  ) async {
    await showSearch(tester);
    for (final entry in {
      '播诊': '播放器诊断',
      'LOGS': '播放器诊断',
      '线 路': 'CDN',
      'upgrade': '检查更新',
      '清晰度': '默认画质',
      '中文': '语言',
      'Language': '语言',
      'En-glish': '语言',
    }.entries) {
      await search(tester, entry.key);
      expect(
        find.widgetWithText(NormalItem, entry.value),
        findsOneWidget,
        reason: entry.key,
      );
    }
    AppLanguage.restore('en');
    await showSearch(tester);
    expect(tester.widget<TextField>(field).controller!.text, 'En-glish');
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('语言'), findsNothing);
    await search(tester, '中英文');
    expect(find.text('Language'), findsOneWidget);
    await search(tester, '语言');
    expect(find.text('Language'), findsOneWidget);
    await search(tester, '音量');
    expect(find.text('Master volume'), findsOneWidget);
  });

  testWidgets('down enters first common row and moves vertically', (
    tester,
  ) async {
    await showSearch(tester);
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(taps, ['语言', '整体音量']);
  });

  testWidgets('immediate submit activates the new row with fresh state', (
    tester,
  ) async {
    await showSearch(tester);
    await search(tester, '语言');
    final previous = tester.state(find.byType(NormalItem));
    await tester.enterText(field, '音量');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(previous.mounted, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(taps, ['整体音量']);
  });
}
