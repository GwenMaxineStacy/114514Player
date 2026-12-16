import 'dart:async';

import 'package:PiliPlus/pages/setting/pages/tv_diagnostics.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(
  WidgetTester tester,
  Future<Object?> Function() inspect,
) async {
  const channel = MethodChannel('piliplus/tv_diagnostics');
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'inspect');
      expect(call.arguments, isNull);
      return inspect();
    });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  addTearDown(() => AppLanguage.restore(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showTvDiagnostics(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('remote scrolls through capability groups and back exits once', (
    tester,
  ) async {
    AppLanguage.restore('zh');
    await _open(
      tester,
      () async => {
        'model': 'Test TV',
        'process64Bit': 'false',
        'totalMemoryMiB': '2048',
        'audioPassthrough': 'AC-3 48000Hz 5.1 direct=true bitstream=unknown',
        'decoderLimits':
            'vendor video/avc 1280x720 maxFps=60.0 codecMaxBps=8000000\n'
            'vendor video/avc 1920x1080 unsupported codecMaxBps=8000000',
      },
    );
    expect(find.text('设备诊断'), findsOneWidget);
    expect(find.text('32-bit'), findsOneWidget);
    expect(find.text('2048 MiB'), findsOneWidget);
    final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
    for (var i = 0; i < 12 && scroll.position.extentAfter > 0; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(scroll.offset, greaterThan(0));
    expect(scroll.position.extentAfter, 0);
    expect(find.textContaining('直接播放=是 码流直通=未知'), findsOneWidget);
    expect(find.text('8000000 bps'), findsOneWidget);
    expect(find.text('60.0 fps'), findsOneWidget);
    expect(find.text('不支持'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, greaterThan(0));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('inline retry, single in-flight refresh and retained results', (
    tester,
  ) async {
    AppLanguage.restore('en');
    final pending = Completer<Map<String, String>>();
    var calls = 0;
    await _open(tester, () {
      if (++calls == 2) return pending.future;
      throw PlatformException(code: 'failed', message: 'private details');
    });
    expect(find.text('Read failed. Press OK to retry.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls, 2);
    pending.complete({'model': 'Test TV'});
    await tester.pumpAndSettle();
    expect(find.text('Test TV'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.text('Refresh failed. Showing previous results.'),
      findsOneWidget,
    );
    expect(find.text('Test TV'), findsOneWidget);
    expect(find.textContaining('private details'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
  });
}
