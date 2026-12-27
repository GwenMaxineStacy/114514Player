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
        timestamp += interval;
        final log = budget.recordFrame(
          vsyncUs: timestamp,
          buildUs: build,
          rasterUs: raster,
          manual: manual,
          active: active,
        );
        if (log != null) lastLog = log;
      }
      return lastLog;
    }

    test('sustained demand probes above 48 only while frames are healthy', () {
      frames(181, active: 48);
      expect(budget.cap, 48);
      for (var i = 0; i < 12; i++) {
        budget.select([DanmakuElem(weight: 5)], manual: 0, active: budget.cap);
        frames(60, active: budget.cap);
      }
      expect(budget.cap, 64);
      frames(60, active: 64, raster: 21000);
      expect(budget.cap, 51);
    });

    test('a single 180 ms stall does not reduce density', () {
      frames(51, active: 40);
      frames(1, interval: 180000, active: 40);
      expect(budget.cap, 48);
    });

    test('late callbacks with spare draw time do not starve Chromecast', () {
      budget.updateRefreshRate(59.94);
      for (var i = 0; i < 1800; i++) {
        timestamp += i % 3 == 0 ? 33367 : 16684;
        budget.recordFrame(
          vsyncUs: timestamp,
          vsyncDelayUs: 11000,
          buildUs: 1100,
          rasterUs: 3400,
          manual: 0,
          active: budget.cap,
        );
      }
      expect(budget.cap, greaterThanOrEqualTo(40));
      expect(budget.weight(0), lessThanOrEqualTo(1));
      // Include a full window after the mixed transition window.
      frames(121, active: budget.cap, raster: 22000);
      expect(budget.cap, lessThan(40));
    });

    test('late callbacks recover the minimum cap after raster load clears', () {
      budget.updateRefreshRate(59.94);
      for (var i = 0; i < 2400; i++) {
        frames(1, interval: 33367, active: budget.cap, raster: 24000);
      }
      expect(budget.cap, 3);
      // Chromecast: callback delay fluctuates across 35% of a refresh
      // even when build and raster together take less than 10 ms.
      for (var i = 0; i < 450; i++) {
        timestamp += i % 3 == 0 ? 33367 : 16684;
        budget.recordFrame(
          vsyncUs: timestamp,
          vsyncDelayUs: (i ~/ 45).isEven ? 7350 : 5340,
          buildUs: 2600,
          rasterUs: 6800,
          manual: 0,
          active: budget.cap,
        );
      }
      expect(budget.cap, greaterThan(3));
      final recovered = budget.cap;
      frames(90, interval: 33367, active: recovered, raster: 24000);
      expect(budget.cap, lessThan(recovered));
    });

    test('late callbacks during sparse scenes preserve spare capacity', () {
      budget.updateRefreshRate(59.94);
      // Chromecast 1080p25: 3–5 visible comments at 46–49 callbacks/s.
      for (final (load, build, raster, delay) in [
        (5, 1615, 8513, 7102),
        (4, 1357, 7232, 8780),
        (3, 1382, 5495, 7341),
        (3, 1268, 6951, 8438),
        (4, 1192, 6985, 6938),
      ]) {
        for (var i = 0; i < 48; i++) {
          timestamp += i % 4 == 0 ? 33367 : 16684;
          budget.recordFrame(
            vsyncUs: timestamp,
            vsyncDelayUs: delay,
            buildUs: build,
            rasterUs: i % 16 == 0 ? 18000 : raster,
            manual: 0,
            active: load,
          );
        }
      }
      expect(budget.cap, 48);
      expect(budget.weight(0), 0);
      frames(100, active: 5, interval: 33367, raster: 24000);
      expect(budget.cap, lessThan(5));
    });

    test('short playback bursts after buffering can leave the floor', () {
      budget.updateRefreshRate(59.94);
      for (var i = 0; i < 2400; i++) {
        frames(1, interval: 33367, active: budget.cap, raster: 24000);
      }
      expect(budget.cap, 3);
      // Chromecast repeatedly buffered after only one or two valid windows.
      for (final delay in [7272, 8552, 9242]) {
        timestamp += 7000000;
        for (var i = 0; i < 47; i++) {
          timestamp += i % 3 == 0 ? 33367 : 16684;
          budget.recordFrame(
            vsyncUs: timestamp,
            vsyncDelayUs: delay,
            buildUs: 1372,
            rasterUs: 6210,
            manual: 0,
            active: 3,
          );
        }
        expect(budget.cap, 4);
      }
      frames(120, interval: 33367, active: 4, raster: 24000);
      expect(budget.cap, 3);
    });

    test('Hisense partial refresh gaps do not ratchet the filter up', () {
      for (var second = 0; second < 40; second++) {
        frames(57, active: budget.cap, raster: 9200);
        frames(3, active: budget.cap, interval: 25104, raster: 9200);
      }
      expect(budget.cap, 48);
      expect(budget.weight(0), 0);
    });

    test('real repeated refresh misses still reduce the limit', () {
      for (var second = 0; second < 3; second++) {
        frames(58, active: budget.cap);
        frames(1, interval: 33334, active: budget.cap);
      }
      expect(budget.cap, 47);
    });

    test('undo a mild cut when lowering the load has no effect', () {
      frames(119, interval: 16950, active: 48);
      expect(budget.cap, 47);
      frames(59, interval: 16950, active: 47);
      expect(budget.cap, 48);
      expect(budget.weight(0), 0);
      frames(295, interval: 16950, active: 48);
      expect(budget.cap, 48);
    });

    test('two small deficits in three windows are detected', () {
      frames(60, interval: 16950, active: 40);
      frames(60, active: 40);
      frames(59, interval: 16950, active: 40);
      expect(budget.cap, 39);
    });

    test('waits for existing comments to drain before cutting again', () {
      frames(31, interval: 33334, active: 24);
      final limit = budget.cap;
      expect(limit, inInclusiveRange(18, 23));
      frames(90, interval: 33334, active: 24);
      expect(budget.cap, limit);
      expect(budget.weight(0), 1);
    });

    test('tracks a device ceiling between old density steps', () {
      for (var second = 0; second < 60; second++) {
        final load = budget.cap;
        if (load > 33) {
          frames(55, interval: 18200, active: load);
        } else {
          frames(60, active: load);
        }
        if (second > 20) expect(budget.cap, inInclusiveRange(32, 34));
      }
    });

    test('cadence: Hisense stable 20ms vsync under nominal 60 Hz', () {
      for (var i = 0; i < 600; i++) {
        budget.updateRefreshRate(60.000004);
        frames(1, interval: i.isEven ? 19879 : 20121, build: 554, raster: 2858);
      }
      expect(budget.cap, 48);
      expect(budget.targetFps, 50);
      frames(121, interval: 16667);
      expect(budget.targetFps, 60);
    });

    test('Hisense 50 Hz composition recovers density at 10 ms raster', () {
      frames(101, interval: 20000, build: 636, raster: 10634, active: 26);
      expect(budget.targetFps, 50);
      expect(budget.cap, 48);
      frames(50, interval: 20000, raster: 21000, active: 26);
      expect(budget.cap, 21);
      frames(150, interval: 20000, build: 635, raster: 9494, active: 18);
      expect(budget.cap, 23);
      expect(budget.weight(2), 2);
    });

    test('50 Hz scales the stage budget and long gap threshold', () {
      budget.updateRefreshRate(50);
      final log = frames(251, interval: 20000, build: 18000, raster: 20000);
      expect(log, contains('target=50.00 slow=0/50'));
      expect(budget.cap, 48);
      expect(frames(36, interval: 28000), contains('longGaps=0'));
      expect(budget.cap, 16);
      expect(frames(32, interval: 32000, active: 16), contains('longGaps=32'));
      expect(budget.cap, 16);
      frames(50, interval: 20000, raster: 20001, active: 16);
      expect(budget.cap, 16);
      frames(150, interval: 20000, active: 16);
      expect(budget.cap, 18);
    });

    test('rate changes discard partial windows and consecutive dips', () {
      frames(60, interval: 16950);
      frames(30, raster: 25000);
      budget.updateRefreshRate(50);
      frames(50, interval: 20409);
      expect(budget.cap, 48);
      budget.updateRefreshRate(50);
      frames(50, interval: 20409);
      expect(budget.cap, 19);
      budget.updateRefreshRate(60);
      expect(budget.cap, 19);
      // A real missed refresh every fifth frame also averages 50 fps.
      frames(1);
      for (var i = 0; i < 10; i++) {
        frames(4, interval: 16667, active: 19);
        frames(1, interval: 33334, active: 19);
      }
      expect(budget.targetFps, 60);
      expect(budget.cap, 16);
    });

    test('fractional refresh retains its own frame budget', () {
      budget.updateRefreshRate(59.94);
      frames(61, interval: 16684, build: 16684);
      expect(budget.cap, 48);
      final log = frames(60, interval: 16684, build: 16685);
      expect(log, contains('target=59.94 slow=60/60'));
    });

    test('invalid and high display rates use the 60 fps limit', () {
      for (final hz in [0.0, -1.0, double.nan, double.infinity, 120.0]) {
        budget
          ..updateRefreshRate(50)
          ..updateRefreshRate(hz);
        expect(budget.targetFps, 60);
      }
    });

    test('low cadence raises the filter and reduces total capacity', () {
      final initial = budget.cap;
      final log = frames(31, interval: 33334, manual: 4);
      expect(budget.cap, lessThan(initial));
      expect(budget.weight(4), 5);
      expect(log, contains('fps=30.0 target=60'));
      expect(log, contains('slow=30/30 manual=4 weight=5 cap=${budget.cap}'));
    });

    test('steady vsync tolerates mixed raster times within the mean budget', () {
      for (var i = 0; i <= 1200; i++) {
        frames(
          1,
          active: budget.cap.clamp(3, 20),
          build: 440,
          raster: i % 3 == 0 ? 17500 : 15300,
        );
      }
      expect(budget.cap, 48);
      expect(budget.weight(0), 0);
      frames(60, active: 20, build: 440, raster: 19000);
      expect(budget.cap, lessThan(20));
    });

    test('either pipeline stage can exceed the 60 fps frame budget', () {
      frames(61, build: 18000);
      expect(budget.weight(0), 1);
      budget.resetSample();
      frames(61, raster: 18000, active: budget.cap);
      expect(budget.weight(0), 2);
    });

    test('persistent frame gaps reduce density even with a fast raster', () {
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
      expect(budget.weight(3), 4);
      expect(budget.cap, 4);
    });

    test('Chromecast holds when a 20% cut does not improve cadence', () {
      final items = List.generate(40, (i) => DanmakuElem(weight: i % 11));
      frames(45, interval: 22728, active: 12, raster: 3400);
      expect(budget.cap, 10);
      frames(264, interval: 22728, active: 10, raster: 3400);
      expect(budget.weight(0), 1);
      expect(budget.cap, 10);
      final admitted = budget.select(items, manual: 0, active: 5);
      expect(admitted, hasLength(5));
      expect(admitted.every((item) => item.weight >= 1), isTrue);
      frames(44, interval: 22728, active: 10);
      expect(budget.cap, 8);
    });

    test('unchanged cadence after cuts stops the minute-long ratchet', () {
      frames(45, interval: 22728, active: 12);
      for (var second = 0; second < 60; second++) {
        frames(44, interval: 22728, active: budget.cap);
      }
      expect(budget.cap, 8);
      expect(budget.weight(0), 2);
      frames(32, interval: 31250, active: 8, raster: 23000);
      expect(budget.cap, lessThan(8));
      frames(181, active: 5);
      expect(budget.weight(0), lessThan(3));
    });

    test('59.94 Hz maintains full density and can recover after a dip', () {
      frames(241, interval: 16684);
      expect(budget.cap, 48);
      frames(30, interval: 33334);
      expect(budget.weight(0), 1);
      frames(179, interval: 16684, active: 16);
      expect(budget.cap, 16);
      frames(1, interval: 16684, active: 16);
      expect(budget.cap, 18);
    });

    test('a small sustained deficit matters but a single dip does not', () {
      frames(60, interval: 16950);
      expect(budget.cap, 48);
      frames(59, interval: 16950);
      expect(budget.weight(0), 1);
      budget.resetSample();
      frames(60, interval: 16950);
      frames(61, interval: 16684);
      expect(budget.weight(0), 1);
    });

    test('a lone comment does not drive the filter to maximum', () {
      frames(361, interval: 30000, raster: 29000, active: 1);
      expect(budget.weight(4), 4);
      expect(budget.cap, 48);
    });

    test('empty intervals do not span seek or activity changes', () {
      frames(61, raster: 20000);
      frames(60, raster: 20000, active: 16);
      budget
        ..updateActivity(0, 15000)
        ..updateActivity(0, 1000)
        ..updateActivity(0, 2000)
        ..updateActivity(1, 2100)
        ..updateActivity(0, 3000);
      expect(budget.weight(4), 5);
      budget.updateActivity(0, 4500);
      expect(budget.weight(4), 4);
    });

    test(
      'recovers gradually after sustained health and honors manual changes',
      () {
        final initial = budget.cap;
        frames(61, raster: 22000);
        frames(120, active: 16);
        expect(budget.weight(6), 7);
        expect(budget.weight(11), 11);
        frames(60, active: 16);
        expect(budget.weight(6), 6);
        expect(budget.cap, 18);
        frames(2400, active: 16);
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
      for (var second = 0; second < 100; second++) {
        frames(60, raster: 20000, active: budget.cap);
      }
      expect(budget.cap, 3);
      expect(budget.weight(0), 10);
      expect(budget.weight(11), 11);
      budget
        ..updateActivity(0, 0)
        ..updateActivity(0, 1500);
      expect(budget.weight(0), 9);
      expect(budget.cap, 8);
      for (var ms = 3000; ms <= 15000; ms += 1500) {
        budget.updateActivity(0, ms);
      }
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

    test('a busy scrolling lane leaves a slot for a fixed message', () {
      final calls = <int>[];
      budget.dispatch(
        [
          for (var i = 0; i < 200; i++) DanmakuElem(weight: 10, mode: 1),
          DanmakuElem(weight: 9, mode: 5),
          DanmakuElem(weight: 8, mode: 7),
        ],
        manual: 0,
        active: budget.cap - 1,
        add: (item) {
          calls.add(item.mode);
          return item.mode == 5;
        },
      );
      expect(calls, [1, 1, 5]);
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

    test(
      'large candidate bucket keeps top weights and self deterministically',
      () {
        frames(61, build: 21000);
        final items = List.generate(
          300,
          (index) => DanmakuElem(weight: index.isEven ? 9 : 4, mode: 1),
        );
        items[150] = DanmakuElem(weight: 0, mode: 5, isSelf: true);
        final retained = budget.select(items, manual: 5, active: 2).toList();
        expect(retained.length + 2, budget.cap);
        expect(retained.where((item) => item.isSelf), hasLength(1));
        expect(retained.last.isSelf, isTrue);
        expect(
          retained.take(retained.length - 1),
          [for (int i = 0; i < retained.length - 1; i++) items[i * 2]],
        );
        expect(
          retained.every((item) => item.isSelf || item.weight >= 9),
          isTrue,
        );
      },
    );
  });

  group('TV danmaku viewport', () {
    late DanmakuController<DanmakuExtra> controller;
    late TvDanmakuBudget budget;
    setUp(() => budget = TvDanmakuBudget());

    Widget screen({
      double width = 720,
      double fontSize = 20,
      DanmakuOption? option,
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
              option: option ?? DanmakuOption(fontSize: fontSize),
              size: size,
              visible: visible,
              blocked: blocked,
            ),
          ),
        ),
      );
    }

    for (final hz in [50.0, 59.94, 60.0, 100.0, 119.88, 120.0]) {
      testWidgets('cadence: uniform scroll at $hz Hz', (tester) async {
        final display = tester.view.display;
        addTearDown(display.resetRefreshRate);
        display.refreshRate = hz == 50 ? 60.000004 : hz;
        await tester.pumpWidget(screen());
        controller.addDanmaku(DanmakuContentItem('scroll'));
        await tester.pump();
        final item = controller.scrollDanmaku.first.single;
        var last = item.xPosition;
        var time = 0;
        final steps = <double>[];
        for (var i = 1; i <= 120; i++) {
          final now = (i * 1000000 / hz).round() + (i.isOdd ? -121 : 0);
          await tester.pump(Duration(microseconds: now - time));
          time = now;
          if (last != item.xPosition) steps.add(last - item.xPosition);
          last = item.xPosition;
        }
        expect(steps.length, hz <= 60 ? 120 : 60);
        if (hz > 60) expect(budget.targetFps, hz / 2);
        steps.sort();
        expect(steps.last / steps.first, lessThan(1.02));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('fixed comments keep their progress across speed changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        screen(option: const DanmakuOption(staticDuration: 4)),
      );
      controller.pause();
      controller.addDanmaku(DanmakuContentItem('fixed', type: .top));
      final item = controller.staticDanmaku.nonNulls.single;
      final now = item.drawTick!;
      item.drawTick = now - 3000;
      await tester.pumpWidget(
        screen(option: const DanmakuOption(staticDuration: 2)),
      );
      expect(now - item.drawTick!, 1500);
      await tester.pumpWidget(
        screen(option: const DanmakuOption(staticDuration: 4)),
      );
      expect(now - item.drawTick!, 3000);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('speed changes only affect future scroll distance', (
      tester,
    ) async {
      await tester.pumpWidget(
        screen(option: const DanmakuOption(duration: 10)),
      );
      controller.addDanmaku(DanmakuContentItem('scroll'));
      await tester.pump();
      final item = controller.scrollDanmaku.first.single;
      const frame = Duration(microseconds: 16667);
      for (var i = 0; i < 30; i++) {
        await tester.pump(frame);
      }
      final before = item.xPosition;
      await tester.pump(frame);
      final step = before - item.xPosition;
      expect(step, greaterThan(0));
      final position = item.xPosition;
      await tester.pumpWidget(screen(option: const DanmakuOption(duration: 5)));
      expect(item.xPosition, closeTo(position, .01));
      await tester.pump(frame);
      expect(position - item.xPosition, closeTo(2 * step, .05));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('scroll absorbs an isolated missed frame and catches up', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      controller.addDanmaku(DanmakuContentItem('scroll'));
      await tester.pump();
      final item = controller.scrollDanmaku.first.single;
      final start = item.xPosition;
      const frame = Duration(microseconds: 16667);
      await tester.pump(frame);
      final step = start - item.xPosition;
      for (var i = 0; i < 25; i++) {
        final before = item.xPosition;
        await tester.pump(i == 0 ? frame * 2 : frame);
        expect(
          before - item.xPosition,
          inInclusiveRange(step * .8, step * 1.2),
        );
      }
      expect(start - item.xPosition, closeTo(27 * step, step * .1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('bursts of late and early frames never reverse scrolling', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      controller.addDanmaku(DanmakuContentItem('scroll'));
      await tester.pump();
      final item = controller.scrollDanmaku.first.single;
      final start = item.xPosition;
      await tester.pump(const Duration(microseconds: 16667));
      final step = start - item.xPosition;
      for (final interval in [25000, 16667, 8333]) {
        for (var i = 0; i < 4; i++) {
          final before = item.xPosition;
          await tester.pump(Duration(microseconds: interval));
          expect(
            before - item.xPosition,
            inInclusiveRange(step * .5, step * 1.5),
          );
        }
      }
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
      expect(start - item.xPosition, closeTo(43 * step, step * .1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('moving comments follow display changes and cap at 60', (
      tester,
    ) async {
      final display = tester.view.display;
      addTearDown(display.resetRefreshRate);
      display.refreshRate = 50;
      await tester.pumpWidget(screen());
      expect(budget.targetFps, 50);
      controller.addDanmaku(DanmakuContentItem('scroll'));
      await tester.pump();
      final item = controller.scrollDanmaku.first.single;
      for (final hz in [59.94, 60.0, 50.0, 120.0]) {
        display.refreshRate = hz;
        await tester.pump(const Duration(milliseconds: 50));
        expect(budget.targetFps, hz > 60 ? 60 : hz);
      }
      final position = item.xPosition;
      await tester.pump(const Duration(microseconds: 8333));
      expect(item.xPosition, position);
      await tester.pump(const Duration(microseconds: 8334));
      expect(item.xPosition, lessThan(position));
      await tester.pumpWidget(const SizedBox.shrink());
    });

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

    testWidgets('live and fixed items share the cap and keep self messages', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      for (int frame = 0; frame <= 900; frame++) {
        budget.recordFrame(
          vsyncUs: frame * 33334,
          buildUs: 800,
          // Force sustained render overload to exercise the minimum cap.
          rasterUs: 20000,
          manual: 0,
          active: budget.cap.clamp(3, 8),
        );
      }
      expect(budget.cap, 3);
      expect(controller.addDanmaku(DanmakuContentItem('one')), isTrue);
      expect(
        controller.addDanmaku(DanmakuContentItem('two', type: .top)),
        isTrue,
      );
      expect(controller.addDanmaku(DanmakuContentItem('three')), isTrue);
      expect(controller.addDanmaku(DanmakuContentItem('four')), isFalse);
      expect(
        controller.addDanmaku(DanmakuContentItem('mine', selfSend: true)),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('equal option instances do not dirty the layers', (
      tester,
    ) async {
      double optionSize = 20;
      final first = DanmakuOption(fontSize: optionSize);
      await tester.pumpWidget(screen(option: first));
      controller.pause();
      controller.addDanmaku(DanmakuContentItem('fixed', type: .top));
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      final second = DanmakuOption(fontSize: optionSize);
      expect(identical(first, second), isFalse);
      await tester.pumpWidget(screen(option: second));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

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
