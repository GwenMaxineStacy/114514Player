import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:path_parsing/path_parsing.dart';

class MaskIndex {
  MaskIndex._(this.times, this.offsets);
  final List<int> times;
  final List<int> offsets;

  static int headerLength(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 16 ||
        data.getUint32(0) != 0x4d41534b ||
        data.getUint32(4) != 1 ||
        data.getUint8(8) != 2) {
      throw const FormatException('Invalid webmask header');
    }
    final count = data.getUint32(12);
    if (count == 0 || count > 16384) {
      throw const FormatException('Invalid segment count');
    }
    return 16 + count * 16;
  }

  factory MaskIndex.parse(Uint8List bytes) {
    final length = headerLength(bytes);
    if (bytes.length < length) throw const FormatException('Truncated index');
    final data = ByteData.sublistView(bytes);
    final times = <int>[];
    final offsets = <int>[];
    for (int i = 16; i < length; i += 16) {
      final time = data.getUint64(i);
      final offset = data.getUint64(i + 8);
      if (time < 0 ||
          offset < length ||
          offset > 0xffffffff ||
          (times.isNotEmpty &&
              (time <= times.last || offset <= offsets.last))) {
        throw const FormatException('Invalid segment index');
      }
      times.add(time);
      offsets.add(offset);
    }
    return MaskIndex._(times, offsets);
  }

  int segmentAt(int milliseconds) => _atOrBefore(times, milliseconds);
}

int _atOrBefore(List<int> times, int milliseconds) {
  var low = 0;
  var high = times.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (times[mid] <= milliseconds) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low - 1;
}

class MaskSegment {
  MaskSegment._(this.times, this.frames);
  final List<int> times;
  final List<MaskFrame?> frames;

  // Called in a worker isolate. Only materialize SVG paths for displayed frames.
  static Future<MaskSegment> decode(List<int> compressed) async {
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in Stream<List<int>>.value(
      compressed,
    ).transform(gzip.decoder)) {
      if (buffer.length + chunk.length > 8 * 1024 * 1024) {
        throw const FormatException('Oversized mask segment');
      }
      buffer.add(chunk);
    }
    final bytes = buffer.takeBytes();
    final data = ByteData.sublistView(bytes);
    final times = <int>[];
    final frames = <MaskFrame?>[];
    Uint8List? previous;
    int remaining = 8 * 1024 * 1024;
    int offset = 0;
    while (offset < bytes.length) {
      if (bytes.length - offset < 12 || times.length >= 4096) {
        throw const FormatException('Invalid mask frame header');
      }
      final length = data.getUint32(offset);
      final time = data.getUint64(offset + 4);
      offset += 12;
      if (time < 0 ||
          (times.isNotEmpty && time < times.last) ||
          length > 65536 ||
          length > bytes.length - offset) {
        throw const FormatException('Invalid mask frame');
      }
      times.add(time);
      final encoded = Uint8List.sublistView(bytes, offset, offset + length);
      if (listEquals(previous, encoded)) {
        frames.add(frames.last);
      } else {
        final frame = MaskFrame.parse(encoded);
        final cost = frame?.commands.lengthInBytes ?? 0;
        if (cost > remaining) {
          throw const FormatException('Oversized mask geometry');
        }
        remaining -= cost;
        frames.add(frame);
      }
      previous = encoded;
      offset += length;
    }
    return MaskSegment._(times, frames);
  }

  MaskFrame? frameAt(int milliseconds) {
    final index = _atOrBefore(times, milliseconds);
    if (index < 0 || milliseconds - times[index] > 500) return null;
    return frames[index];
  }
}

// Bilibili webmask SVG paths describe the visible background, including holes.
// Parse the Potrace subset only. Unsupported frames leave danmaku unclipped.
class MaskFrame {
  MaskFrame._(this.commands, this.size, this.transform);
  final Float32List commands;
  final Float64List? transform;
  final Size size;
  static const _prefix = 'data:image/svg+xml;base64,';
  static final _viewBox = RegExp(
    r'viewBox="0(?:\.0+)?\s+0(?:\.0+)?\s+([\d.]+)\s+([\d.]+)"',
  );
  static final _transform = RegExp(
    r'transform="translate\(([-\d.]+)[,\s]+([-\d.]+)\)\s*scale\(([-\d.]+)[,\s]+([-\d.]+)\)"',
  );
  static final _paths = RegExp(r'<path\s+[^>]*?\bd="([^"]+)"');
  static final _whitespace = RegExp(r'\s');

