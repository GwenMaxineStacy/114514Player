import 'dart:io';

import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openSettings(WidgetTester tester) async {
  final settings = playSettings;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          navigationMode: NavigationMode.directional,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          children: [for (final item in settings.take(2)) item.widget],
        ),
      ),
    ),
  );
  Focus.of(tester.element(find.text('整体音量'))).requestFocus();
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  LiveTestWidgetsFlutterBinding().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  late Directory directory;
  final previousTv = isTelevision;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_volume_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
  });

  setUp(() async {
    isTelevision = true;
    await GStorage.setting.clear();
    await GStorage.setting.put(SettingBoxKey.horizontalScreen, true);
  });

  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('autoplay defaults to TV and respects saved choices', () async {
    expect(Pref.autoPlayEnable, isTrue);
    isTelevision = false;
    expect(Pref.autoPlayEnable, isFalse);
    isTelevision = true;
    await GStorage.setting.put(SettingBoxKey.autoPlayEnable, false);
    expect(Pref.autoPlayEnable, isFalse);
  });

  test('TV sound controls replace the old entries only in TV mode', () {
    final titles = playSettings.map((item) => item.title);
    expect(titles.take(2), ['整体音量', '响度均衡']);
    expect(titles.where((title) => title?.contains('音量') ?? false), ['整体音量']);
    isTelevision = false;
    final original = playSettings.map((item) => item.title);
    expect(original, containsAll(['播放器音量', '音量均衡']));
    expect(original, isNot(contains('整体音量')));
  });

  testWidgets('confirm saves both preferences to disk and restores focus', (
    tester,
  ) async {
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('50%'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('45%'), findsOneWidget);
    expect(GStorage.setting.containsKey(SettingBoxKey.playerVolume), isFalse);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.select);
    expect(Pref.playerVolume, 45.0);
    expect(Pref.audioNormalization, '0');

    await GStorage.setting.flush();
    final bytes = await File(GStorage.setting.path!).readAsBytes();
    final restored = await Hive.openBox('restored', bytes: bytes);
    expect(restored.get('playerVolume'), 45.0);
    expect(restored.get('audioNormalization'), '0');
    await tester.pumpAndSettle();
    expect(find.textContaining('45%'), findsOneWidget);
    expect(find.textContaining('关闭'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(find.text('45%'), findsOneWidget);
  });

  testWidgets('remote and system back discard edits including custom mode', (
    tester,
  ) async {
    const custom = 'dynaudnorm=g=7';
    await GStorage.setting.putAll({
      SettingBoxKey.playerVolume: 5,
      SettingBoxKey.audioNormalization: custom,
    });
    await _openSettings(tester);
    expect(find.textContaining('自定义'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('静音'), findsOneWidget);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.goBack,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(Pref.playerVolume, 5.0);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('自定义'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(Pref.audioNormalization, custom);
  });

  testWidgets('normalization presets save without changing the fallback', (
    tester,
  ) async {
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(Pref.audioNormalization, '2');
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.select);
    expect(Pref.audioNormalization, '1');
    expect(
      GStorage.setting.containsKey(SettingBoxKey.fallbackNormalization),
      isFalse,
    );
  });

  testWidgets('muted volume can be edited after leaving TV mode', (
    tester,
  ) async {
    await GStorage.setting.put(SettingBoxKey.playerVolume, 5.0);
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(Pref.playerVolume, 0.0);
    isTelevision = false;
    final item = playSettings.singleWhere((item) => item.title == '播放器音量');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: item.widget)));
    await tester.tap(find.text('播放器音量'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);
  });

  testWidgets('legacy boosted volume respects the upper bound', (tester) async {
    await GStorage.setting.put(SettingBoxKey.playerVolume, 295.0);
    await _openSettings(tester);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('300%'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.numpadEnter);
    expect(Pref.playerVolume, 300.0);
  });
}
