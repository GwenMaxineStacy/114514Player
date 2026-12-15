import 'package:PiliPlus/plugin/pl_player/playback.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_segments.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetxController, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';


class _Progress extends PlaybackPublisher implements Playback {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  void emit(int ms) => positionController.add(Duration(milliseconds: ms));
}

class _Config with BlockConfigMixin {}

class _Blocks extends GetxController with BlockMixin {
  @override
  final _Progress player = _Progress();
  @override
  final blockConfig = _Config();
  @override
  bool get isUgc => true;
  @override
  bool get autoPlay => true;

  final seeks = <int>[];
  @override
  Future<void> seekTo(Duration duration) async {
    seeks.add(duration.inMilliseconds);
    player.emit(duration.inMilliseconds);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

class _Controls implements PlPlayerController {
  _Controls(this.videoPlayerController);
  @override
  final Playback videoPlayerController;
  @override
  final tvResumePosition = ValueNotifier<Duration?>(null);
  @override
  final isSeeking = RxBool(false);
  @override
  final showControls = RxBool(false);
  @override
  bool get isLive => false;
  int playbackToggles = 0;
  @override
  Future<void> onDoubleTapCenter() async => playbackToggles++;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

const _skipped = '已跳过赞助 · 按返回取消';
const _undone = '已取消跳过 · 按确定重新跳过';

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    await GStorage.setting.put(SettingBoxKey.blockTrack, false);
  });
  tearDownAll(Hive.close);

  late _Blocks blocks;
  late _Controls controls;
  Future<void> advanceTo(WidgetTester tester, int ms) async {
    blocks.player.emit(ms);
    // Deliver the position stream and asynchronous seek, then render at the same clock time.
    await tester.pump();
    await tester.pump();
  }

  Future<void> mount(WidgetTester tester) async {
    final old = isTelevision;
    isTelevision = true;
    blocks = _Blocks();
    controls = _Controls(blocks.player);
    addTearDown(() async {
      isTelevision = old;
      blocks.resetBlock();
      await blocks.player.dispose();
      controls.tvResumePosition.dispose();
    });
    blocks.handleSBData([
      SegmentItemModel(
        category: 'sponsor',
        segment: [28133, 35500],
        uuid: 'auto',
        videoDuration: 60000,
      ),
    ]);
    expect(blocks.playbackSegments.single.skipType, SkipType.alwaysSkip);
    await tester.pumpWidget(
      MaterialApp(
        home: TvVideoBackScope(
          controller: controls,
          undoSkip: () => blocks.toggleTvSkip(undo: true),
          child: TvPlayerFocus(
            controller: controls,
            externalBack: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const SizedBox.expand(),
                Positioned(
                  left: 24,
                  bottom: 24,
                  child: ValueListenableBuilder(
                    valueListenable: blocks.tvSkipNotice,
                    builder: (_, notice, _) => notice == null
                        ? const SizedBox.shrink()
                        : TvSkipHint(
                            title: notice.item.segmentType.shortTitle,
                            state: notice.state,
                            redo: () => blocks.toggleTvSkip(undo: false),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await advanceTo(tester, 27000);
    expect(blocks.seeks, isEmpty);
    expect(find.byType(TvSkipHint), findsNothing);
    await advanceTo(tester, 28133);
    expect(blocks.seeks, [35500]);
  }

  testWidgets('286 automatic sponsor hint lasts exactly five seconds', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text(_skipped), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(_skipped)).dx,
      greaterThanOrEqualTo(24),
    );
    await tester.pump(const Duration(milliseconds: 4999));
    expect(find.text(_skipped), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(TvSkipHint), findsNothing);
    expect(blocks.tvSkipNotice.value, isNull);
    expect(blocks.seeks, [35500]);
  });

  testWidgets('286 disabling notices preserves automatic seek', (tester) async {
    await GStorage.setting.put(SettingBoxKey.blockToast, false);
    addTearDown(() => GStorage.setting.delete(SettingBoxKey.blockToast));
    await mount(tester);
    expect(find.byType(TvSkipHint), findsNothing);
    expect(blocks.tvSkipNotice.value, isNull);
  });

  testWidgets(
    '287 route back and OK repeat three times with renewed deadlines',
    (tester) async {
      await mount(tester);
      final expected = [35500];
      for (final key in [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter,
      ]) {
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(_skipped), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expected.add(28133);
        expect(blocks.seeks, expected);
        expect(find.text(_undone), findsOneWidget);
        blocks.player.emit(31000);
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(_undone), findsOneWidget);
        expect(blocks.seeks, expected);
        await tester.sendKeyEvent(key);
        await tester.pump();
        expected.add(35500);
        expect(blocks.seeks, expected);
        expect(find.text(_skipped), findsOneWidget);
        expect(controls.playbackToggles, 0);
      }
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(TvSkipHint), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(controls.playbackToggles, 1);
      expect(blocks.seeks, expected);
    },
  );

  testWidgets(
    '287 watching through the undone range clears redo and rearms skip',
    (tester) async {
      await mount(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await advanceTo(tester, 35499);
      expect(find.text(_undone), findsOneWidget);
      expect(blocks.seeks, [35500, 28133]);
      await advanceTo(tester, 35500);
      expect(find.byType(TvSkipHint), findsNothing);
      await advanceTo(tester, 28133);
      expect(blocks.seeks, [35500, 28133, 35500]);
      expect(find.text(_skipped), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
