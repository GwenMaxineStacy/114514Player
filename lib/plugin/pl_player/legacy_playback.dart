import 'dart:ui' as ui;

import 'package:PiliPlus/plugin/pl_player/playback.dart';
import 'package:media_kit/media_kit.dart';

// The original backend replaces its state object on open. Read it on demand.
class LegacyPlayback implements Playback {
  LegacyPlayback(this.native);
  final NativePlayer native;
  @override
  PlaybackState get state {
    final current = native.state;
    return PlaybackState(
        position: current.position,
        duration: current.duration,
        playing: current.playing,
      )
      ..buffer = current.buffer
      ..buffering = current.buffering
      ..completed = current.completed
      ..rate = current.rate
      ..width = current.width
      ..height = current.height;
  }

  @override
  late final stream = PlaybackEvents(
    size: native.stream.size,
    position: native.stream.position,
    duration: native.stream.duration,
    buffer: native.stream.buffer,
    playing: native.stream.playing,
    completed: native.stream.completed,
    buffering: native.stream.buffering,
    error: native.stream.error,
  );
  @override
  Future<void> play() => native.play();
  @override
  Future<void> pause() => native.pause();
  @override
  Future<void> seek(Duration position) => native.seek(position);
  @override
  Future<void> setRate(double rate) => native.setRate(rate);
  @override
  Future<void> setVolume(double volume) => native.setVolume(volume);
  @override
  Future<ui.Image?> screenshot() => native.screenshot();
  @override
  Future<void> dispose() => native.dispose();
}
