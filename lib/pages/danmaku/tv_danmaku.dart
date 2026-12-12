import 'dart:math' as math;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';

class TvDanmakuTimeline {
  static const bucketMs = 100;
  int? _lastBucket;
  int? _waitingFor;

  void reset() {
    _lastBucket = _waitingFor = null;
  }

  Iterable<int> advance(
    int positionMs, {
    required double speed,
    bool Function(int progress)? ready,
  }) sync* {
    if (positionMs < 0) return;
    final current = positionMs ~/ bucketMs;
    final previous = _lastBucket;
    if (current == previous && _waitingFor == null) return;
    _lastBucket = current;

    final maxGap = (5 * speed).ceil().clamp(5, 20);
    int first = current;
    if (previous == null && current <= 3) {
      first = 0;
    } else if (previous != null &&
        current >= previous &&
        current - previous <= maxGap) {
      first = math.max(_waitingFor ?? previous + 1, current - maxGap);
    }
    _waitingFor = null;
    for (int bucket = first; bucket <= current; bucket++) {
      final progress = bucket * bucketMs;
      if (ready != null && !ready(progress)) {
        _waitingFor = bucket;
        break;
      }
      yield progress;
    }
  }
}

class TvDanmakuBudget {
  static const targetFps = 60;
  static const _frameBudgetUs =
      (Duration.microsecondsPerSecond + targetFps - 1) ~/ targetFps;
  static const _caps = [48, 40, 32, 26, 22, 18, 15, 12, 10, 8, 6];

  int _pressure = 0;
  int _healthyWindows = 0;
  int? _startUs;
  int? _lastUs;
  int _frames = 0;
  int _slowFrames = 0;
  int _busyFrames = 0;
  int _buildUs = 0;
  int _rasterUs = 0;
  int _longGaps = 0;
  final _paintTime = Stopwatch();
  int _paintCalls = 0;
  int _windowsSinceLog = 0;
  int? _lightSinceMs;

  int get cap => _caps[_pressure];
  int weight(int manual) => math.max(manual, math.min(10, manual + _pressure));

  void startPaint() => _paintTime.start();

  void endPaint() {
    _paintTime.stop();
    _paintCalls++;
  }

  void updateActivity(int active, int positionMs) {
    if (active >= _caps.last || _pressure == 0) {
      _lightSinceMs = null;
      return;
    }
    final start = _lightSinceMs ??= positionMs;
    if (positionMs < start || positionMs - start >= 3000) {
      _pressure = 0;
      _lightSinceMs = null;
      resetSample();
    }
  }

  void resetSample() {
    _startUs = _lastUs = null;
    _healthyWindows = 0;
    _resetWindow();
  }

  void _resetWindow() {
    _frames = _slowFrames = _busyFrames = 0;
    _buildUs = _rasterUs = _longGaps = 0;
    _paintTime.reset();
    _paintCalls = 0;
  }

  String? recordFrame({
    required int vsyncUs,
    required int buildUs,
    required int rasterUs,
    required int manual,
    required int active,
  }) {
    final previous = _lastUs;
    if (previous == null || vsyncUs - previous > 250000) {
      resetSample();
      _startUs = _lastUs = vsyncUs;
      return null;
    }
    if (vsyncUs <= previous) return null;
    _lastUs = vsyncUs;
    _frames++;
    _buildUs += buildUs;
    _rasterUs += rasterUs;
    final longGap = vsyncUs - previous > _frameBudgetUs * 1.5;
    if (longGap) _longGaps++;
    final busy = buildUs > _frameBudgetUs || rasterUs > _frameBudgetUs;
    if (busy) _busyFrames++;
    if (busy || longGap) _slowFrames++;
    final elapsed = vsyncUs - _startUs!;
    if (elapsed < Duration.microsecondsPerSecond) return null;

    final fps = _frames * Duration.microsecondsPerSecond / elapsed;
    final slowRate = _slowFrames / _frames;
    final before = _pressure;
    final renderingSlow = _busyFrames / _frames >= 0.1;
    // A slow frame with only a few comments is dominated by composition.
    // Raising the filter here just makes sparse comments disappear.
    if (active < _caps.last || (!renderingSlow && active == _caps.last)) {
      // A single sparse sample often follows a tighter filter. Only release
      // it after sustained light activity in updateActivity.
      _healthyWindows = 0;
    } else if (fps < 55 || slowRate >= 0.1) {
      _healthyWindows = 0;
      final limit = renderingSlow ? _caps.length - 1 : 2;
      if (_pressure < limit) _pressure++;
    } else if (fps >= 58 && slowRate <= 0.03) {
      if (++_healthyWindows >= 3) {
        _pressure = math.max(0, _pressure - 1);
        _healthyWindows = 0;
      }
    } else {
      _healthyWindows = 0;
    }

    String? log;
    if (before != _pressure || ++_windowsSinceLog >= 5) {
      _windowsSinceLog = 0;
      final paintUs =
          _paintTime.elapsedMicroseconds ~/ math.max(1, _paintCalls);
      log =
          'TVDanmaku fps=${fps.toStringAsFixed(1)} target=$targetFps '
          'slow=$_slowFrames/$_frames manual=$manual weight=${weight(manual)} cap=$cap '
          'avgBuildUs=${_buildUs ~/ _frames} avgRasterUs=${_rasterUs ~/ _frames} '
          'longGaps=$_longGaps busy=$_busyFrames paintCalls=$_paintCalls avgDmPaintUs=$paintUs';
    }
    _startUs = vsyncUs;
    _resetWindow();
    return log;
  }

  Iterable<DanmakuElem> select(
    Iterable<DanmakuElem> items, {
    required int manual,
    required int active,
  }) {
    final minimum = weight(manual);
    final eligible = <DanmakuElem>[];
    int remaining = cap - active;
    for (final item in items) {
      if (item.isSelf) {
        remaining--;
      } else if (item.weight < minimum) {
        continue;
      }
      eligible.add(item);
    }
    if (eligible.length + active <= cap) return eligible;
    if (remaining <= 0) return eligible.where((item) => item.isSelf);

    final ranked = eligible.indexed.where((entry) => !entry.$2.isSelf).toList()
      ..sort((left, right) {
        final order = right.$2.weight.compareTo(left.$2.weight);
        return order != 0 ? order : left.$1.compareTo(right.$1);
      });
    final keep = ranked.take(remaining).map((entry) => entry.$1).toSet();
    return eligible.indexed
        .where((entry) => entry.$2.isSelf || keep.contains(entry.$1))
        .map((entry) => entry.$2);
  }
}
