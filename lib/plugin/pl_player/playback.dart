import 'dart:async';
import 'dart:ui' as ui;

abstract interface class Playback {
  PlaybackState get state;
  PlaybackEvents get stream;
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<ui.Image?> screenshot();
  Future<void> dispose();
}

class PlaybackState {
  PlaybackState({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.playing = false,
  });
  Duration position;
  Duration duration;
  Duration buffer = Duration.zero;
  bool playing;
  bool completed = false;
  bool buffering = false;
  double rate = 1;
  int width = 0;
  int height = 0;
}

class PlaybackEvents {
  const PlaybackEvents({
    required this.size,
    required this.position,
    required this.duration,
    required this.buffer,
    required this.playing,
    required this.completed,
    required this.buffering,
    required this.error,
  });
  final Stream<Duration> position, duration, buffer;
  final Stream<bool> playing, completed, buffering;
  final Stream<String> error;
  final Stream<(int, int)> size;
}

class PlaybackPublisher {
  final state = PlaybackState();
  final release = <Future<void> Function()>[];
  final sizeController = StreamController<(int, int)>.broadcast();
  final positionController = StreamController<Duration>.broadcast();
  final durationController = StreamController<Duration>.broadcast();
  final bufferController = StreamController<Duration>.broadcast();
  final playingController = StreamController<bool>.broadcast();
  final completedController = StreamController<bool>.broadcast();
  final bufferingController = StreamController<bool>.broadcast();
  final errorController = StreamController<String>.broadcast();
  late final stream = PlaybackEvents(
    size: sizeController.stream.distinct(),
    position: positionController.stream.distinct(),
    duration: durationController.stream.distinct(),
    buffer: bufferController.stream.distinct(),
    playing: playingController.stream.distinct(),
    completed: completedController.stream.distinct(),
    buffering: bufferingController.stream.distinct(),
    error: errorController.stream,
  );
  Future<void> dispose() async {
    await Future.wait([
      sizeController.close(),
      positionController.close(),
      durationController.close(),
      bufferController.close(),
      playingController.close(),
      completedController.close(),
      bufferingController.close(),
      errorController.close(),
      for (final callback in release) callback(),
    ]);
  }
}
