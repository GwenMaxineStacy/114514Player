import 'dart:async';

import 'package:PiliPlus/pages/video/widgets/tv_end_screen.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_playback_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('resuming removes only the stale end screen', (tester) async {
    final completed = StreamController<bool>.broadcast();
    await tester.pumpWidget(
      WidgetsApp(
        color: Colors.black,
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const Text('video'),
        ),
      ),
    );
    final context = tester.element(find.text('video'));
    var dismissed = false;
    TvEndScreen(
      rows: const {},
      replay: () => fail('replay'),
    ).showWhileEnded(context, completed.stream).then((action) {
      dismissed = action == null;
    });
    await tester.pumpAndSettle();
    expect(find.byType(TvEndScreen), findsOneWidget);
    Navigator.of(context).push(
      RawDialogRoute<void>(
        barrierLabel: '关闭菜单',
        pageBuilder: (_, _, _) => const Text('menu'),
      ),
    );
    await tester.pumpAndSettle();
    completed.add(false);
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
    expect(find.text('menu'), findsOneWidget);
    Navigator.pop(context);
    await tester.pumpAndSettle();
    expect(find.byType(TvEndScreen), findsNothing);
    expect(find.text('video'), findsOneWidget);
    await completed.close();
  });

  testWidgets('TV completion selects next, replay and other queues', (
    tester,
  ) async {
    String? choice;
    TvEndCard card(String name) =>
        (title: name, cover: null, play: () => choice = name);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final action = await showDialog<VoidCallback>(
                context: context,
                builder: (_) => TvEndScreen(
                  replay: () => choice = 'replay',
                  rows: {
                    'parts': [card('next'), card('later')],
                    'list': [card('queue')],
                  },
                  related: Future.value([card('related')]),
                ),
              );
              action?.call();
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    Future<void> check(List<LogicalKeyboardKey> keys, String expected) async {
      choice = null;
      await tester.tap(find.text('open'));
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
