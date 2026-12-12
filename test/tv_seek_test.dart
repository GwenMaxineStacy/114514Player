import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool, RxInt;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _Player extends Fake implements Player {
  @override
  final state = PlayerState(
    playing: true,
    position: const Duration(seconds: 12),
    duration: const Duration(seconds: 30),
  );
}

class _Controller extends Fake implements PlPlayerController {
  @override
  final _Player videoPlayerController = _Player();
  @override
  final tvResumePosition = ValueNotifier<Duration?>(null);
  @override
  final isSeeking = RxBool(false);
  @override
  final seekPosition = RxInt(0);
  @override
  final showControls = RxBool(false);
  @override
  set controls(bool visible) => showControls.value = visible;
  @override
  final fastForBackwardDuration = const Duration(seconds: 7);
  @override
  bool isLive = false;

  final seeks = <Duration>[];
  final speedChanges = <bool>[];
  Completer<void>? speedStarted;
  int toggles = 0;

  @override
  Future<void> seekTo(Duration position) async => seeks.add(position);

  @override
  Future<void> onDoubleTapCenter() async {
    toggles++;
    final state = videoPlayerController.state;
    state.playing = !state.playing;
  }

  @override
  Future<void> setLongPressStatus(bool value) async {
    speedChanges.add(value);
    if (value) await speedStarted?.future;
  }
}

Future<_Controller> _mount(WidgetTester tester, {bool external = false}) async {
  final controller = _Controller();
  final player = TvPlayerFocus(
    controller: controller,
    externalBack: external,
    child: TextButton(onPressed: () {}, child: const Text('控制按钮')),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: external
          ? TvVideoBackScope(controller: controller, child: player)
          : player,
    ),
  );
  await tester.pumpAndSettle();
  expect(primaryFocus?.context?.widget, isA<TvPlaybackSurface>());
  return controller;
}

Future<void> _repeat(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyRepeatEvent(key);
  await tester.sendKeyUpEvent(key);
}

void _expectHidden(_Controller controller) {
  expect(controller.isSeeking.value, isFalse);
  expect(controller.showControls.value, isFalse);
}

