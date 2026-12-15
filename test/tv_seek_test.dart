import 'package:PiliPlus/plugin/pl_player/playback.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:dio/dio.dart' show InterceptorsWrapper, Response;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool, RxInt;
import 'package:hive_ce/hive.dart' show Hive;
import 'package:material_ui/material_ui.dart';


class _Player extends Fake implements Playback {
  @override
  final state = PlaybackState(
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
  PlPlayerController? speedController;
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
    if (speedController case final player?) {
      await player.setLongPressStatus(value);
    }
    if (value) await speedStarted?.future;
  }
}

Future<_Controller> _mount(
  WidgetTester tester, {
  bool external = false,
  VoidCallback? openSegments,
}) async {
  final controller = _Controller();
  final player = TvPlayerFocus(
    controller: controller,
    externalBack: external,
    openSegments: openSegments,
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
  testWidgets('Up opens segments once, preview consumes Up first', (tester) async {
    var opened = 0;
    await _mount(tester, openSegments: () => opened++);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyEvent(.arrowUp);
    expect(opened, 0);
    await _repeat(tester, .arrowUp);
    expect(opened, 1);
  });

  testWidgets('held media fast-forward and rewind seek on each repeat', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await _repeat(tester, .mediaFastForward);
    await _repeat(tester, .mediaRewind);
    expect(controller.seeks.map((target) => target.inSeconds), [19, 26, 5, 0]);
    _expectHidden(controller);
  });

  testWidgets('preview commits the exact fractional end of the video', (
    tester,
  ) async {
    final controller = await _mount(tester, external: true);
    final state = controller.videoPlayerController.state;
    state.duration = const Duration(milliseconds: 30750);
    state.position = const Duration(seconds: 28);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyEvent(.arrowRight);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyEvent(.select);
    expect(controller.seeks, [state.duration]);
    _expectHidden(controller);
  });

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

  testWidgets('system Back cancels preview without restarting playback', (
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
    expect(find.textContaining('已续播至 00:12'), findsOneWidget);
    expect(find.textContaining('再按一次'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(controller.seeks, isEmpty);
    expect(find.textContaining('已续播至'), findsNothing);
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
    expect(find.textContaining('已续播至'), findsNothing);
    expect(find.textContaining('再按一次'), findsNothing);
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

  testWidgets('short hidden arrows seek once on release despite early repeats', (
    tester,
  ) async {
    final controller = await _mount(tester);
    final state = controller.videoPlayerController.state;
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      for (final playing in [false, true]) {
        controller.seeks.clear();
        state
          ..playing = playing
          ..position = const Duration(seconds: 12);
        await tester.sendKeyDownEvent(key);
        expect(controller.seeks, isEmpty);
        if (playing) await tester.sendKeyRepeatEvent(key);
        await tester.pump(kLongPressTimeout - const Duration(milliseconds: 1));
        state.position = const Duration(seconds: 13);
        expect(controller.seeks, isEmpty);
        await tester.sendKeyUpEvent(key);
        await tester.pump(const Duration(seconds: 1));
        final delta = key == .arrowRight ? 7 : -7;
        expect(controller.seeks, [state.position + Duration(seconds: delta)]);
        expect(state.playing, playing);
        _expectHidden(controller);
      }
    }
  });

  testWidgets('held hidden arrows accumulate until release without double steps', (
    tester,
  ) async {
    final controller = await _mount(tester);
    final state = controller.videoPlayerController.state;
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      final forward = key == .arrowRight;
      controller.seeks.clear();
      state
        ..playing = forward
        ..position = Duration(seconds: forward ? 12 : 18);
      await tester.sendKeyDownEvent(key);
      await tester.pump(kLongPressTimeout);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyRepeatEvent(key);
      expect(controller.seeks.single.inSeconds, forward ? 19 : 11);
      // The fake player deliberately does not acknowledge the preceding seek.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.sendKeyUpEvent(key);
      await tester.pump(const Duration(seconds: 1));
      expect(
        controller.seeks.map((time) => time.inSeconds),
        forward ? [19, 26, 30] : [11, 4, 0],
      );
      expect(state.playing, forward);
      _expectHidden(controller);
    }
  });

  testWidgets('hidden arrow hold stops on release, preview or focus loss', (
    tester,
  ) async {
    for (final stop in ['release', 'preview', 'focus']) {
      final controller = await _mount(tester);
      await tester.sendKeyDownEvent(.arrowRight);
      await tester.pump(kLongPressTimeout);
      expect(controller.seeks.single.inSeconds, 19);
      if (stop == 'preview') await tester.sendKeyEvent(.arrowDown);
      if (stop == 'focus') {
        Focus.of(tester.element(find.text('控制按钮'))).requestFocus();
        await tester.pump();
      }
      if (stop == 'release') await tester.sendKeyUpEvent(.arrowRight);
      await tester.pump(const Duration(seconds: 1));
      if (stop != 'release') await tester.sendKeyUpEvent(.arrowRight);
      expect(controller.seeks, [const Duration(seconds: 19)], reason: stop);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('losing and regaining focus cancels a pending arrow', (
    tester,
  ) async {
    final controller = await _mount(tester);
    final surface = primaryFocus!;
    await tester.sendKeyDownEvent(.arrowLeft);
    Focus.of(tester.element(find.text('控制按钮'))).requestFocus();
    await tester.pump();
    surface.requestFocus();
    await tester.pump();
    await tester.sendKeyRepeatEvent(.arrowLeft);
    await tester.sendKeyUpEvent(.arrowLeft);
    expect(controller.seeks, isEmpty);
  });

  testWidgets('changing preview mode discards pending arrow releases', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.sendKeyDownEvent(.arrowRight);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyRepeatEvent(.arrowRight);
    expect(controller.seekPosition.value, 12);
    await tester.sendKeyEvent(.arrowUp);
    await tester.sendKeyUpEvent(.arrowRight);
    await tester.sendKeyEvent(.arrowDown);
    await tester.sendKeyDownEvent(.arrowLeft);
    await tester.sendKeyRepeatEvent(.arrowLeft);
    expect(controller.seekPosition.value, 0);
    await tester.pump(const Duration(seconds: 4));
    await tester.sendKeyRepeatEvent(.arrowLeft);
    await tester.sendKeyUpEvent(.arrowLeft);
    expect(controller.seeks, isEmpty);
    _expectHidden(controller);
  });

  testWidgets('visible controls allow preview and prevent hold speed', (
    tester,
  ) async {
    final controller = await _mount(tester);
    controller.controls = true;
    await tester.sendKeyDownEvent(.enter);
    await tester.pump(kLongPressTimeout);
    await tester.sendKeyUpEvent(.enter);
    expect(controller.speedChanges, isEmpty);
    controller.videoPlayerController.state.playing = true;
    await _repeat(tester, .arrowRight);
    expect(controller.seekPosition.value, 26);
    expect(controller.seeks, isEmpty);
    await tester.sendKeyDownEvent(.select);
    await tester.pump(kLongPressTimeout);
    await tester.sendKeyUpEvent(.select);
    expect(controller.seeks, [const Duration(seconds: 26)]);
    expect(controller.speedChanges, isEmpty);
  });

  testWidgets('opening preview cancels pending or active OK hold', (
    tester,
  ) async {
    final controller = await _mount(tester);
    for (final active in [false, true]) {
      await tester.sendKeyDownEvent(.select);
      if (active) await tester.pump(kLongPressTimeout);
      await tester.sendKeyEvent(.arrowDown);
      await tester.pump(kLongPressTimeout);
      await tester.sendKeyUpEvent(.select);
      expect(controller.speedChanges, active ? [true, false] : isEmpty);
      expect(controller.toggles, 0);
      expect(controller.seeks, isEmpty);
      await tester.sendKeyEvent(.arrowUp);
    }
  });

  group('configured OK hold speed', () {
    final previousTv = isTelevision;
    late PlPlayerController player;
    final offline = InterceptorsWrapper(
      onRequest: (options, handler) {
        expect(options.path, endsWith('/x/frontend/finger/spi'));
        handler.resolve(Response(requestOptions: options, data: {'code': -1}));
      },
    );

    setUpAll(() async {
      isTelevision = true;
      GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
      GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
      GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
      GStorage.reply = null;
      await GStorage.video.put(VideoBoxKey.playSpeedDefault, 1.25);
      await GStorage.video.put(VideoBoxKey.longPressSpeedDefault, 3.0);
      // Player construction initializes the anonymous account.
      Request();
      Request.dio.interceptors.insert(0, offline);
      player = PlPlayerController.getInstance();
    });

    tearDownAll(() async {
      Request.dio.interceptors.remove(offline);
      isTelevision = previousTv;
      await Hive.close();
    });

    testWidgets('select applies the saved rate at timeout and restores on up', (
      tester,
    ) async {
      final controller = await _mount(tester);
      controller.speedController = player;
      player.playerStatus = .playing;
      expect(player.playbackSpeed, 1.25);
      await tester.sendKeyDownEvent(.select);
      await tester.pump(kLongPressTimeout - const Duration(milliseconds: 1));
      expect(controller.speedChanges, isEmpty);
      expect(player.playbackSpeed, 1.25);
      await tester.pump(const Duration(milliseconds: 1));
      expect(player.longPressStatus.value, isTrue);
      expect(player.playbackSpeed, 3.0);
      await tester.sendKeyRepeatEvent(.select);
      await tester.pump(kLongPressTimeout);
      expect(controller.speedChanges, [true]);
      expect(player.playbackSpeed, 3.0);
      await tester.sendKeyUpEvent(.select);
      await tester.pump();
      expect(controller.speedChanges, [true, false]);
      expect(player.longPressStatus.value, isFalse);
      expect(player.playbackSpeed, 1.25);
      expect(controller.toggles, 0);
      expect(controller.videoPlayerController.state.playing, isTrue);
    });

    testWidgets('paused enter stays paused until release and never speeds up', (
      tester,
    ) async {
      final controller = await _mount(tester);
      controller.speedController = player;
      player.playerStatus = .paused;
      final state = controller.videoPlayerController.state..playing = false;
      await tester.sendKeyDownEvent(.enter);
      await tester.pump(kLongPressTimeout);
      await tester.sendKeyRepeatEvent(.enter);
      await tester.pump(kLongPressTimeout);
      expect(state.playing, isFalse);
      expect(controller.toggles, 0);
      expect(controller.speedChanges, isEmpty);
      expect(player.playbackSpeed, 1.25);
      await tester.sendKeyUpEvent(.enter);
      await tester.pump(kLongPressTimeout);
      expect(state.playing, isTrue);
      expect(controller.toggles, 1);
      expect(controller.speedChanges, isEmpty);
      expect(player.playbackSpeed, 1.25);
    });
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
