import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/danmaku/tv_danmaku.dart';
import 'package:PiliPlus/pages/danmaku/tv_danmaku_screen.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/rendering.dart' show RenderClipRect;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('TV danmaku timeline', () {
    late TvDanmakuTimeline timeline;
    setUp(() => timeline = TvDanmakuTimeline());

    test('250 ms ticks cover each 100 ms bucket once, including the start', () {
      final positions = [250, 250, 299, 500, 750, 1000];
      expect(
        positions.expand((position) => timeline.advance(position, speed: 1)),
        List.generate(11, (index) => index * 100),
      );
    });

    test(
      'resumes, seeks and resets do not flood the screen with old items',
      () {
        expect(timeline.advance(62000, speed: 1), [62000]);
        expect(timeline.advance(90000, speed: 1), [90000]);
        expect(timeline.advance(4000, speed: 1), [4000]);
        expect(timeline.advance(4250, speed: 1), [4100, 4200]);
        timeline.reset();
        expect(timeline.advance(4500, speed: 1), [4500]);
      },
    );

    test('fast playback crosses a segment boundary without gaps', () {
      expect(timeline.advance(359750, speed: 3), [359700]);
      expect(
        timeline.advance(360500, speed: 3),
        List.generate(8, (index) => 359800 + index * 100),
      );
    });

    test('retries only unread buckets when a segment arrives late', () {
      expect(timeline.advance(359750, speed: 1), [359700]);
      expect(
        timeline.advance(360000, speed: 1, ready: (time) => time < 360000),
        [359800, 359900],
      );
      expect(timeline.advance(360250, speed: 1), [360000, 360100, 360200]);
      expect(timeline.advance(360250, speed: 1), isEmpty);
    });

    test('slow loading has a bounded backlog and seeking cancels it', () {
      for (int time = 0; time <= 1250; time += 250) {
        expect(timeline.advance(time, speed: 1, ready: (_) => false), isEmpty);
      }
      expect(timeline.advance(1500, speed: 1), [
        1000,
        1100,
        1200,
        1300,
        1400,
        1500,
      ]);
      expect(timeline.advance(1750, speed: 1, ready: (_) => false), isEmpty);
      expect(timeline.advance(30000, speed: 1), [30000]);
    });
  });

  group('TV adaptive danmaku', () {
    late TvDanmakuBudget budget;
    late int timestamp;
    setUp(() {
      budget = TvDanmakuBudget();
      timestamp = 0;
    });

    String? frames(
      int count, {
      int interval = 16667,
      int build = 4000,
      int raster = 5000,
      int manual = 0,
      int active = 20,
    }) {
      String? lastLog;
      for (int index = 0; index < count; index++) {
        final log = budget.recordFrame(
          vsyncUs: timestamp,
          buildUs: build,
          rasterUs: raster,
          manual: manual,
          active: active,
        );
        if (log != null) lastLog = log;
        timestamp += interval;
      }
      return lastLog;
    }

    test('low cadence raises the filter and reduces total capacity', () {
      final initial = budget.cap;
      final log = frames(31, interval: 33334, manual: 4);
      expect(budget.cap, lessThan(initial));
      expect(budget.weight(4), 5);
      expect(log, contains('fps=30.0 target=60'));
      expect(log, contains('slow=30/30 manual=4 weight=5 cap=${budget.cap}'));
    });

    test('either pipeline stage can exceed the 60 fps frame budget', () {
      frames(61, build: 18000);
      expect(budget.weight(0), 1);
      frames(60, raster: 18000);
      expect(budget.weight(0), 2);
    });

    test('Hisense frame gaps with five items do not escalate filtering', () {
      final log = frames(
        231,
        interval: 45455,
        build: 771,
        raster: 4408,
        active: 5,
        manual: 3,
      );
      expect(log, contains('fps=22.0'));
      expect(log, contains('longGaps=22 busy=0'));
      expect(budget.weight(3), 3);
      expect(budget.cap, 48);
    });

    test('brief dips below six items do not reset the filter', () {
      frames(331, interval: 33334);
      expect(budget.weight(0), 2);
      budget.updateActivity(2, 1000);
      frames(30, interval: 33334, active: 2);
      budget.updateActivity(6, 2000);
      expect(budget.weight(4), 6);
      budget.updateActivity(3, 3000);
      budget.updateActivity(2, 5500);
      expect(budget.weight(4), 6);
      budget.updateActivity(2, 6000);
      expect(budget.weight(4), 4);
      expect(budget.cap, 48);
    });

    test('compositor gaps leave an existing overload limit in place', () {
      frames(241, raster: 20000);
      expect(budget.weight(0), 4);
      frames(60, interval: 33334);
      expect(budget.weight(0), 4);
    });

    test('a slow compositor with sparse comments keeps the chosen filter', () {
      frames(181, interval: 30000, raster: 29000, active: 2);
      expect(budget.weight(3), 3);
      expect(budget.cap, 48);
    });

    test('sparse ongoing comments recover even without more frame samples', () {
      frames(721, raster: 20000);
      budget
        ..updateActivity(5, 1000)
        ..updateActivity(2, 3500)
        ..updateActivity(1, 4000);
      expect(budget.weight(4), 4);
      expect(budget.cap, 48);
      final item = DanmakuElem(weight: 4);
      expect(budget.select([item], manual: 4, active: 1), [item]);
    });

    test(
      'recovers gradually after sustained health and honors manual changes',
      () {
        final initial = budget.cap;
        frames(61, raster: 22000);
        frames(120);
        expect(budget.weight(6), 7);
        expect(budget.weight(11), 11);
        frames(60);
        expect(budget.weight(6), 6);
        expect(budget.cap, initial);
      },
    );

    test('single stalls, pauses and idle intervals do not create pressure', () {
      frames(30);
      frames(1, build: 30000);
      frames(30);
      timestamp += 5000000;
      frames(30, raster: 20000);
      budget.resetSample();
      frames(61);
      expect(budget.weight(0), 0);
    });

    test('empty screen recovers from overload without lowering the floor', () {
      frames(721, raster: 20000);
      expect(budget.weight(0), 10);
      expect(budget.weight(11), 11);
      budget
        ..updateActivity(0, 0)
        ..updateActivity(0, 3000);
      expect(budget.weight(0), 0);
      expect(budget.weight(9), 9);
    });

    test('ranks all types together and keeps playback order and self', () {
      final items = [
        DanmakuElem(weight: 3, mode: 1),
        DanmakuElem(weight: 7, mode: 4),
        DanmakuElem(weight: 0, mode: 5, isSelf: true),
        DanmakuElem(weight: 9, mode: 7),
        DanmakuElem(weight: 7, mode: 1),
      ];
      expect(
        budget.select(items, manual: 2, active: budget.cap - 3),
        [items[1], items[2], items[3]],
      );
      expect(budget.select(items, manual: 8, active: 0), [items[2], items[3]]);
      expect(budget.select(items, manual: 11, active: budget.cap), [items[2]]);
      expect(budget.select(items, manual: 0, active: budget.cap + 1), [
        items[2],
      ]);
    });

    test('one cap covers the entire batch across several media buckets', () {
      frames(61, build: 21000);
      final items = List.generate(
        150,
        (index) => DanmakuElem(
          progress: index ~/ 50 * 100,
          weight: index % 11,
        ),
      );
      final retained = budget.select(items, manual: 7, active: 5);
      expect(retained.length + 5, budget.cap);
      expect(retained.every((item) => item.weight >= budget.weight(7)), isTrue);
      expect(retained.last.progress, 200);
    });
  });

  group('TV danmaku viewport', () {
    late DanmakuController<DanmakuExtra> controller;
    late TvDanmakuBudget budget;
    setUp(() => budget = TvDanmakuBudget());

    Widget screen({
      double width = 720,
      double fontSize = 20,
      bool blocked = false,
      bool visible = true,
    }) {
      final size = Size(width, 320);
      return MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: TvDanmakuScreen(
              createdController: (value) => controller = value,
              budget: budget,
              option: DanmakuOption(fontSize: fontSize),
              size: size,
              visible: visible,
              blocked: blocked,
            ),
          ),
        ),
      );
    }

    testWidgets(
      'shrink clips all layers and preserves travel through a font change',
      (tester) async {
        await tester.pumpWidget(screen());
        controller
          ..addDanmaku(DanmakuContentItem('scroll'))
          ..addDanmaku(DanmakuContentItem('fixed', type: .top));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final item = controller.scrollDanmaku.first.single;
        final oldWidth = item.width;
        final progress = (720 - item.xPosition) / (720 + oldWidth);
        expect(progress, greaterThan(0));
        expect(item.xPosition, greaterThan(400));
        controller.pause();
        await tester.pumpWidget(screen(width: 400, fontSize: 14));
        final clip = tester.renderObject<RenderClipRect>(find.byType(ClipRect));
        expect(clip.clipBehavior, Clip.hardEdge);
        expect(
          clip.describeApproximatePaintClip(clip.child!),
          const Rect.fromLTWH(0, 0, 400, 320),
        );
        expect(
          find.descendant(
            of: find.byType(ClipRect),
            matching: find.byType(CustomPaint),
          ),
          findsNWidgets(3),
        );
        expect(item.width, lessThan(oldWidth));
        expect(
          (400 - item.xPosition) / (400 + item.width),
          closeTo(progress, 0.00001),
        );
        final fixed = controller.staticDanmaku.nonNulls.single;
        expect(fixed.xPosition, (400 - fixed.width) / 2);
        expect(controller.findSingleDanmaku(const Offset(401, 1)), isNull);
        await tester.pumpWidget(screen());
        expect(
          (720 - item.xPosition) / (720 + item.width),
          closeTo(progress, 0.00001),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('pause survives buffering and hiding releases every layer', (
      tester,
    ) async {
      await tester.pumpWidget(screen(blocked: true));
      expect(controller.running, isFalse);
      controller
        ..pause()
        ..addDanmaku(DanmakuContentItem('mine', selfSend: true))
        ..addDanmaku(DanmakuContentItem('fixed', type: .bottom))
        ..addDanmaku(
          SpecialDanmakuContentItem(
            'special',
            duration: 10000,
            color: Colors.white,
            fontSize: 16,
            translateXTween: Tween(begin: 0.0, end: 1.0),
            translateYTween: Tween(begin: 0.0, end: 1.0),
          ),
        );
      await tester.pumpWidget(screen());
      expect(controller.running, isFalse);
      controller.resume();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final item = controller.scrollDanmaku.first.single;
      final left = item.xPosition;
      expect(left, lessThan(720));
      await tester.pumpWidget(screen(blocked: true));
      await tester.pump(const Duration(seconds: 3));
      expect(item.xPosition, left);
      controller.pause();
      await tester.pumpWidget(screen());
      await tester.pump(const Duration(seconds: 3));
      expect(item.xPosition, left);
      controller.resume();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(item.xPosition, closeTo(left - (720 + item.width) * 0.025, 0.001));
      await tester.pumpWidget(screen(visible: false));
      expect(controller.running, isFalse);
      expect(controller.scrollDanmaku.expand((track) => track), isEmpty);
      expect(controller.staticDanmaku.nonNulls, isEmpty);
      expect(controller.specialDanmaku, isEmpty);
      expect(item.image, isNull);
      expect(controller.addDanmaku(DanmakuContentItem('hidden')), isFalse);
      await tester.pumpWidget(screen());
      expect(controller.running, isTrue);
      expect(controller.addDanmaku(DanmakuContentItem('next')), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(controller.running, isFalse);
      expect(controller.addDanmaku(DanmakuContentItem('late')), isFalse);
    });
  });
}
