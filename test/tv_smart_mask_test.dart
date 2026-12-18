import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:PiliPlus/pages/danmaku/tv_mask_data.dart';
import 'package:PiliPlus/pages/danmaku/tv_mask_source.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';

Uint8List _frame(String svg) => ascii.encode(
  'data:image/svg+xml;base64,${base64.encode(utf8.encode(svg))}\n',
);

Uint8List _record(int time, List<int> data) {
  final header = ByteData(12)
    ..setUint32(0, data.length)
    ..setUint64(4, time);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...data]);
}

void main() {
  test('CDN URLs accept scheme relative links and upgrade plain HTTP', () {
    expect(maskUri('//i0.hdslb.com/a')?.scheme, 'https');
    expect(maskUri('http://a.bilivideo.com/a?b=1')?.query, 'b=1');
    expect(maskUri('https://a.bilivideo.com.invalid/a'), isNull);
    expect(maskUri(''), isNull);
  });

  test('big endian segment lookup follows seeks and validates offsets', () {
    final header = ByteData(48)
      ..setUint32(0, 0x4d41534b)
      ..setUint32(4, 1)
      ..setUint8(8, 2)
      ..setUint32(12, 2)
      ..setUint64(24, 48)
      ..setUint64(32, 10000)
      ..setUint64(40, 1800);
    final bytes = header.buffer.asUint8List();
    final index = MaskIndex.parse(bytes);
    expect(index.segmentAt(10000), 1);
    expect(index.segmentAt(9999), 0);
    expect(index.segmentAt(-1), -1);
    expect(index.offsets, [48, 1800]);
    expect(() => MaskIndex.parse(bytes.sublist(0, 47)), throwsFormatException);
    header.setUint64(40, 48);
    expect(() => MaskIndex.parse(bytes), throwsFormatException);
    header.setUint32(12, 0xffffffff);
    expect(() => MaskIndex.parse(bytes), throwsFormatException);
    expect(() => MaskIndex.parse(Uint8List(16)), throwsFormatException);
  });

  test('absolute milliseconds, repeated timestamps, gaps and rewind', () async {
    final first = _frame(
      '<svg viewBox="0 0 20 20"><path d="M0 0h10v10z"/></svg>',
    );
    final second = _frame(
      '<svg viewBox="0 0 20 20"><path d="M0 0C2 0 5 0 15 15H0Z"/></svg>',
    );
    final segment = await compute(
      MaskSegment.decode,
      gzip.encode([
        ..._record(10000, []),
        ..._record(10000, first),
        ..._record(10033, second),
        ..._record(10066, second),
        ..._record(10100, [1]),
        ..._record(10133, first),
      ]),
    );
    expect(segment.frameAt(9999), isNull);
    expect(segment.frameAt(10033)?.materialize()?.path.getBounds().width, 15);
    expect(segment.frameAt(10066), same(segment.frameAt(10033)));
    expect(segment.frameAt(10100), isNull);
    expect(segment.frameAt(10133)?.materialize(), isNotNull);
    expect(segment.frameAt(10032)?.materialize()?.path.getBounds().width, 10);
    expect(segment.frameAt(11000), isNull);
  });

  test('base64 SVG payloads tolerate embedded whitespace', () {
    final encoded = base64.encode(
      utf8.encode('<svg viewBox="0 0 20 20"><path d="M0 0h10v10z"/></svg>'),
    );
    final frame = MaskFrame.parse(
      ascii.encode(
        'data:image/svg+xml;base64,${encoded.substring(0, 8)}\n '
        '${encoded.substring(8)}\n',
      ),
    );
    expect(frame?.materialize()?.path.getBounds().width, 10);
  });

  test('damaged segments and malformed frames fail open', () async {
    await expectLater(MaskSegment.decode(Uint8List(3)), throwsA(anything));
    await expectLater(
      MaskSegment.decode(gzip.encode(_record(0, [1]).sublist(0, 12))),
      throwsFormatException,
    );
    await expectLater(
      MaskSegment.decode(gzip.encode([..._record(20, []), ..._record(10, [])])),
      throwsFormatException,
    );
    expect(MaskFrame.parse(null), isNull);
    expect(
      MaskFrame.parse(ascii.encode('data:image/svg+xml;base64,?')),
      isNull,
    );
    expect(MaskFrame.parse(_frame('<svg viewBox="0 0 20 20"></svg>')), isNull);
  });

  test('visible SVG background, cutout, flipped Y, top inset and bars', () {
    final shape = MaskFrame.parse(
      _frame('''<svg viewBox="0 0 100.000 100.000">
      <g transform="translate(0.000,100.000) scale(0.100,-0.100)">
      <path d="M0 0h1000v1000h-1000z M250 500v500h500v-500z"/>
      </g></svg>'''),
    )!.materialize()!;
    final pillar = shape.clip(const Size(200, 96), 1);
    expect(pillar.contains(const Offset(10, 10)), isTrue);
    expect(pillar.contains(const Offset(65, 10)), isTrue);
    expect(pillar.contains(const Offset(100, 45)), isFalse);
    expect(pillar.contains(const Offset(100, 47)), isTrue);
    final letter = shape.clip(const Size(100, 196), 1);
    expect(letter.contains(const Offset(50, 20)), isTrue);
    expect(letter.contains(const Offset(50, 60)), isFalse);
    expect(letter.contains(const Offset(50, 170)), isTrue);
  });

  if (const bool.fromEnvironment('LIVE_WEBMASK')) {
    test('official CDN index, gzip segments and SVG frames', () async {
      final source = MaskSource(
        maskUri(
          'https://upos-sz-staticcos-cmask.bilivideo.com/cmaskboss/825851971_30_0.webmask',
        )!,
      );
      addTearDown(source.close);
      final index = await source.index();
      expect(index.times[1], 10000);
      for (final i in [0, 1, index.times.length - 1]) {
        final segment = await source.load(index, i);
        for (final time in segment.times.toSet().take(10)) {
          expect(
            segment.frameAt(time)?.materialize(),
            isNotNull,
            reason: 'time=$time',
          );
        }
      }
    });
  }
}