void main() {
  testWidgets('Down keeps focus and playback, OK seeks once to preview', (
    tester,
  ) async {
    final controller = await _mount(tester, external: true);
    final surface = primaryFocus;
    final state = controller.videoPlayerController.state;
    await tester.sendKeyEvent(.arrowDown);
    await tester.pumpAndSettle();
    expect(primaryFocus, same(surface));
    expect(controller.isSeeking.value, isTrue);
    expect(controller.showControls.value, isTrue);
    expect(controller.seekPosition.value, 12);
    state.position = const Duration(seconds: 14);
    await _repeat(tester, .arrowRight);
    expect(controller.seekPosition.value, 26);
    await tester.sendKeyEvent(.arrowRight);
    expect(controller.seekPosition.value, 30);
    await tester.sendKeyEvent(.arrowLeft);
    expect(controller.seekPosition.value, 23);
    expect(controller.seeks, isEmpty);
    expect(state.playing, isTrue);
    await _repeat(tester, .select);
    await tester.pump(const Duration(seconds: 5));
    expect(controller.seeks, [const Duration(seconds: 23)]);
    expect(controller.toggles, 0);
    expect(controller.speedChanges, isEmpty);
    expect(primaryFocus, same(surface));
    _expectHidden(controller);
  });

  testWidgets('Up and remote Back discard preview while paused', (
    tester,
  ) async {
    final controller = await _mount(tester, external: true);
    final state = controller.videoPlayerController.state..playing = false;
    for (final key in [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.escape]) {
      await tester.sendKeyEvent(.arrowDown);
      await _repeat(tester, .arrowLeft);
      expect(controller.seekPosition.value, 0);
      await tester.sendKeyEvent(key);
      await tester.pump();
      _expectHidden(controller);
      expect(controller.seeks, isEmpty);
      expect(controller.toggles, 0);
      expect(state.playing, isFalse);
      expect(find.textContaining('再按一次'), findsNothing);
    }
  });

  testWidgets('system Back cancels before resume or exit confirmation', (
    tester,
  ) async {
    final controller = await _mount(tester, external: true);
    controller.tvResumePosition.value = const Duration(seconds: 12);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyEvent(.arrowRight);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    _expectHidden(controller);
    expect(controller.seeks, isEmpty);
    expect(find.textContaining('从头播放'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(controller.seeks, [Duration.zero]);
    await tester.sendKeyEvent(.arrowDown);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    _expectHidden(controller);
    expect(find.textContaining('再按一次'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.textContaining('再按一次'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Back closes a reply sheet before handling video shortcuts', (
    tester,
  ) async {
    final controller = await _mount(tester, external: true);
    final route = ModalRoute.of(tester.element(find.byType(TvPlayerFocus)))!;
    var closed = 0;
    void showReply() => route.addLocalHistoryEntry(
      LocalHistoryEntry(onRemove: () => closed++),
    );
    controller.tvResumePosition.value = const Duration(seconds: 12);
    showReply();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closed, 1);
    expect(controller.seeks, isEmpty);
    expect(find.textContaining('从头播放'), findsNothing);
    expect(find.textContaining('再按一次'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.textContaining('再按一次'), findsOneWidget);
    showReply();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closed, 2);
    expect(find.textContaining('再按一次'), findsNothing);
    expect(find.byType(TvPlayerFocus), findsOneWidget);
  });

  testWidgets('local PopScope cancels preview without leaving player', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.sendKeyEvent(.arrowDown);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    _expectHidden(controller);
    expect(controller.seeks, isEmpty);
    expect(find.byType(TvPlayerFocus), findsOneWidget);
  });

  testWidgets('preview times out four seconds after the last adjustment', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.sendKeyEvent(.arrowDown);
    await tester.pump(const Duration(seconds: 3));
    await _repeat(tester, .arrowRight);
    await tester.pump(const Duration(seconds: 3));
    expect(controller.isSeeking.value, isTrue);
    await tester.pump(const Duration(seconds: 1));
    _expectHidden(controller);
    expect(controller.seeks, isEmpty);
    expect(controller.videoPlayerController.state.playing, isTrue);
  });

  testWidgets('hidden repeats accumulate before playback position updates', (
    tester,
  ) async {
    final controller = await _mount(tester);
    final state = controller.videoPlayerController.state..playing = false;
    await _repeat(tester, .arrowRight);
    await _repeat(tester, .arrowLeft);
    expect(controller.seeks, [
      const Duration(seconds: 19),
      const Duration(seconds: 26),
      const Duration(seconds: 5),
      Duration.zero,
    ]);
    expect(state.playing, isFalse);
    _expectHidden(controller);
  });

  testWidgets('short OK toggles on release, held OK restores speed once', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.sendKeyDownEvent(.enter);
    expect(controller.toggles, 0);
    await tester.sendKeyUpEvent(.enter);
    expect(controller.toggles, 1);
    await _repeat(tester, .select);
    expect(controller.toggles, 2);
    expect(controller.speedChanges, isEmpty);
    controller.speedStarted = Completer<void>();
    await tester.sendKeyDownEvent(.select);
    await tester.pump(kLongPressTimeout);
    await tester.sendKeyRepeatEvent(.select);
    expect(controller.speedChanges, [true]);
    await tester.sendKeyUpEvent(.select);
    controller.speedStarted!.complete();
    await tester.pump();
    expect(controller.speedChanges, [true, false]);
    expect(controller.toggles, 2);
    _expectHidden(controller);
  });

  testWidgets('focus loss restores speed even when key-up goes elsewhere', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.sendKeyDownEvent(.select);
    await tester.pump(kLongPressTimeout);
    Focus.of(tester.element(find.text('控制按钮'))).requestFocus();
    await tester.pump();
    await tester.sendKeyUpEvent(.select);
    expect(controller.speedChanges, [true, false]);
    expect(controller.toggles, 0);
  });
}
