import 'package:PiliPlus/pages/video/widgets/tv_video_detail_focus.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:PiliPlus/pages/video/widgets/tv_end_screen.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_playback_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
