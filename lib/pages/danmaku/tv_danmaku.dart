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
  static const maxFps = 60.0;
  double _targetFps = maxFps;
  int _frameBudgetUs = (Duration.microsecondsPerSecond / maxFps).ceil();

  double get targetFps => _targetFps;

  void updateRefreshRate(double hz) {
    final target = hz.isFinite && hz > 0 ? math.min(hz, maxFps) : maxFps;
    if (target == _targetFps) return;
    _targetFps = target;
    _frameBudgetUs = (Duration.microsecondsPerSecond / target).ceil();
    resetSample();
    _windowsSinceLog = 0;
  }

  static const _caps = [48, 36, 26, 18, 12, 9, 7, 6, 5, 4, 3];

  int _pressure = 0;
  int _healthyWindows = 0;
  int _belowTargetWindows = 0;
  int? _startUs;
  int? _lastUs;
  int _frames = 0;
  int _slowFrames = 0;
  int _busyFrames = 0;
  int _buildUs = 0;
  int _rasterUs = 0;
  int _longGaps = 0;
  int _vsyncDelayUs = 0;
  int _minGapUs = 250000;
  int _maxGapUs = 0;
  final _paintTime = Stopwatch();
  int _paintCalls = 0;
  int _windowsSinceLog = 0;
  int? _emptySinceMs;

  int get cap => _caps[_pressure];
  int weight(int manual) => math.max(manual, math.min(10, manual + _pressure));

  void startPaint() => _paintTime.start();

  void endPaint() {
    _paintTime.stop();
    _paintCalls++;
  }

  void updateActivity(int active, int positionMs) {
    if (active > 0 || _pressure == 0) {
      _emptySinceMs = null;
      return;
    }
    // No moving comments means no frames to sample. Let the next eligible
    // comments back in gradually instead of refilling all 48 slots at once.
    final start = _emptySinceMs ??= positionMs;
    if (positionMs < start) {
      _emptySinceMs = positionMs;
    } else if (positionMs - start >= 1500) {
      _pressure--;
      _emptySinceMs = positionMs;
    }
  }

  void resetSample() {
    _startUs = _lastUs = null;
    _belowTargetWindows = _healthyWindows = 0;
    _resetWindow();
  }

  void _resetWindow() {
    _frames = _slowFrames = _busyFrames = 0;
    _buildUs = _rasterUs = _longGaps = 0;
    _vsyncDelayUs = _maxGapUs = 0;
    _minGapUs = 250000;
    _paintTime.reset();
    _paintCalls = 0;
  }

  String? recordFrame({
    required int vsyncUs,
    int vsyncDelayUs = 0,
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
    final gap = vsyncUs - previous;
    _vsyncDelayUs += vsyncDelayUs;
    _minGapUs = math.min(_minGapUs, gap);
    _maxGapUs = math.max(_maxGapUs, gap);
    final longGap = gap > _frameBudgetUs * 1.5;
    if (longGap) _longGaps++;
    final busy = buildUs > _frameBudgetUs || rasterUs > _frameBudgetUs;
    if (busy) _busyFrames++;
    if (busy || longGap) _slowFrames++;
    final elapsed = vsyncUs - _startUs!;
    if (elapsed < Duration.microsecondsPerSecond) return null;

    final fps = _frames * Duration.microsecondsPerSecond / elapsed;
    final slowRate = _slowFrames / _frames;
    final before = _pressure;
    final belowTarget = fps < targetFps * (59.5 / 60);
    if (belowTarget || slowRate >= 0.1) {
      _healthyWindows = 0;
      _belowTargetWindows++;
      if (active > 1 &&
          (fps < targetFps * (55 / 60) ||
              slowRate >= 0.1 ||
              _belowTargetWindows >= 2)) {
        _pressure = math.min(_caps.length - 1, _pressure + 1);
        _belowTargetWindows = 0;
      }
    } else {
      _belowTargetWindows = 0;
      if (slowRate > 0.03) {
        _healthyWindows = 0;
      } else if (++_healthyWindows >= 3) {
        _pressure = math.max(0, _pressure - 1);
        _healthyWindows = 0;
      }
    }

    String? log;
    if (before != _pressure || ++_windowsSinceLog >= 5) {
      _windowsSinceLog = 0;
      final paintUs =
          _paintTime.elapsedMicroseconds ~/ math.max(1, _paintCalls);
      log =
          'TVDanmaku fps=${fps.toStringAsFixed(1)} target=${targetFps.toStringAsFixed(2)} '
          'slow=$_slowFrames/$_frames manual=$manual weight=${weight(manual)} cap=$cap '
          'avgBuildUs=${_buildUs ~/ _frames} avgRasterUs=${_rasterUs ~/ _frames} '
          'longGaps=$_longGaps busy=$_busyFrames paintCalls=$_paintCalls avgDmPaintUs=$paintUs '
          'gapUs=$_minGapUs..$_maxGapUs avgVsyncDelayUs=${_vsyncDelayUs ~/ _frames}';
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
