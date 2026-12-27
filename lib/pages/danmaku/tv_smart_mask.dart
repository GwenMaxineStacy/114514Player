import 'package:PiliPlus/pages/danmaku/tv_mask_data.dart';
import 'package:PiliPlus/pages/danmaku/tv_mask_source.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class TvSmartMask extends StatefulWidget {
  const TvSmartMask({
    super.key,
    required this.player,
    required this.url,
    required this.aspect,
    this.top = 4,
    required this.child,
  });
  final PlPlayerController player;
  final String? url;
  final double aspect;
  final double top;
  final Widget child;

  @override
  State<TvSmartMask> createState() => _TvSmartMaskState();
}

class _TvSmartMaskState extends State<TvSmartMask>
    with SingleTickerProviderStateMixin {
  final _shape = ValueNotifier<MaskShape?>(null);
  final _elapsed = Stopwatch();
  late final Ticker _ticker;
  bool _reported = false;
  MaskSource? _source;
  MaskIndex? _index;
  final _segments = <int, MaskSegment?>{};
  final _pending = <int>{};
  int _position = 0;
  int _displayTime = 0;
  int _current = -1;
  int _lastPaint = -1;
  MaskFrame? _frame;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _start();
  }

  @override
  void didUpdateWidget(TvSmartMask oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player || oldWidget.url != widget.url) {
      _stop(oldWidget.player);
      _start();
    }
  }

  Future<void> _start() async {
    final url = widget.url;
    if (url == null) return;
    final uri = maskUri(url);
    if (uri == null) return;
    final player = widget.player;
    final source = _source = MaskSource(uri);
    try {
      final index = await source.index();
      if (_source != source) return;
      player.logTvPlayback(
        trUi(
          '防挡蒙版分段 ${index.times.length}',
          'Mask segments: ${index.times.length}',
        ),
      );
      _index = index;
      player
        ..addPositionListener(_sync)
        ..addStatusLister(_status);
      _status(player.playerStatus);
    } catch (error) {
      if (_source == source) {
        player.logTvPlayback(
          trUi(
            '防挡蒙版加载失败 ${error.runtimeType}',
            'Could not load mask: ${error.runtimeType}',
          ),
        );
        _stop(player);
      }
    }
  }

  void _stop(PlPlayerController player) {
    _reported = false;
    _source?.close();
    _source = null;
    _index = null;
    player
      ..removePositionListener(_sync)
      ..removeStatusLister(_status);
    _ticker.stop();
    _segments.clear();
    _pending.clear();
    _current = -1;
    _frame = null;
    _shape.value = null;
  }

  void _status(PlayerStatus status) {
    if (status.isPlaying && !_ticker.isActive) _ticker.start();
    if (!status.isPlaying) _ticker.stop();
    _sync(Duration(milliseconds: widget.player.positionInMilliseconds));
  }

  void _sync(Duration position) {
    _elapsed
      ..reset()
      ..start();
    _position = position.inMilliseconds;
    _lastPaint = -1;
    _update(_position);
  }

  void _tick(Duration _) {
    final player = widget.player;
    if (player.isBuffering.value || player.isSeeking.value) return;
    final delta = _elapsed.elapsedMilliseconds.clamp(0, 350);
    if (delta - _lastPaint < 33) return;
    _lastPaint = delta;
    _update(_position + (delta * player.playbackSpeed).round());
  }

  void _update(int time) {
    final index = _index;
    if (index == null) return;
    _displayTime = time;
    final current = index.segmentAt(time);
    if (_current != current) {
      _current = current;
      _segments.removeWhere((key, _) => key != current && key != current + 1);
    }
    if (current >= 0) _request(index, current);
    if (current + 1 < index.times.length &&
        index.times[current + 1] - time <= 2000) {
      _request(index, current + 1);
    }
    final frame = _segments[current]?.frameAt(time);
    if (identical(frame, _frame)) return;
    _frame = frame;
    _shape.value = frame?.materialize();
    if (!_reported && _shape.value != null) {
      _reported = true;
      widget.player.logTvPlayback(
        trUi('防挡蒙版已应用 $time ms', 'Mask applied at $time ms'),
      );
    }
  }

  Future<void> _request(MaskIndex index, int segment) async {
    if (_segments.containsKey(segment) ||
        _pending.length >= 2 ||
        !_pending.add(segment)) {
      return;
    }
    MaskSegment? result;
    try {
      result = await _source!.load(index, segment);
    } catch (error) {
      if (_index == index && !_reported) {
        widget.player.logTvPlayback(
          trUi(
            '防挡分段加载失败 ${error.runtimeType}',
            'Could not load mask segment: ${error.runtimeType}',
          ),
        );
      }
      // Remember a failed segment until it leaves the playback window.
    }
    if (_index != index) return;
    _pending.remove(segment);
    if (segment == _current || segment == _current + 1) {
      _segments[segment] = result;
    }
    _update(_displayTime);
  }

  @override
  void dispose() {
    _stop(widget.player);
    _ticker.dispose();
    _shape.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipPath(
    clipBehavior: widget.url == null ? Clip.none : Clip.hardEdge,
    clipper: widget.url != null
        ? _MaskClipper(_shape, widget.aspect, widget.top)
        : null,
    child: widget.child,
  );
}

class _MaskClipper extends CustomClipper<Path> {
  _MaskClipper(this.shape, this.aspect, this.top) : super(reclip: shape);
  final ValueNotifier<MaskShape?> shape;
  final double aspect;
  final double top;

  @override
  Path getClip(Size size) =>
      shape.value?.clip(size, aspect, top: top) ??
      (Path()..addRect(Offset.zero & size));

  @override
  bool shouldReclip(_MaskClipper oldClipper) =>
      oldClipper.aspect != aspect ||
      oldClipper.shape != shape ||
      oldClipper.top != top;
}
