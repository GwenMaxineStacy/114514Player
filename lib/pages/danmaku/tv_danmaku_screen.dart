import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FlutterView, FramePhase, FrameTiming;

import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/danmaku/tv_danmaku.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:canvas_danmaku/special_danmaku_painter.dart';
import 'package:canvas_danmaku/static_danmaku_painter.dart';
import 'package:canvas_danmaku/utils/utils.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:material_ui/material_ui.dart';

typedef _Item = DanmakuItem<DanmakuExtra>;

class TvDanmakuScreen extends StatefulWidget {
  const TvDanmakuScreen({
    super.key,
    required this.createdController,
    required this.budget,
    required this.option,
    required this.size,
    required this.visible,
    this.blocked = false,
    this.manualWeight,
    this.onReport,
  });

  final ValueChanged<DanmakuController<DanmakuExtra>> createdController;
  final TvDanmakuBudget budget;
  final DanmakuOption option;
  final Size size;
  final bool visible;
  final bool blocked;
  final int Function()? manualWeight;
  final ValueChanged<String>? onReport;

  @override
  State<TvDanmakuScreen> createState() => _TvDanmakuScreenState();
}

class _TvDanmakuScreenState extends State<TvDanmakuScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _scroll = <List<_Item>>[];
  final _fixed = <_Item?>[];
  final _special = <_Item>[];
  final _scrollPaint = ValueNotifier(0);
  final _specialPaint = ValueNotifier(0);
  final _fixedPaint = ValueNotifier(0);
  final _clock = Stopwatch();
  late final Ticker _ticker;
  late FlutterView _view;
  int _lastPaintSlot = -1;
  Timer? _expiry;
  late DanmakuOption _option;
  late Size _layoutSize;
  late double _lineHeight;
  bool _playing = true;
  bool _running = false;
  int _scrollCount = 0;
  int _tickUs = 0;
  int _tickBaseUs = 0;
  int _lastRawUs = 0;
  int? _firstMovingVsyncUs;

  bool get _moving => _scrollCount > 0 || _special.isNotEmpty;
  int get _active => _scrollCount + _special.length + _fixed.nonNulls.length;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addObserver(this);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _option = widget.option;
    _layoutTracks();
    _syncRunning();
    widget.createdController(
      DanmakuController<DanmakuExtra>(
        addDanmaku: _add,
        updateOption: _updateOption,
        pause: () => _setPlaying(false),
        resume: () => _setPlaying(true),
        clear: _clear,
        getOption: () => _option,
        isRunning: () => _running && mounted,
        findDanmaku: _find,
        findSingleDanmaku: (position) => _find(position).firstOrNull,
        getTrackCount: () => _scroll.length,
        scrollDanmaku: _scroll,
        staticDanmaku: _fixed,
        specialDanmaku: _special,
      ),
    );
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || !_running || !_moving || !_ticker.isTicking) return;
    final first = _firstMovingVsyncUs;
    if (first == null) return;
    final active = _active;
    final manual = widget.manualWeight?.call() ?? 0;
    for (final timing in timings) {
      // Flutter batches timings. Discard frames from loading and navigation.
      final vsyncUs = timing.timestampInMicroseconds(FramePhase.vsyncStart);
      // Ignore initial decoder and shader warm-up, even when the first
      // moving comments already appeared in the same batch.
      if (vsyncUs - first < 500000) continue;
      final log = widget.budget.recordFrame(
        vsyncUs: vsyncUs,
        vsyncDelayUs: timing.vsyncOverhead.inMicroseconds,
        buildUs: timing.buildDuration.inMicroseconds,
        rasterUs: timing.rasterDuration.inMicroseconds,
        manual: manual,
        active: active,
      );
      if (log != null) {
        widget.onReport?.call(
          '$log active=$active fixed=${_fixed.nonNulls.length} '
          'special=${_special.length}',
        );
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.of(context);
    widget.budget.updateRefreshRate(_view.display.refreshRate);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final family = DefaultTextStyle.of(context).style.fontFamily;
    if (ratio != DmUtils.devicePixelRatio || family != DmUtils.fontFamily) {
      DmUtils.devicePixelRatio = ratio;
      DmUtils.fontFamily = family;
      _invalidateImages();
    }
  }

  @override
  void didChangeMetrics() {
    widget.budget.updateRefreshRate(_view.display.refreshRate);
  }

  @override
  void didUpdateWidget(TvDanmakuScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.budget != oldWidget.budget) {
      widget.budget.updateRefreshRate(_view.display.refreshRate);
    }
    _syncRunning();
    if (!widget.visible || widget.size.isEmpty) {
      _clear();
    }
    final optionChanged =
        oldWidget.option != widget.option &&
        !_sameOption(oldWidget.option, widget.option);
    if (oldWidget.size != widget.size || optionChanged) {
      _updateOption(
        optionChanged ? widget.option : _option,
        previousWidth: oldWidget.size.width,
      );
    }
  }

  static bool _sameOption(DanmakuOption left, DanmakuOption right) =>
      left.fontSize == right.fontSize &&
      left.fontWeight == right.fontWeight &&
      left.area == right.area &&
      left.durationInMilliseconds == right.durationInMilliseconds &&
      left.staticDurationInMilliseconds == right.staticDurationInMilliseconds &&
      left.hideTop == right.hideTop &&
      left.hideBottom == right.hideBottom &&
      left.hideScroll == right.hideScroll &&
      left.hideSpecial == right.hideSpecial &&
      left.strokeWidth == right.strokeWidth &&
      left.scrollFixedVelocity == right.scrollFixedVelocity &&
      left.massiveMode == right.massiveMode &&
      left.static2Scroll == right.static2Scroll &&
      left.safeArea == right.safeArea &&
      left.lineHeight == right.lineHeight;

  void _layoutTracks() {
    _layoutSize = widget.size;
    DmUtils.updateSelfSendPaint(_option.strokeWidth);
    final text = TextPainter(
      text: TextSpan(
        text: trUi('弹幕', 'Danmaku'),
        style: TextStyle(
          fontSize: _option.fontSize,
          height: _option.lineHeight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _lineHeight = text.height;
    text.dispose();
    final rows = widget.size.height * _option.area ~/ _lineHeight;
    final reserve = _option.safeArea && _option.area == 1 ? 1 : 0;
    final count = math.max(1, rows - reserve);
    while (_scroll.length > count) {
      final track = _scroll.removeLast();
      _scrollCount -= track.length;
      for (final item in track) {
        item.dispose();
      }
      _fixed.removeLast()?.dispose();
    }
    while (_scroll.length < count) {
      _scroll.add([]);
      _fixed.add(null);
    }
  }

  void _invalidateImages() {
    final normal = _scroll.expand((track) => track).followedBy(_fixed.nonNulls);
    for (final item in normal.followedBy(_special)) {
      item.dispose();
    }
    _scrollPaint.value++;
    _specialPaint.value++;
    _fixedPaint.value++;
  }

  void _updateOption(DanmakuOption option, {double? previousWidth}) {
    if (!mounted) return;
    final old = _option;
    if (_sameOption(old, option) && _layoutSize == widget.size) return;
    _option = option;
    final layoutChanged =
        old.fontSize != option.fontSize ||
        old.lineHeight != option.lineHeight ||
        old.area != option.area ||
        old.strokeWidth != option.strokeWidth ||
        old.safeArea != option.safeArea ||
        _layoutSize != widget.size;
    if (layoutChanged) _layoutTracks();
    if (option.hideScroll) _clearScroll();
    if (option.hideSpecial) _clearSpecial();
    final now = _clock.elapsedMilliseconds;
    final oldDuration = old.staticDurationInMilliseconds;
    final newDuration = option.staticDurationInMilliseconds;
    for (int index = 0; index < _fixed.length; index++) {
      final item = _fixed[index];
      if (item == null) continue;
      if (option.hideWhat(item.content.type)) {
        item.dispose();
        _fixed[index] = null;
      } else if (oldDuration > 0 && oldDuration != newDuration) {
        // Preserve the fraction already displayed across playback speed changes.
        final elapsed = now - item.drawTick!;
        item.drawTick = now - (elapsed * newDuration / oldDuration).round();
      }
    }
    final textChanged =
        old.fontSize != option.fontSize ||
        old.fontWeight != option.fontWeight ||
        old.strokeWidth != option.strokeWidth;
    if (textChanged) _invalidateImages();
    final oldWidth = previousWidth ?? widget.size.width;
    if (textChanged || oldWidth != widget.size.width) {
      for (final track in _scroll) {
        for (final item in track) {
          final distance = oldWidth + item.width;
          final progress = item.drawTick == null || distance <= 0
              ? 0.0
              : ((oldWidth - item.xPosition) / distance).clamp(0.0, 1.0);
          item.drawParagraphIfNeeded(
            option.fontSize,
            option.fontWeight,
            option.strokeWidth,
          );
          item.xPosition =
              widget.size.width - progress * (widget.size.width + item.width);
        }
      }
    }
    _refresh();
  }

  bool _add(DanmakuContentItem<DanmakuExtra> content) {
    if (!mounted ||
        !widget.visible ||
        widget.size.isEmpty ||
        _option.hideWhat(content.type)) {
      return false;
    }
    // Live messages arrive individually without the video's cloud weight.
    // Apply the shared limit before allocating paragraphs or images.
    if (!content.selfSend && _active >= widget.budget.cap) {
      widget.budget.recordFullScreen();
      return false;
    }
    if (content is SpecialDanmakuContentItem<DanmakuExtra>) {
      _special.add(
        _Item(
          content: content,
          width: 0,
          height: 0,
          image: DmUtils.recordSpecialDanmakuImg(
            content: content,
            fontWeight: _option.fontWeight,
            strokeWidth: _option.strokeWidth,
          ),
        ),
      );
      _specialPaint.value++;
    } else {
      final paragraph = DmUtils.generateParagraph(
        content: content,
        fontSize: _option.fontSize,
        fontWeight: _option.fontWeight,
      );
      try {
        final width =
            paragraph.maxIntrinsicWidth +
            _option.strokeWidth +
            (content.selfSend ? 4 : 0);
        final slot = _slot(content, width);
        if (slot == null) {
          widget.budget.recordNoTrack();
          return false;
        }
        final item = _Item(
          content: content,
          width: width,
          height: paragraph.height + _option.strokeWidth,
          xPosition: widget.size.width,
          image: DmUtils.recordDanmakuImage(
            contentParagraph: paragraph,
            content: content,
            fontSize: _option.fontSize,
            fontWeight: _option.fontWeight,
            strokeWidth: _option.strokeWidth,
          ),
        );
        if (slot.fixed) {
          _fixed[slot.index] = item..drawTick = _clock.elapsedMilliseconds;
          _fixedPaint.value++;
          if (_expiry == null) _scheduleExpiry();
          return true;
        }
        _scroll[slot.index].add(item);
        _scrollCount++;
        _scrollPaint.value++;
      } finally {
        paragraph.dispose();
      }
    }
    _syncTicker();
    return true;
  }

  ({int index, bool fixed})? _slot(
    DanmakuContentItem<DanmakuExtra> content,
    double width,
  ) {
    final viewWidth = widget.size.width;
    if (content.type != DanmakuItemType.scroll) {
      if (!_option.static2Scroll || width <= viewWidth) {
        final index = content.type == DanmakuItemType.bottom
            ? _fixed.lastIndexOf(null)
            : _fixed.indexOf(null);
        if (index >= 0) return (index: index, fixed: true);
      }
      if (!content.selfSend && (!_option.static2Scroll || _option.hideScroll)) {
        return null;
      }
    }
    for (int index = 0; index < _scroll.length; index++) {
      final last = _scroll[index].lastOrNull;
      if (last != null) {
        final right = last.xPosition + last.width;
        if (right > viewWidth) continue;
        if (!_option.scrollFixedVelocity &&
            last.width < width &&
            right * width > viewWidth * (viewWidth - last.xPosition)) {
          continue;
        }
      }
      return (index: index, fixed: false);
    }
    if (content.selfSend) return (index: 0, fixed: false);
    if (!_option.massiveMode) return null;
    return (index: _scrollCount % _scroll.length, fixed: false);
  }

  void _setPlaying(bool playing) {
    if (!mounted) return;
    _playing = playing;
    _syncRunning();
  }

  void _syncRunning() {
    final running =
        _playing && widget.visible && !widget.blocked && !widget.size.isEmpty;
    if (running == _running) return;
    _running = running;
    if (running) {
      _clock.start();
    } else {
      _clock.stop();
    }
    _refresh();
  }

  void _refresh() {
    _syncTicker();
    _scheduleExpiry();
    _scrollPaint.value++;
    _specialPaint.value++;
    _fixedPaint.value++;
  }

  void _syncTicker() {
    if (_running && _moving) {
      if (!_ticker.isActive) {
        _firstMovingVsyncUs = null;
        _tickBaseUs = _tickUs;
        _lastRawUs = _tickBaseUs;
        _lastPaintSlot = -1;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      widget.budget.resetSample();
    }
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    _expiry = null;
    if (!_running) return;
    final now = _clock.elapsedMilliseconds;
    int? delay;
    for (int index = 0; index < _fixed.length; index++) {
      final item = _fixed[index];
      if (item == null) continue;
      final left =
          _option.staticDurationInMilliseconds.ceil() + item.drawTick! - now;
      if (item.expired || (left <= 0 && !item.suspend)) {
        item.dispose();
        _fixed[index] = null;
        _fixedPaint.value++;
      } else {
        final next = left > 0 ? left : 250;
        if (delay == null || next < delay) delay = next;
      }
    }
    if (delay != null) {
      _expiry = Timer(Duration(milliseconds: delay), _scheduleExpiry);
    }
  }

  void _onTick(Duration elapsed) {
    _firstMovingVsyncUs ??=
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    final hz = _view.display.refreshRate;
    widget.budget.updateRefreshRate(hz);
    if (hz.isFinite && hz > TvDanmakuBudget.maxFps + 0.01) {
      // Allow a quarter frame of timestamp jitter without admitting the
      // intermediate refresh on a double-rate display.
      final periodUs = Duration.microsecondsPerSecond / widget.budget.targetFps;
      final slot = (elapsed.inMicroseconds / periodUs + 0.25).floor();
      if (slot == _lastPaintSlot) return;
      _lastPaintSlot = slot;
    }
    // Smooth short bursts without snapping all comments back to raw time
    // when the accumulated error crosses the limit.
    final period = Duration.microsecondsPerSecond / widget.budget.targetFps;
    final raw = _tickBaseUs + elapsed.inMicroseconds;
    final interval = raw - _lastRawUs;
    final lag = _lastRawUs - _tickUs;
    _lastRawUs = raw;
    final predicted = _tickUs + period.round();
    final error = raw - predicted;
    if (interval > 0 &&
        interval <= period * 3.5 &&
        (error.abs() < period * 0.12 ||
            interval > period * 1.4 ||
            interval < period * 0.6 ||
            lag.abs() > period * 0.1)) {
      final limit = (period * 1.5).round();
      final correction = (error / 8).round().clamp(-limit ~/ 4, limit ~/ 4);
      _tickUs = (predicted + correction).clamp(raw - limit, raw + limit);
    } else {
      _tickUs = raw;
    }
    if (_scrollCount > 0) {
      for (final track in _scroll) {
        if (track.isNotEmpty) _scrollCount -= _removeExpired(track);
      }
      _scrollPaint.value++;
    }
    if (_special.isNotEmpty) {
      _removeExpired(_special);
      _specialPaint.value++;
    }
    if (!_moving) _syncTicker();
  }

  static int _removeExpired(List<_Item> items) {
    final length = items.length;
    for (int index = length - 1; index >= 0; index--) {
      if (items[index].expired) items.removeAt(index).dispose();
    }
    return length - items.length;
  }

  void _paintScroll(Canvas canvas, Size size) {
    if (_scrollCount > 0) {
      // The scroll painter uses the ratio of tick delta to duration.
      // Supply both in microseconds so a 20 ms frame never rounds to 19/21 ms.
      final durationUs = _option.durationInMilliseconds * 1000.0;
      ScrollDanmakuPainter(
        length: _scrollCount,
        trackHeight: _lineHeight,
        danmakuItems: _scroll,
        durationInMilliseconds: _option.scrollFixedVelocity
            ? -size.width / durationUs
            : durationUs,
        fontSize: _option.fontSize,
        fontWeight: _option.fontWeight,
        strokeWidth: _option.strokeWidth,
        running: _running,
        tick: _tickUs,
        batchThreshold: _scrollCount,
      ).paint(canvas, size);
    }
  }

  void _paintSpecial(Canvas canvas, Size size) {
    if (_special.isNotEmpty) {
      SpecialDanmakuPainter(
        length: _special.length,
        danmakuItems: _special,
        fontSize: _option.fontSize,
        fontWeight: _option.fontWeight,
        strokeWidth: _option.strokeWidth,
        running: _running,
        tick: _tickUs ~/ 1000,
        batchThreshold: _special.length,
      ).paint(canvas, size);
    }
  }

  void _paintFixed(Canvas canvas, Size size) {
    final count = _fixed.nonNulls.length;
    if (count == 0) return;
    StaticDanmakuPainter(
      count: count,
      trackHeight: _lineHeight,
      danmakuItems: _fixed,
      staticDurationInMilliseconds: _option.staticDurationInMilliseconds,
      fontSize: _option.fontSize,
      fontWeight: _option.fontWeight,
      strokeWidth: _option.strokeWidth,
      tick: _clock.elapsedMilliseconds,
    ).paint(canvas, size);
  }

  Iterable<(double, _Item)> _find(Offset position) sync* {
    if (!widget.visible || !widget.size.contains(position)) return;
    final index = position.dy ~/ _lineHeight;
    if (index < 0 || index >= _scroll.length) return;
    final top = index * _lineHeight;
    bool hit(_Item item) =>
        !item.expired &&
        position.dx >= item.xPosition &&
        position.dx <= item.xPosition + item.width;
    final fixed = _fixed[index];
    if (fixed != null && hit(fixed)) yield (top, fixed);
    for (final item in _scroll[index].reversed) {
      if (hit(item)) yield (top, item);
    }
  }

  void _clearScroll() {
    for (final track in _scroll) {
      for (final item in track) {
        item.dispose();
      }
      track.clear();
    }
    _scrollCount = 0;
  }

  void _clearSpecial() {
    for (final item in _special) {
      item.dispose();
    }
    _special.clear();
  }

  void _clear() {
    if (!mounted) return;
    _clearScroll();
    _clearSpecial();
    for (int index = 0; index < _fixed.length; index++) {
      _fixed[index]?.dispose();
      _fixed[index] = null;
    }
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _running = false;
    _clock.stop();
    _clear();
    _ticker.dispose();
    _scrollPaint.dispose();
    _specialPaint.dispose();
    _fixedPaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ClipRect(
      clipBehavior: Clip.hardEdge,
      child: Stack(
        alignment: Alignment.topLeft,
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              willChange: true,
              painter: _LayerPainter(_scrollPaint, _paintScroll, widget.budget),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              painter: _LayerPainter(_fixedPaint, _paintFixed, widget.budget),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              willChange: true,
              painter: _LayerPainter(
                _specialPaint,
                _paintSpecial,
                widget.budget,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LayerPainter extends CustomPainter {
  const _LayerPainter(Listenable signal, this.draw, this.budget)
    : super(repaint: signal);

  final void Function(Canvas, Size) draw;
  final TvDanmakuBudget budget;

  @override
  void paint(Canvas canvas, Size size) {
    budget.startPaint();
    try {
      draw(canvas, size);
    } finally {
      budget.endPaint();
    }
  }

  @override
  bool shouldRepaint(_LayerPainter oldDelegate) => oldDelegate.draw != draw;
}
