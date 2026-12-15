import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_segments.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetxController;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Blocks extends GetxController with BlockMixin {
  final seeks = <int>[];
  @override
  Future<void> seekTo(Duration duration) async =>
      seeks.add(duration.inMilliseconds);
  @override
  bool get isUgc => false;
  @override
  bool get isBlock => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);

  final sponsor = SegmentModel(
    uuid: 'a',
    segmentType: .sponsor,
    segment: (28133, 35500),
    skipType: .skipManually,
  );
  final highlight = SegmentModel(
    uuid: 'b',
    segmentType: .poi_highlight,
    segment: (42123, 42123),
    skipType: .showOnly,
  );
  testWidgets('chapters, both range actions, and one highlight stop', (
    tester,
  ) async {
    final items = tvSegments(
      [const ViewPointSegment(from: 2, end: .4, title: '开场')],
      [highlight, sponsor, sponsor],
      60000,
    );
    expect(items.map((item) => item.start), [2000, 28133, 42123]);
    expect(items.last.range, isNull);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final result = showDialog<({int ms, int index})>(
      context: tester.element(find.byType(SizedBox).first),
      builder: (_) => TvSegments(items: items, position: 6000),
    );
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(await result, (ms: 35500, index: 1));
  });
  testWidgets('left returns to range start, right selects a single highlight', (
    tester,
  ) async {
    final items = tvSegments([], [sponsor, highlight], 60000);
    expect(tvSegments([], [sponsor, highlight], 28000), isEmpty);
    await tester.pumpWidget(const MaterialApp(home: Text('video')));
    for (final startAtHighlight in [true, false]) {
      final result = showDialog<({int ms, int index})>(
        context: tester.element(find.text('video')),
        barrierColor: Colors.transparent,
        builder: (_) => TvSegments(
          items: items,
          position: startAtHighlight ? 43000 : 30000,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('video'), findsOneWidget);
      for (var step = 0; step < 2; step++) {
        await tester.sendKeyEvent(startAtHighlight
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(await result, startAtHighlight
          ? (ms: 28133, index: 0)
          : (ms: 42123, index: 1));
    }
  });

  testWidgets('automatic skip reports the skipped range and expires', (
    tester,
  ) async {
    final old = isTelevision;
    isTelevision = true;
    addTearDown(() => isTelevision = old);
    final blocks = _Blocks();
    await blocks.onSkip(SegmentModel(
      uuid: 'auto',
      segmentType: .sponsor,
      segment: (28133, 35500),
      skipType: .alwaysSkip,
    ));
    expect(blocks.seeks, [35500]);
    expect(blocks.tvSkipNotice.value?.state, TvSkipState.skipped);
    await tester.pump(const Duration(seconds: 5));
    expect(blocks.tvSkipNotice.value, isNull);
  });

  testWidgets('manual skip, undo, redo, undo and timeout', (tester) async {
    final old = isTelevision;
    isTelevision = true;
    addTearDown(() => isTelevision = old);
    final blocks = _Blocks();
    blocks.tvSkipNotice.value = (item: sponsor, state: TvSkipState.manual);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: blocks.tvSkipNotice,
          builder: (_, notice, _) => notice == null
              ? const SizedBox()
              : TvSkipHint(
                  title: '赞助',
                  state: notice.state,
                  redo: () => blocks.toggleTvSkip(undo: false),
                ),
        ),
      ),
    );
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.textContaining('按返回取消'), findsOneWidget);
      expect(blocks.toggleTvSkip(undo: true), isTrue);
      await tester.pump();
      expect(find.textContaining('按确定重新跳过'), findsOneWidget);
    }
    expect(blocks.seeks, [35500, 28133, 35500, 28133]);
    await tester.pump(const Duration(seconds: 5));
    expect(blocks.tvSkipNotice.value, isNull);
  });
}
