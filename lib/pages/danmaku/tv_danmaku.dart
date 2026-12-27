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
  double _reportedFps = maxFps;
  double _targetFps = maxFps;
  int _near20ms = 0;
  int _frameBudgetUs = (Duration.microsecondsPerSecond / maxFps).ceil();

  double get targetFps => _targetFps;

  void updateRefreshRate(double hz) {
    final rate = hz.isFinite && hz > 0 ? hz : maxFps;
    final target = rate >= 99.9 && rate <= 120.01
        ? math.min(rate / 2, maxFps)
        : math.min(rate, maxFps);
    if (target == _reportedFps) return;
    _reportedFps = target;
    _setTarget(target);
    resetSample();
    _windowsSinceLog = 0;
  }

  void _setTarget(double target) {
    _targetFps = target;
    _frameBudgetUs = (Duration.microsecondsPerSecond / target).ceil();
  }

  static const _initialCap = 48;
  static const _maxCap = 96;
  static const _minCap = 3;
  int _cap = _initialCap;
  int _rejected = 0;
  int _noTrack = 0;

  void recordFullScreen() => _rejected++;
  void recordNoTrack() => _noTrack++;
  int _lastOverload = _maxCap + 1;
  double? _previousLoss;
  double? _delayedFps;
  int _delayedLoad = 0;
  int _holdWindows = 0;
  double? _unchangedFps;
  double _unchangedBusy = 0;
  int _ineffectiveCuts = 0;

  void _resetProbe() {
    _unchangedFps = null;
    _ineffectiveCuts = 0;
    _holdWindows = 0;
    _previousLoss = null;
  }

  int _loadSum = 0;
  int _pressure = 0;
  int _healthyWindows = 0;
  int _recentDeficits = 0;
  int? _startUs;
  int? _lastUs;
  int _frames = 0;
  int _slowFrames = 0;
  int _busyFrames = 0;
  int _buildUs = 0;
  int _rasterUs = 0;
  int _longGaps = 0;
  int _partialGapUs = 0;
  int _partialGaps = 0;
  int _partialSlowFrames = 0;
  int _vsyncDelayUs = 0;
  int _minGapUs = 250000;
  int _maxGapUs = 0;
  final _paintTime = Stopwatch();
  int _paintCalls = 0;
  int _windowsSinceLog = 0;
  int? _emptySinceMs;

  int get cap => _cap;
  int weight(int manual) => math.max(manual, math.min(10, manual + _pressure));

  void startPaint() => _paintTime.start();

  void endPaint() {
    _paintTime.stop();
    _paintCalls++;
  }

  void updateActivity(int active, int positionMs) {
    if (active > 0 || _cap >= _initialCap && _pressure == 0) {
      _emptySinceMs = null;
      return;
    }
    // No moving comments means no frames to sample. Let the next eligible
    // comments back in gradually instead of refilling all 48 slots at once.
    final start = _emptySinceMs ??= positionMs;
    if (positionMs < start) {
      _emptySinceMs = positionMs;
    } else if (positionMs - start >= 1500) {
      _recover(idle: true);
      _emptySinceMs = positionMs;
    }
  }

  void resetSample() {
    _startUs = _lastUs = null;
    _recentDeficits = _healthyWindows = 0;
    _resetProbe();
    _delayedFps = null;
    _resetWindow();
  }

  void _resetWindow() {
    _near20ms = _loadSum = 0;
    _rejected = _noTrack = 0;
    _frames = _slowFrames = _busyFrames = 0;
    _buildUs = _rasterUs = _longGaps = 0;
    _partialGapUs = _partialGaps = _partialSlowFrames = 0;
    _vsyncDelayUs = _maxGapUs = 0;
    _minGapUs = 250000;
    _paintTime.reset();
    _paintCalls = 0;
  }

  void _recover({bool idle = false}) {
    // Probe one slot at a time near a measured overload. Far below it,
    // restore capacity faster, particularly after a quiet scene.
    final distance = _lastOverload - _cap;
    final step = idle ? 5 : (distance ~/ 2).clamp(1, 4);
    final limit =
        _rejected > 0 && !idle && _delayedFps == null && _busyFrames == 0
        ? _maxCap
        : math.max(_cap, _initialCap);
    _cap = math.min(limit, _cap + step);
    _pressure = _cap >= _initialCap ? 0 : math.max(0, _pressure - 1);
    _resetProbe();
    if (_cap > _lastOverload) _lastOverload = _maxCap + 1;
  }

  void _adjustCapacity(double fps, double slowRate) {
    final load = (_loadSum / _frames).round();
    final deficit = 1 - fps / targetFps;
    // When callbacks arrive late but rendering is cheap, try one reduction.
    // If it buys less than 5% throughput, probe upward while the same
    // scheduling delay persists. A real increase in draw cost cancels this.
    // Keep a probe alive across small swings in callback latency.
    final delayThreshold = _delayedFps == null ? 0.35 : 0.30;
    // With only a handful of comments, a few busy frames can coincide
    // with much more frequent late callbacks. Keep spare slots in that case.
    final sparse = load <= 2 * _minCap && load < _cap;
    final delayed =
        _vsyncDelayUs > _frames * _frameBudgetUs * delayThreshold &&
        _buildUs + _rasterUs < _frames * _frameBudgetUs * 0.65 &&
        _busyFrames <= _frames * (sparse ? 0.10 : 0.05) &&
        deficit > 0.05;
    if (!delayed) {
      _delayedFps = null;
    } else if (_cap == _minCap && load <= _minCap) {
      // Rebuffering resets the timing window. At the floor a single full
      // window of cheap, late frames is enough to try one more comment.
      _delayedFps = fps;
      _delayedLoad = 0;
      _recentDeficits = _healthyWindows = 0;
      _lastOverload = _minCap + 1;
      _recover();
      return;
    } else if (!sparse &&
        (_delayedFps == null ||
            fps < _delayedFps! * 0.85 ||
            fps > _delayedFps! * 1.15)) {
      _delayedFps = fps;
      _delayedLoad = load;
    } else if (sparse ||
        _delayedLoad == 0 ||
        (load < _delayedLoad && fps <= _delayedFps! * 1.05)) {
      _delayedFps ??= fps;
      _delayedLoad = 0;
      _lastOverload = _maxCap + 1;
      _recentDeficits = 0;
      if (++_healthyWindows >= 3) {
        _recover();
        _healthyWindows = 0;
      }
      return;
    }
    // Pipelined raster work can straddle one vsync and finish before the
    // next one. Avoid repeated cuts while cadence and both stages keep up.
    final windowBudget = _frames * _frameBudgetUs;
    if (deficit <= 1 / 120 &&
        _longGaps == 0 &&
        _busyFrames * 2 < _frames &&
        _buildUs < windowBudget &&
        _rasterUs < windowBudget) {
      slowRate = 0;
    }
    final severe = deficit > 1 / 12 || slowRate >= 0.10;
    final strained = severe || deficit > 1 / 120 || slowRate > 0.03;
    // Old comments stay visible until expiry. Don't penalize the new limit
    // before the renderer has actually spent a window at that load.
    if (load > _cap) {
      _recentDeficits = _healthyWindows = 0;
      return;
    }
    if (strained) {
      _healthyWindows = 0;
      // After two ineffective cuts, wait for a real change in cadence or
      // render pressure. A fixed external bottleneck can last for minutes.
      final busy = _busyFrames / _frames;
      if (_holdWindows == 0 && _unchangedFps != null) {
        final baseline = _unchangedFps!;
        final stable =
            (fps - baseline).abs() <= baseline * 0.05 &&
            (busy - _unchangedBusy).abs() <= 0.10;
        if (!stable) {
          _resetProbe();
        } else if (_ineffectiveCuts >= 2) {
          return;
        }
      }
      if (_previousLoss != null &&
          load < _lastOverload &&
          !severe &&
          math.max(deficit, slowRate / 2) >= _previousLoss! * 0.95) {
        _cap = _lastOverload;
        _pressure = math.max(0, _pressure - 1);
        _previousLoss = null;
        _holdWindows = 5;
        _recentDeficits = 0;
        return;
      }
      if (_holdWindows > 0) {
        _holdWindows--;
        return;
      }
      final repeated = _recentDeficits != 0;
      _recentDeficits = 2;
      if (load <= _minCap || (!repeated && (!severe || load < _cap / 4))) {
        return;
      }
      final loss = math.max(deficit, slowRate / 2);
      // A substantial drop in density without any improvement suggests
      // another bottleneck. Give it time to clear before reducing again.
      if (_previousLoss != null &&
          load <= _lastOverload * 0.85 &&
          loss >= _previousLoss! * 0.95) {
        if (busy <= 0.05) {
          _unchangedFps = fps;
          _unchangedBusy = busy;
          _ineffectiveCuts++;
        }
        _holdWindows = _ineffectiveCuts >= 2 ? 0 : 5;
        _previousLoss = null;
        _recentDeficits = 0;
        return;
      }
      _previousLoss = loss;
      final fraction = math.min(loss, 0.20);
      final cut = math.max(1, (load * fraction).round());
      // A failed one-slot probe should return to the last working load.
      final retry = load == _lastOverload && _cap == load;
      _lastOverload = load;
      _cap = math.max(_minCap, load - (retry ? 1 : cut));
      _pressure = math.min(10, _pressure + 1);
      _recentDeficits = 0;
      return;
    }
    _holdWindows = 0;
    _unchangedFps = null;
    _ineffectiveCuts = 0;
    if (_recentDeficits > 0) _recentDeficits--;
    if (_cap < _maxCap && ++_healthyWindows >= 3) {
      _recover();
      _healthyWindows = 0;
    }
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
    _loadSum += active;
    _buildUs += buildUs;
    _rasterUs += rasterUs;
    final gap = vsyncUs - previous;
    if ((gap - 20000).abs() <= 600) _near20ms++;
    _vsyncDelayUs += vsyncDelayUs;
    _minGapUs = math.min(_minGapUs, gap);
    _maxGapUs = math.max(_maxGapUs, gap);
    final longGap = gap > _frameBudgetUs * 1.5;
    if (longGap) _longGaps++;
    final busy = buildUs > _frameBudgetUs || rasterUs > _frameBudgetUs;
    if (!busy && gap > _frameBudgetUs * 1.35 && gap < _frameBudgetUs * 1.7) {
      _partialGapUs += gap - _frameBudgetUs;
      _partialGaps++;
      if (longGap) _partialSlowFrames++;
    }
    if (busy) _busyFrames++;
    if (busy || longGap) _slowFrames++;
    final elapsed = vsyncUs - _startUs!;
    if (elapsed < Duration.microsecondsPerSecond) return null;

    final fps = _frames * Duration.microsecondsPerSecond / elapsed;
    // Some TVs keep advertising 60 Hz during 50 Hz playback. A mix of
    // 16.7 and 33.3 ms frames can also average 50 fps, but indicates drops.
    if (_reportedFps >= 59 && _reportedFps <= 60) {
      if (_near20ms >= _frames * 0.9) {
        _setTarget(50);
      } else if (_near20ms < _frames * 0.5) {
        _setTarget(_reportedFps);
      }
    }
    final before = cap;
    // Limit the influence of one isolated stall to a single missed refresh.
    // A second missed refresh in the window keeps the full penalty.
    final outlierUs = _longGaps == 1
        ? math.max(0, _maxGapUs - 2 * _frameBudgetUs)
        : 0;
    // Some panels occasionally delay a callback by half a refresh. Discount
    // these only when rare and both stages completed inside their budget.
    final lightLoad =
        _busyFrames == 0 &&
        _buildUs + _rasterUs < _frames * _frameBudgetUs * 0.75;
    final partial =
        _partialGaps <= (_frames * (lightLoad ? 0.10 : 0.05)).ceil();
    final adjustedUs = elapsed - outlierUs - (partial ? _partialGapUs : 0);
    final cadence = _frames * Duration.microsecondsPerSecond / adjustedUs;
    final slow = partial ? _slowFrames - _partialSlowFrames : _slowFrames;
    _adjustCapacity(cadence, slow / _frames);

    String? log;
    if (before != cap ||
        _longGaps >= _frames * 0.1 ||
        ++_windowsSinceLog >= 5) {
      _windowsSinceLog = 0;
      final paintUs =
          _paintTime.elapsedMicroseconds ~/ math.max(1, _paintCalls);
      log =
          'TVDanmaku fps=${fps.toStringAsFixed(1)} target=${targetFps.toStringAsFixed(2)} '
          'slow=$_slowFrames/$_frames manual=$manual weight=${weight(manual)} cap=$cap rejected=$_rejected noTrack=$_noTrack '
          'avgBuildUs=${_buildUs ~/ _frames} avgRasterUs=${_rasterUs ~/ _frames} '
          'longGaps=$_longGaps busy=$_busyFrames paintCalls=$_paintCalls avgDmPaintUs=$paintUs '
          'gapUs=$_minGapUs..$_maxGapUs avgVsyncDelayUs=${_vsyncDelayUs ~/ _frames}';
    }
    _startUs = vsyncUs;
    _resetWindow();
    return log;
  }

  void dispatch(
    Iterable<DanmakuElem> items, {
    required int manual,
    required int active,
    required bool Function(DanmakuElem) add,
  }) {
    final reserves = <DanmakuElem>[];
    final selected = select(
      items,
      manual: manual,
      active: active,
      reserves: reserves,
    );
    var vacancies = 0;
    for (final item in selected) {
      if (!add(item) && !item.isSelf) vacancies++;
    }
    for (final item in reserves) {
      if (vacancies == 0) break;
      if (add(item)) {
        vacancies--;
        _rejected--;
      }
    }
  }

  Iterable<DanmakuElem> select(
    Iterable<DanmakuElem> items, {
    required int manual,
    required int active,
    List<DanmakuElem>? reserves,
  }) {
    final minimum = weight(manual);
    final eligible = <DanmakuElem>[];
    int remaining = cap - active;
    int nonSelf = 0;
    for (final item in items) {
      if (item.isSelf) {
        remaining--;
        eligible.add(item);
      } else if (item.weight >= minimum) {
        nonSelf++;
        eligible.add(item);
      }
    }
    if (eligible.length + active <= cap) return eligible;
    if (nonSelf > 0) {
      _rejected += math.max(0, nonSelf - math.max(0, remaining));
    }
    if (remaining <= 0) return eligible.where((item) => item.isSelf);

    final ranked = <int>[];
    for (int index = 0; index < eligible.length; index++) {
      if (!eligible[index].isSelf) ranked.add(index);
    }
    ranked.sort((left, right) {
      final order = eligible[right].weight.compareTo(eligible[left].weight);
      return order != 0 ? order : left.compareTo(right);
    });
    final keep = ranked.take(remaining).toSet();
    if (reserves != null) {
      // Limit extra paragraph layouts to one per track type, even in a burst.
      final types = <int>{};
      for (final index in ranked.skip(remaining)) {
        final item = eligible[index];
        final type = switch (item.mode) {
          4 || 5 => 4,
          7 => 7,
          _ => 1,
        };
        if (types.add(type)) reserves.add(item);
        if (types.length == 3) break;
      }
    }
    return <DanmakuElem>[
      for (int index = 0; index < eligible.length; index++)
        if (eligible[index].isSelf || keep.contains(index)) eligible[index],
    ];
  }
}