  static MaskFrame? parse(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final uri = ascii.decode(bytes).trim();
      if (!uri.startsWith(_prefix)) return null;
      final svg = utf8.decode(
        base64.decode(
          uri.substring(_prefix.length).replaceAll(_whitespace, ''),
        ),
      );
      final box = _viewBox.firstMatch(svg);
      if (box == null || !svg.contains('</svg>')) return null;
      final size = Size(double.parse(box[1]!), double.parse(box[2]!));
      if (size.isEmpty || !size.isFinite) return null;
      final transform = _transform.firstMatch(svg);
      if (svg.contains('transform=') && transform == null) return null;
      final proxy = _PathBuilder();
      for (final match in _paths.allMatches(svg)) {
        writeSvgPathDataToPath(match[1], proxy);
      }
      if (proxy.commands.isEmpty) return null;
      Float64List? matrix;
      if (transform != null) {
        matrix = Float64List(16)
          ..[0] = double.parse(transform[3]!)
          ..[5] = double.parse(transform[4]!)
          ..[10] = 1
          ..[12] = double.parse(transform[1]!)
          ..[13] = double.parse(transform[2]!)
          ..[15] = 1;
        if (matrix.any((n) => !n.isFinite)) return null;
      }
      final commands = Float32List.fromList(proxy.commands);
      if (commands.any((n) => !n.isFinite)) return null;
      return MaskFrame._(commands, size, matrix);
    } catch (_) {
      return null;
    }
  }

  // Only the UI isolate creates native Path objects, for visible frames.
  MaskShape? materialize() {
    var path = Path();
    final c = commands;
    int i = 0;
    while (i < c.length) {
      switch (c[i++].toInt()) {
        case _PathBuilder.move:
          path.moveTo(c[i], c[i + 1]);
          i += 2;
        case _PathBuilder.line:
          path.lineTo(c[i], c[i + 1]);
          i += 2;
        case _PathBuilder.curve:
          path.cubicTo(c[i], c[i + 1], c[i + 2], c[i + 3], c[i + 4], c[i + 5]);
          i += 6;
        case _PathBuilder.end:
          path.close();
      }
    }
    if (transform case final matrix?) path = path.transform(matrix);
    final bounds = path.getBounds();
    if (bounds.isEmpty ||
        !bounds.isFinite ||
        !(Offset.zero & size).overlaps(bounds)) {
      return null;
    }
    return MaskShape._(path, size);
  }
}

class MaskShape {
  MaskShape._(this.path, this.size);
  final Path path;
  final Size size;

  Path clip(Size layer, double aspect) {
    // PLVideoPlayer positions danmaku four logical pixels below the video stack.
    const top = 4.0;
    final screen = Rect.fromLTWH(0, -top, layer.width, layer.height + top);
    if (!aspect.isFinite || aspect <= 0) aspect = 16 / 9;
    final width = screen.width.clamp(0.0, screen.height * aspect);
    final video = Rect.fromCenter(
      center: screen.center,
      width: width,
      height: width / aspect,
    );
    final result = Path()
      ..addPath(
        path,
        video.topLeft,
        matrix4: Float64List(16)
          ..[0] = video.width / size.width
          ..[5] = video.height / size.height
          ..[10] = 1
          ..[15] = 1,
      );
    // Keep the bars available for scrolling and fixed comments.
    if (video.left > screen.left) {
      result
        ..addRect(
          Rect.fromLTRB(screen.left, screen.top, video.left, screen.bottom),
        )
        ..addRect(
          Rect.fromLTRB(video.right, screen.top, screen.right, screen.bottom),
        );
    }
    if (video.top > screen.top) {
      result
        ..addRect(
          Rect.fromLTRB(screen.left, screen.top, screen.right, video.top),
        )
        ..addRect(
          Rect.fromLTRB(screen.left, video.bottom, screen.right, screen.bottom),
        );
    }
    return result;
  }
}

class _PathBuilder implements PathProxy {
  static const move = 0, line = 1, curve = 2, end = 3;
  final commands = <double>[];
  @override
  void close() => commands.add(end.toDouble());
  @override
  void lineTo(double x, double y) {
    commands
      ..add(line.toDouble())
      ..add(x)
      ..add(y);
  }

  @override
  void moveTo(double x, double y) {
    commands
      ..add(move.toDouble())
      ..add(x)
      ..add(y);
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    commands
      ..add(curve.toDouble())
      ..add(x1)
      ..add(y1)
      ..add(x2)
      ..add(y2)
      ..add(x3)
      ..add(y3);
  }
}
