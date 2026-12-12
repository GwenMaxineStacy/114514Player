import 'dart:async';

import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/webview/tv_webview_controls.dart';
import 'package:PiliPlus/pages/webview/view.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class _WebPlatform extends InAppWebViewPlatform {
  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => _WebSurface(params);
}

class _WebSurface extends PlatformInAppWebViewWidget {
  _WebSurface(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const Focus(child: SizedBox.expand());

  @override
  Controller controllerFromPlatform<Controller>(
    PlatformInAppWebViewController controller,
  ) => throw UnimplementedError();

  @override
  void dispose() {}
}

class _Controller extends Fake implements InAppWebViewController {
  final pages = <String>[];
  bool atTop = false;
  Future<bool> history = Future.value(false);
  int backCount = 0;

  @override
  void addJavaScriptHandler({
    required String handlerName,
    required JavaScriptHandlerCallback callback,
  }) {}

  @override
  Future<bool> pageDown({required bool bottom}) async {
    pages.add('down $bottom');
    return true;
  }

  @override
  Future<bool> pageUp({required bool top}) async {
    pages.add('up $top');
    return !atTop;
  }

  @override
  Future<bool> canGoBack() => history;

  @override
  Future<void> goBack() async => backCount++;
}

void main() {
  const pointer = MethodChannel('piliplus/tv');
  const embedded = WebviewPage(url: 'https://example.invalid/');
  final originalPlatform = InAppWebViewPlatform.instance;
  late _Controller controller;
  late List<String> calls;

  setUp(() {
    isTelevision = true;
    controller = _Controller();
    calls = [];
    InAppWebViewPlatform.instance = _WebPlatform();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pointer, (call) async {
          calls.add(call.method);
          return true;
        });
  });

  tearDown(() {
    isTelevision = false;
    if (originalPlatform != null) InAppWebViewPlatform.instance = originalPlatform;
    Get.reset();
  });

  Future<void> openWebview(WidgetTester tester, {bool popup = false}) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('host')),
        getPages: [GetPage(name: '/webview', page: () => const WebviewPage())],
      ),
    );
    if (popup) {
      unawaited(
        Get.key.currentState!.push(
          PublishRoute<void>(pageBuilder: (_, _, _) => embedded),
        ),
      );
    } else {
      unawaited(
        Get.toNamed<void>('/webview', parameters: {'url': embedded.url!}),
      );
    }
    await tester.pumpAndSettle();
    final webview = tester.widget<InAppWebView>(find.byType(InAppWebView));
    webview.platform.params.onWebViewCreated!(controller);
  }

  testWidgets('D-pad pages, reaches the toolbar and returns to the pointer', (
    tester,
  ) async {
    await openWebview(tester);
    const down = LogicalKeyboardKey.arrowDown;
    await tester.sendKeyDownEvent(down);
    await tester.sendKeyRepeatEvent(down);
    await tester.sendKeyUpEvent(down);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(controller.pages, ['down false', 'down false', 'up false']);
    controller.atTop = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<AppBar>(),
      isNotNull,
    );
    await tester.sendKeyEvent(down);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(calls, ['enablePointer']);
    expect(controller.pages, hasLength(4));
  });

  testWidgets('popup Back goes through history once before closing', (
    tester,
  ) async {
    await openWebview(tester, popup: true);
    final pending = Completer<bool>();
    controller.history = pending.future;
    await Get.key.currentState!.maybePop();
    await Get.key.currentState!.maybePop();
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(controller.backCount, 1);
    expect(find.byType(WebviewPage), findsOneWidget);
    controller.history = Future.value(false);
    await Get.key.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('host'), findsOneWidget);
  });

  testWidgets('a pending Back cannot dismiss a newer dialog', (tester) async {
    await openWebview(tester);
    final pending = Completer<bool>();
    controller.history = pending.future;
    await Get.key.currentState!.maybePop();
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(WebviewPage)),
        builder: (_) => const AlertDialog(title: Text('dialog')),
      ),
    );
    await tester.pumpAndSettle();
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);
    await Get.key.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(WebviewPage), findsOneWidget);
  });

  testWidgets('shared pointer control works without a web controller', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: TvWebviewControls()));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(calls, ['enablePointer']);
  });
}
