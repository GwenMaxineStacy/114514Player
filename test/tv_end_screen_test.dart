import 'dart:async';

import 'package:PiliPlus/pages/video/widgets/tv_video_detail_focus.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:PiliPlus/pages/video/widgets/tv_end_screen.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_playback_mark.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxBool;

class _BackController extends Fake implements PlPlayerController {
  @override
  final tvResumePosition = ValueNotifier<Duration?>(null);
  @override
  final isFullScreen = RxBool(true);
  @override
  final isSeeking = RxBool(false);
  final seeks = <Duration>[];

  @override
  Future<void> seekTo(Duration position) async => seeks.add(position);

  @override
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    isFullScreen.value = status;
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {}
}

void main() {
  test('independent TV queue keys, saved actions and legacy defaults', () {
    final saved = {
      TvQueue.parts.key: 'loop',
      TvQueue.playlist.key: 'next',
      TvQueue.related.key: 'recommend',
    };
    expect(saved, hasLength(3));
    expect(
      TvQueue.values.map((q) => q.resolve(saved[q.key], .pause, false)),
      [TvEndAction.loop, TvEndAction.next, TvEndAction.recommend],
    );
    for (final queue in TvQueue.values) {
      expect(queue.resolve(null, .pause, false), TvEndAction.stay);
      expect(queue.resolve(null, .pause, true), TvEndAction.exit);
      expect(queue.resolve(null, .singleCycle, true), TvEndAction.replay);
      for (final action in queue.choices) {
        expect(queue.resolve(action.name, .pause, true), action);
      }
    }
    for (final queue in [TvQueue.parts, TvQueue.playlist]) {
      expect(queue.resolve(null, .listOrder, true), TvEndAction.next);
      expect(queue.resolve(null, .listCycle, true), TvEndAction.loop);
      expect(
        queue.resolve(null, .autoPlayRelated, true),
        TvEndAction.continueRelated,
      );
    }
    expect(TvQueue.related.resolve('loop', .pause, false), TvEndAction.stay);
    expect(
      TvQueue.related.resolve('next', .autoPlayRelated, true),
      TvEndAction.recommend,
    );
    expect(TvEndAction.values.map((action) => action.repeat), [
      PlayRepeat.pause,
      PlayRepeat.pause,
      PlayRepeat.singleCycle,
      PlayRepeat.listOrder,
      PlayRepeat.listCycle,
      PlayRepeat.autoPlayRelated,
      PlayRepeat.autoPlayRelated,
    ]);
  });

  for (final failed in [false, true]) {
    testWidgets('replay survives empty recommendations, failed=$failed', (
      tester,
    ) async {
      final related = Completer<List<TvEndCard>>();
      var replays = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TvEndScreen(
            rows: const {},
            related: related.future,
            replay: () => replays++,
          ),
        ),
      );
      if (failed) {
        related.completeError(StateError('offline'));
      } else {
        related.complete([]);
      }
      await tester.pumpAndSettle();
      expect(find.text('推荐视频'), findsNothing);
      expect(replays, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(replays, 1);
    });
  }

  for (final fullScreen in [true, false]) {
    testWidgets('end screen confirms Back, fullscreen=$fullScreen', (
      tester,
    ) async {
      final controller = _BackController()..isFullScreen.value = fullScreen;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Text('previous'),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => TvVideoBackScope.layers(
            controller: controller,
            ended: true,
            undoSkip: () => fail('stale skip must not consume Back'),
            layers: [
              const Positioned.fill(child: ColoredBox(color: Colors.black)),
              Positioned.fill(
                right: fullScreen ? 0 : 300,
                child: TvEndScreen(rows: const {}, replay: () {}),
              ),
              if (!fullScreen) const SizedBox(width: 300, child: Text('panel')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus;
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.textContaining('再按一次'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(focus));
      final notice = find.textContaining('再按一次');
      final top = tester.widget<Stack>(
        find.ancestor(of: notice, matching: find.byType(Stack)).first,
      );
      expect(
        find.descendant(
          of: find.byWidget(top.children.first),
          matching: find.byType(TvEndScreen),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byWidget(top.children.last), matching: notice),
        findsOneWidget,
      );
      expect(controller.isFullScreen.value, fullScreen);
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('再按一次'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('previous'), findsOneWidget);
    });
  }

  testWidgets('late resume consumes Back before leaving fullscreen', (
    tester,
  ) async {
    final controller = _BackController();
    await tester.pumpWidget(
      MaterialApp(
        home: TvVideoBackScope(
          controller: controller,
          child: const SizedBox.expand(),
        ),
      ),
    );
    expect(find.textContaining('按返回键从头播放'), findsNothing);
    controller.tvResumePosition.value = const Duration(minutes: 1);
    await tester.pump();
    expect(find.textContaining('按返回键从头播放'), findsOneWidget);
    expect(find.textContaining('再按一次'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(controller.seeks, [Duration.zero]);
    expect(controller.isFullScreen.value, isTrue);
    expect(controller.tvResumePosition.value, isNull);
    expect(find.textContaining('按返回键从头播放'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(controller.isFullScreen.value, isTrue);
    expect(find.textContaining('再按一次'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(controller.seeks, [Duration.zero]);
  });

  testWidgets('double Back from a recommendation restores the selected card', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final controller = _BackController();
    final related = Completer<List<TvEndCard>>();
    final choices = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: TvEndScreen(
          rows: const {},
          replay: () => choices.add('replay'),
          related: related.future,
        ),
      ),
    );
    await tester.pumpAndSettle();
    related.complete([
      (title: 'first', cover: null, play: () => choices.add('first')),
      (
        title: 'second',
        cover: null,
        play: () {
          choices.add('second');
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => TvVideoBackScope(
                controller: controller,
                child: const Text('推荐播放中'),
              ),
            ),
          );
        },
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('推荐播放中'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(controller.isFullScreen.value, isTrue);
    expect(find.text('推荐播放中'), findsOneWidget);
    expect(find.textContaining('再按一次'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(choices, ['second', 'second']);
  });

  testWidgets('completion shows current cover over the last frame', (
    tester,
  ) async {
    const url = 'https://example.org/current.jpg?token=video';
    const provider = CachedNetworkImageProvider(url);
    final image = await tester.runAsync(
      () => createTestImage(width: 16, height: 9),
    );
    imageCache.putIfAbsent(
      provider,
      () =>
          OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image!))),
    );
    addTearDown(() => imageCache.evict(provider));
    await tester.pumpWidget(
      MaterialApp(
        home: TvEndScreen(
          cover: url,
          rows: const {},
          replay: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.image(provider), findsOneWidget);
    final cover = tester.widget<RawImage>(find.byType(RawImage));
    expect(cover.image?.width, 16);
    expect(cover.fit, BoxFit.cover);
    expect(
      tester.getRect(find.byType(RawImage)),
      tester.getRect(find.byType(TvEndScreen)),
    );
  });

  testWidgets('missing, pending and failed covers leave the player visible', (
    tester,
  ) async {
    const url = 'https://example.org/missing.jpg?token=video';
    const provider = CachedNetworkImageProvider(url);
    final pending = Completer<ImageInfo>();
    imageCache.putIfAbsent(
      provider,
      () => OneFrameImageStreamCompleter(pending.future),
    );
    addTearDown(() => imageCache.evict(provider));
    Future<void> show(String cover) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.red),
              TvEndScreen(cover: cover, rows: const {}, replay: () {}),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final overlay = tester.widget<Material>(
        find
            .ancestor(
              of: find.byType(CircleAvatar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(overlay.color!.a, inExclusiveRange(0, 1));
    }

    await show('');
    expect(find.byType(Image), findsNothing);
    await show(url);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNull);
    pending.completeError(StateError('cover unavailable'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(RawImage), findsNothing);
    expect(find.byIcon(Icons.replay_rounded), findsOneWidget);
  });

  testWidgets('late recommendations respect replay focus and allow return', (
    tester,
  ) async {
    final related = Completer<List<TvEndCard>>();
    final choices = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TvEndScreen(
          rows: const {'empty': []},
          replay: () => choices.add('replay'),
          related: related.future,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final replay = find.byType(CircleAvatar);
    final accent = Theme.of(tester.element(replay)).colorScheme.primary;
    Color? replayColor() => tester.widget<CircleAvatar>(replay).backgroundColor;
    expect(replayColor(), accent);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    related.complete([
      (title: 'related', cover: null, play: () => choices.add('related')),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('related'), findsOneWidget);
    expect(replayColor(), accent);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(replayColor(), isNot(accent));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(replayColor(), accent);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(choices, ['replay', 'related', 'replay']);
  });

  testWidgets(
    'end cards follow fullscreen and return focus to player or panel',
    (tester) async {
      final full = ValueNotifier(true);
      final ended = ValueNotifier(false);
      addTearDown(full.dispose);
      addTearDown(ended.dispose);
      final screen = TvEndScreen(
        rows: const {},
        replay: () => ended.value = false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: Listenable.merge([full, ended]),
            builder: (_, _) => TvVideoDetailFocus(
              fullScreen: full.value,
              ended: ended.value,
              onMenu: (_) {},
              child: Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeFocus(
                      excluding: !full.value || ended.value,
                      child: TvPlaybackSurface(
                        onKeyEvent: (_, _) => .ignored,
                        child: const Text('player'),
                      ),
                    ),
                    if (ended.value)
                      Positioned.fill(
                        right: full.value ? 0 : 300,
                        child: ExcludeFocus(
                          excluding: !full.value,
                          child: screen,
                        ),
                      ),
                    ExcludeFocus(
                      excluding: full.value,
                      child: TextButton(
                        onPressed: () {},
                        child: const Text('panel'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      ended.value = true;
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(TvEndScreen)).width, 800);
      full.value = false;
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(TvEndScreen)).width, 500);
      expect(Focus.of(tester.element(find.text('panel'))).hasFocus, isTrue);
      full.value = true;
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(TvEndScreen), findsNothing);
      expect(Focus.of(tester.element(find.text('player'))).hasFocus, isTrue);
    },
  );

  testWidgets('TV completion selects next, replay and other queues', (
    tester,
  ) async {
    String? choice;
    TvEndCard card(String name) =>
        (title: name, cover: null, play: () => choice = name);
    Future<void> check(List<LogicalKeyboardKey> keys, String expected) async {
      choice = null;
      await tester.pumpWidget(
        MaterialApp(
          home: TvEndScreen(
            key: UniqueKey(),
            replay: () => choice = 'replay',
            rows: {
              'parts': [card('next'), card('later')],
              'list': [card('queue')],
            },
            related: Future.value([card('related')]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final key in [...keys, LogicalKeyboardKey.select]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(choice, expected);
    }

    await check([], 'next');
    await check([.arrowLeft], 'replay');
    await check([.arrowRight], 'later');
    await check([.arrowRight, .arrowDown], 'queue');
    await check([.arrowDown, .arrowDown], 'related');
  });

  testWidgets('TV loading and pause marks have no text', (tester) async {
    for (final mark in const [
      TvPlaybackMark.loading(),
      TvPlaybackMark.paused(),
    ]) {
      await tester.pumpWidget(Center(child: mark));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Text), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
