import 'package:PiliPlus/plugin/pl_player/playback.dart';

import 'dart:ui' as ui;

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class TvMedia3 extends PlaybackPublisher
    with TvAudioSettings
    implements Playback {
  TvMedia3({this.audioOnly = false}) {
    if (isTelevision) watchTvAudioSettings();
  }

  final bool audioOnly;
  final _output = ValueNotifier<(double?, int?)>((null, null));
  ValueListenable<(double?, int?)> get output => _output;
  static final _sessions = <int, TvMedia3>{};
  String userAgent = 'Mozilla/5.0';
  String referer = 'https://www.bilibili.com/';
  double _gain = 0.125;
  double get gain => _gain;
  bool _leveling = false;
  double? _measuredGain;
  int _multichannelDb = 0;
  Map<String, Object?> _options = {};
  List<int>? _underlayBounds;
  static const _channel = MethodChannel('piliplus/media3');
  static const firstFrameError = '硬解未出画面，请按主页键回到电视桌面，再打开 114514Player 重试';
  static final _decoderRates = <(int, int), Future<Map<String, double>>>{};

  static Future<TvHdrSupport> hdrSupport(
    List<Map<String, Object>> tracks,
  ) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'hdrSupport',
        {'tracks': tracks},
      );
      return TvHdrSupport(
        hdr: result?['hdr'] == true,
        hdrVivid: result?['hdrVivid'] == true,
        dolbyVision: result?['dolbyVision'] == true,
        supported:
            (result?['supported'] as List?)?.whereType<int>().toSet() ??
            const {},
      );
    } on PlatformException {
      return const TvHdrSupport();
    } on MissingPluginException {
      return const TvHdrSupport();
    }
  }

  static Future<Map<String, double>> decoderRates(int width, int height) =>
      _decoderRates.putIfAbsent((width, height), () async {
        try {
          return await _channel.invokeMapMethod<String, double>(
                'decoderRates',
                {'width': width, 'height': height},
              ) ??
              const {};
        } on PlatformException {
          return const {};
        } on MissingPluginException {
          return const {};
        }
      });

  static int _nextId = 0;
  final id = ++_nextId;
  String summary = 'Media3';
  String? videoDecoder;
  String? videoFormat;
  String? audioFormat;
  String? audioOutput;
  String? cdnStats;
  // Throughput can change while playback is stalled at the same position.
  Stream<Duration> get statsUpdates => positionController.stream;
  double? frameRate;
  int? audioSampleRate;
  int? frames;
  bool switchingAudio = false;
  int? droppedFrames;
  int? skippedFrames;
  bool active = true;

  Future<void> start(Map<String, Object?> options) async {
    if (!active) return;
    _clearCompletion();
    _sessions[id] = this;
    _channel.setMethodCallHandler((call) async {
      final session = _sessions[(call.arguments as Map)['id']];
      await session?._receive(call);
    });
    // Each open must invalidate pending dub selections, even for reused options.
    _options = {...options};
    switchingAudio = false;
    summary = 'Media3';
    videoDecoder = videoFormat = audioFormat = audioOutput = null;
    cdnStats = null;
    frameRate = null;
    frames = droppedFrames = skippedFrames = audioSampleRate = null;
    _output.value = (null, null);
    _underlayBounds = _RenderVideoHole.visible[id]?.bounds;
    final backups = options['dashBackupUrls'];
    await _channel.invokeMethod<void>('open', {
      ...options,
      'id': id,
      'volume': gain,
      'passthrough': isTelevision && Pref.tvPassthrough,
      'parallelCdn':
          isTelevision &&
          options['live'] != true &&
          options['audioOnly'] != true &&
          backups is Map &&
          backups.containsKey(options['video']) &&
          Pref.tvParallelCdn,
      'videoBandwidth': switch (options['videoBandwidth']) {
        final int bits when bits > 0 => bits,
        _ => 0,
      },
      'leveling': _leveling,
      'multichannelDb': _multichannelDb,
      'measuredGain': _measuredGain,
      'bounds': ?_underlayBounds,
    });
  }

  Future<void> _syncUnderlay(List<int>? bounds) async {
    if (!active || listEquals(_underlayBounds, bounds)) return;
    _underlayBounds = bounds;
    await _channel.invokeMethod<void>('underlay', {'id': id, 'bounds': bounds});
  }

  Future<void> openUrl(
    String uri, {
    Duration? startAt,
    bool play = true,
  }) async {
    await start({
      'video': uri,
      'audioOnly': audioOnly,
      'ua': userAgent,
      'referer': referer,
      'position': startAt?.inMilliseconds ?? 0,
      'rate': state.rate,
    });
    if (play) await this.play();
  }

  Future<bool> selectAudioTrack(int index) async {
    if (!active || audioOnly || index < 0) return false;
    final options = _options;
    try {
      final ok = await _channel.invokeMethod<bool>('selectAudioTrack', {
        'id': id,
        'index': index,
      });
      if (ok != true || !active || !identical(options, _options)) return false;
      _options = {...options, 'audioIndex': index};
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> reload() async {
    await start({
      ..._options,
      'position': _options['live'] == true ? 0 : state.position.inMilliseconds,
      'rate': state.rate,
    });
    await play();
  }

  void _clearCompletion() {
    if (!active || !state.completed) return;
    state.completed = false;
    completedController.add(false);
  }

  @override
  Future<void> play() {
    _clearCompletion();
    return send('play');
  }

  @override
  Future<void> pause() => send('pause');
  @override
  Future<void> seek(Duration duration) {
    _clearCompletion();
    state.position = duration;
    return send('seek', duration.inMilliseconds);
  }

  @override
  Future<void> setRate(double rate) {
    state.rate = rate;
    return send('rate', rate);
  }

  @override
  void updateTvAudio(
    double gain, {
    required bool leveling,
    double? measuredGain,
  }) {
    if (!active) return;
    final multichannelDb = isTelevision ? Pref.tvMultichannelDb : 0;
    if (_gain == gain &&
        _leveling == leveling &&
        _measuredGain == measuredGain &&
        _multichannelDb == multichannelDb) {
      return;
    }
    _gain = gain;
    _leveling = leveling;
    _measuredGain = measuredGain;
    _multichannelDb = multichannelDb;
    if (_options.isEmpty) return;
    _channel.invokeMethod<void>('volume', {
      'id': id,
      'value': gain,
      'leveling': leveling,
      'multichannelDb': _multichannelDb,
      'measuredGain': _measuredGain,
    });
  }

  @override
  Future<void> setVolume(double volume) async {
    if (isTelevision) refreshTvAudio();
  }

  @override
  Future<ui.Image?> screenshot() async {
    final bytes = await _channel.invokeMethod<Uint8List>('screenshot', {
      'id': id,
    });
    if (bytes == null) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<void> send(String action, [num? value]) async {
    if (!active || _options.isEmpty) return;
    await _channel.invokeMethod<void>(action, {'id': id, 'value': value});
  }

  Future<void> _receive(MethodCall call) async {
    final data = call.arguments as Map;
    if (!active || data['id'] != id) return;
    if (call.method == 'failed') {
      errorController.add(
        data['missingFirstFrame'] == true
            ? firstFrameError
            : trUi('Media3 播放失败', 'Media3 playback failed'),
      );
      return;
    }
    final current = state;
    switchingAudio = data['switchingAudio'] == true;
    final wasCompleted = current.completed;
    final position = Duration(milliseconds: data['position'] as int);
    final duration = Duration(milliseconds: data['duration'] as int);
    current
      ..position = position
      ..buffer = Duration(milliseconds: data['buffer'] as int)
      ..playing = data['playing'] as bool
      ..completed = data['ended'] as bool
      ..buffering = data['buffering'] as bool
      ..width = data['width'] as int
      ..height = data['height'] as int;
    if (current.width > 0 && current.height > 0) {
      sizeController.add((current.width, current.height));
      final pixelRatio = data['pixelRatio'] as num? ?? 1;
      _output.value = (
        current.width * pixelRatio / current.height,
        data['textureId'] as int?,
      );
    }
    videoDecoder = data['decoder'] as String?;
    videoFormat = data['format'] as String?;
    audioFormat = data['audioFormat'] as String?;
    audioOutput = data['audioOutput'] as String?;
    cdnStats = data['cdnStats'] as String?;
    audioSampleRate = data['audioRate'] as int?;
    frames = data['frames'] as int?;
    droppedFrames = data['drops'] as int?;
    skippedFrames = data['skipped'] as int?;
    // Progressive DASH segments may omit the frame rate reported by the manifest.
    final fps = (data['fps'] as num?)?.toDouble() ?? 0;
    final rate = fps.isFinite && fps > 0
        ? fps
        : (_options['sourceFps'] as num?)?.toDouble() ?? 0.0;
    frameRate = rate.isFinite && rate > 0 ? rate : null;
    summary = trUi(
      'Media3 ${videoFormat ?? '—'} ${current.width}×${current.height} '
          '${frameRate == null ? '' : '${frameRate!.toStringAsFixed(2)} fps '}'
          '${position.inSeconds}s 缓存 ${(current.buffer - position).inMilliseconds}ms '
          '输出 ${frames ?? '—'} 丢帧 ${droppedFrames ?? '—'} 跳过 ${skippedFrames ?? '—'}',
      'Media3 ${videoFormat ?? '—'} ${current.width}×${current.height} '
          '${frameRate == null ? '' : '${frameRate!.toStringAsFixed(2)} fps '}'
          '${position.inSeconds}s buffer ${(current.buffer - position).inMilliseconds}ms '
          'Rendered ${frames ?? '—'} dropped ${droppedFrames ?? '—'} skipped ${skippedFrames ?? '—'}',
    );
    if (duration > Duration.zero) {
      current.duration = duration;
      durationController.add(duration);
    }
    playingController.add(current.playing);
    bufferingController.add(current.buffering);
    positionController.add(position);
    bufferController.add(current.buffer);
    if (current.completed != wasCompleted) {
      completedController.add(current.completed);
    }
  }

  @override
  Future<void> dispose() async {
    if (!active) return;
    active = false;
    _output.dispose();
    _sessions.remove(id);
    if (_sessions.isEmpty) _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('release', {'id': id});
    } finally {
      await super.dispose();
    }
  }
}

class TvMediaSurface extends StatelessWidget {
  const TvMediaSurface(
    this.player, {
    super.key,
    required this.initialRatio,
    this.transparentBackground = false,
  });

  final TvMedia3 player;
  final double initialRatio;
  final bool transparentBackground;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<(double?, int?)>(
    valueListenable: player._output,
    child: _VideoHole(
      player.id,
      View.of(context),
      transparentBackground,
      key: ValueKey((player.id, transparentBackground)),
    ),
    builder: (context, output, child) {
      final (ratio, textureId) = output;
      final aspect = ratio ?? initialRatio;
      return Center(
        child: AspectRatio(
          aspectRatio: aspect.isFinite && aspect > 0 ? aspect : 16 / 9,
          child: textureId == null ? child : Texture(textureId: textureId),
        ),
      );
    },
  );
}

class _VideoHole extends LeafRenderObjectWidget {
  const _VideoHole(this.id, this.view, this.transparentBackground, {super.key});

  final int id;
  final ui.FlutterView view;
  final bool transparentBackground;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderVideoHole(id, view, transparentBackground);
}

class _RenderVideoHole extends RenderBox {
  _RenderVideoHole(this.id, this.view, this.transparentBackground);

  static final visible = <int, _RenderVideoHole>{};
  final int id;
  final ui.FlutterView view;
  final bool transparentBackground;
  final _layers = <ContainerLayer>[];
  final _transform = Matrix4.identity();
  VoidCallback? _removeCallback;
  List<int>? bounds;
  static final _pending = <int>{};

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    _removeCallback?.call();
    // The dedicated video route already exposes the native SurfaceView.
    // Embedded previews still need to punch through their page background.
    if (!transparentBackground) {
      context.canvas.drawRect(
        offset & size,
        Paint()
          ..blendMode = BlendMode.clear
          ..isAntiAlias = false,
      );
      context.setWillChangeHint();
    }
    _removeCallback = context.addCompositionCallback(_onComposition);
  }

  void _onComposition(Layer layer) {
    _layers.clear();
    if (!layer.attached || !attached || size.isEmpty) {
      _update(null);
      return;
    }
    final container = layer as ContainerLayer;
    for (
      ContainerLayer? current = container;
      current != null;
      current = current.parent
    ) {
      _layers.add(current);
    }
    _transform.setIdentity();
    var clip = Offset.zero & view.physicalSize;
    for (var index = _layers.length - 1; index >= 0; index--) {
      final ancestor = _layers[index];
      if (ancestor is OpacityLayer && ancestor.alpha == 0) {
        _update(null);
        return;
      }
      if (ancestor.describeClipBounds() case final rect?) {
        clip = clip.intersect(MatrixUtils.transformRect(_transform, rect));
      }
      // A transparent repaint boundary has no picture child. Its OffsetLayer
      // still positions the native surface, including letterbox offsets.
      if (index == 0) {
        final offset = (container as OffsetLayer).offset;
        _transform.translateByDouble(offset.dx, offset.dy, 0, 1);
      } else {
        ancestor.applyTransform(_layers[index - 1], _transform);
      }
    }
    final frame = MatrixUtils.transformRect(_transform, Offset.zero & size);
    clip = clip.intersect(frame);
    if (!frame.isFinite || !clip.isFinite || clip.isEmpty) {
      _update(null);
      return;
    }
    _update([
      frame.left.round(),
      frame.top.round(),
      frame.right.round(),
      frame.bottom.round(),
      clip.left.round(),
      clip.top.round(),
      clip.right.round(),
      clip.bottom.round(),
    ]);
  }

  void _update(List<int>? next) {
    if (next == null) {
      if (visible[id] != this) return;
      visible.remove(id);
    } else {
      if (visible[id] == this && listEquals(bounds, next)) return;
      visible[id] = this;
    }
    bounds = next;
    if (!_pending.add(id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending.remove(id);
      TvMedia3._sessions[id]?._syncUnderlay(visible[id]?.bounds);
    });
  }

  @override
  void dispose() {
    _removeCallback?.call();
    _update(null);
    super.dispose();
  }
}
