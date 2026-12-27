import 'dart:async';

import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TvSubtitleTimeline timeline;

  const english = '''
00:00:01.000 --> 00:00:03.000
Hello

00:00:04.000 --> 00:00:05.000
OK
''';
  const chinese = '''
00:00:02.000 --> 00:00:03.500
你好

00:00:02.100 --> 00:00:03.000
你好

00:00:04.000 --> 00:00:06.000
OK
''';

  Future<bool> select(int index, {bool secondary = false}) => timeline.select(
    index,
    secondary: secondary,
    load: (_) async {
      expect(index, greaterThan(0));
      return (isData: true, id: index == 1 ? english : chinese);
    },
  );

  setUp(() => timeline = TvSubtitleTimeline());

  test(
    'AI subtitle JSON cues follow TV timing and clear when disabled',
    () async {
      final track = Subtitle.fromJson({
        'id': 4,
        'lan': 'ai-en',
        'lan_doc': '英语',
        'type': 1,
        'subtitle_url': 'sub-ai',
      });
      expect(track.isAi, isTrue);
      expect(track.lanDoc, '英语（AI）');
      final bodies = {
        'sub-ai': [
          {'from': 1.25, 'to': 2.75, 'content': ' Hello &amp; welcome '},
        ],
      };
      final loaded = await timeline.select(
        1,
        secondary: false,
        load: (_) async => (
          isData: true,
          id: SubtitleUtils.json2Vtt(bodies[track.subtitleUrl]!),
        ),
      );
      expect(loaded, isTrue);
      expect(timeline.at(1249), '');
      expect(timeline.at(1250), 'Hello & welcome');
      expect(timeline.at(2750), '');
      expect(timeline.at(2000), 'Hello & welcome');
      await select(0);
      expect(timeline.at(2000), '');
    },
  );

  test(
    'independent cue boundaries, gaps, duplicates and backward seek',
    () async {
      await select(1);
      await select(2, secondary: true);
      expect(timeline.at(999), '');
      expect(timeline.at(1000), 'Hello');
      expect(timeline.at(2100), 'Hello\n你好');
      expect(timeline.at(3000), '你好');
      expect(timeline.at(3500), '');
      expect(timeline.at(4000), 'OK');
      expect(timeline.at(5000), 'OK');
      expect(timeline.at(6000), '');
      expect(timeline.at(2000), 'Hello\n你好');
    },
  );

  test('each track can be disabled independently', () async {
    expect(timeline.secondaryIndex.value, 0);
    await select(1);
    await select(2, secondary: true);
    await select(0);
    expect(timeline.at(2200), '你好');
    expect(timeline.secondaryIndex.value, 2);
    await select(1);
    await select(0, secondary: true);
    expect(timeline.at(2200), 'Hello');
    await select(0);
    expect(timeline.active, isFalse);
    expect(timeline.at(2200), '');
  });

  test('primary wins a duplicate selection in either order', () async {
    await select(2, secondary: true);
    await select(2);
    expect(timeline.secondaryIndex.value, 0);
    await timeline.select(
      2,
      secondary: true,
      load: (_) => fail('duplicate subtitle was fetched'),
    );
    expect(timeline.primaryIndex.value, 2);
    expect(timeline.secondaryIndex.value, 0);
    expect(timeline.at(2200), '你好');
  });

  test('late secondary cannot duplicate a newly selected primary', () async {
    final pending = Completer<SubtitleData?>();
    final secondary = timeline.select(
      1,
      secondary: true,
      load: (_) => pending.future,
    );
    await select(1);
    pending.complete((isData: true, id: english));
    await secondary;
    expect(timeline.secondaryIndex.value, 0);
    await select(0);
    expect(timeline.at(2200), '');
  });

  test('late response cannot replace a newer secondary selection', () async {
    final pending = Completer<SubtitleData?>();
    final old = timeline.select(
      1,
      secondary: true,
      load: (_) => pending.future,
    );
    await select(2, secondary: true);
    pending.complete((isData: true, id: english));
    expect(await old, isFalse);
    expect(timeline.secondaryIndex.value, 2);
    expect(timeline.at(2200), '你好');
  });

  for (final secondary in [false, true]) {
    test(
      'only a newer request on the same track supersedes secondary=$secondary',
      () async {
        final pending = Completer<SubtitleData?>();
        late bool Function() isStale;
        final old = timeline.select(
          1,
          secondary: secondary,
          load: (stale) {
            isStale = stale;
            return pending.future;
          },
        );
        await select(2, secondary: !secondary);
        expect(isStale(), isFalse);
        await select(0, secondary: secondary);
        expect(isStale(), isTrue);
        pending.complete((isData: true, id: english));
        expect(await old, isFalse);
        expect(timeline.at(2200), '你好');
      },
    );
  }

  test(
    'mpv primary keeps secondary on reload and suppresses duplicates',
    () async {
      timeline.setNativePrimary(1);
      await select(2, secondary: true);
      timeline.beginNativePrimary();
      timeline.setNativePrimary(1);
      expect(timeline.secondaryIndex.value, 2);
      expect(
        TvSubtitleTimeline.combine('Hello', timeline.at(2100)),
        'Hello\n你好',
      );
      expect(TvSubtitleTimeline.combine('OK', timeline.at(4000)), 'OK');
      timeline.setNativePrimary(2);
      expect(timeline.secondaryIndex.value, 0);
      expect(timeline.active, isFalse);
    },
  );

  test('source reset discards both pending requests and active cues', () async {
    await select(1);
    await select(2, secondary: true);
    final pending = Completer<SubtitleData?>();
    final primary = timeline.select(
      3,
      secondary: false,
      load: (_) => pending.future,
    );
    final secondary = timeline.select(
      4,
      secondary: true,
      load: (_) => pending.future,
    );
    timeline.reset();
    expect(timeline.active, isFalse);
    expect(timeline.primaryIndex.value, -1);
    expect(timeline.secondaryIndex.value, 0);
    expect(timeline.at(2200), '');
    await select(2);
    pending.complete((isData: true, id: english));
    expect(await primary, isFalse);
    expect(await secondary, isFalse);
    expect(timeline.at(2200), '你好');
  });
}
