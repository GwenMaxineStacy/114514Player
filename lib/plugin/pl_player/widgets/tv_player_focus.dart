import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart' show Obx;

class _PlayerSurface extends TvPlaybackSurface {
  const _PlayerSurface({required super.onKeyEvent, required super.child});

  @override
  bool get skipTraversal => true;
}

class TvPlayerFocus extends StatefulWidget {
  const TvPlayerFocus({
    super.key,
    required this.controller,
    required this.child,
    this.startPlayback,
    this.openSegments,
    this.canPop = true,
    this.externalBack = false,
  });

  final PlPlayerController controller;
  final Widget child;
  final VoidCallback? startPlayback;
  final VoidCallback? openSegments;
  final bool canPop;
  final bool externalBack;

  @override
  State<TvPlayerFocus> createState() => _TvPlayerFocusState();
}

class _TvPlayerFocusState extends State<TvPlayerFocus> {
  PlPlayerController get controller => widget.controller;
  Timer? _previewTimer;
  Duration _previewTarget = Duration.zero;
  Timer? _holdTimer;
  LogicalKeyboardKey? _heldKey;
  Future<void>? _speedChange;
  ({LogicalKeyboardKey key, bool hidden})? _heldArrow;
  Timer? _arrowTimer;
  Duration? _arrowTarget;
  Duration? _repeatPosition;
  FocusNode? _surface;

  bool get _previewing => _previewTimer != null && controller.isSeeking.value;

  void _watchSurface(FocusNode node) {
    if (_surface == node) return;
    _surface?.removeListener(_focusChanged);
    _surface = node..addListener(_focusChanged);
  }

  void _focusChanged() {
    if (_surface?.hasPrimaryFocus != true) _reset(controller);
  }

  void _reset(PlPlayerController owner) {
    _surface?.removeListener(_focusChanged);
    _surface = null;
    _cancelArrow();
    _repeatPosition = null;
    _releaseOk(owner);
    _endPreview(owner);
  }

  @override
  void didUpdateWidget(TvPlayerFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != controller ||
        (oldWidget.startPlayback == null && widget.startPlayback != null)) {
      _reset(oldWidget.controller);
    }
  }

  @override
  void dispose() {
    _reset(controller);
    super.dispose();
  }

  void _showPreview(Duration target) {
    // Keep the seek precise even though the label shows whole seconds.
    _previewTarget = target;
    controller.seekPosition.value = target.inSeconds;
    controller.isSeeking.value = true;
    controller.controls = true;
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(seconds: 4), () {
      _endPreview(controller);
    });
  }

  void _endPreview(PlPlayerController owner, {bool commit = false}) {
    if (_previewTimer == null) return;
    _cancelArrow();
    _previewTimer?.cancel();
    _previewTimer = null;
    if (!owner.isSeeking.value) return;
    owner.isSeeking.value = false;
    owner.controls = false;
    final player = owner.videoPlayerController;
    if (commit && player != null && !owner.isLive) {
      owner.seekTo(_previewTarget.clamp(Duration.zero, player.state.duration));
    }
  }

  bool get _barHidden =>
      !controller.showControls.value && !controller.isSeeking.value;

  void _cancelArrow() {
    _arrowTimer?.cancel();
    _arrowTimer = null;
    _arrowTarget = null;
    _heldArrow = null;
  }

  Duration _stepTarget(Duration position, Duration duration, bool forward) {
    final step = controller.fastForBackwardDuration;
    return (forward ? position + step : position - step).clamp(
      Duration.zero,
      duration,
    );
  }

  void _repeatArrow() {
    final held = _heldArrow;
    final player = controller.videoPlayerController;
    if (held == null ||
        !_barHidden ||
        player == null ||
        controller.isLive ||
        widget.startPlayback != null) {
      _cancelArrow();
      return;
    }
    // A position update can arrive later than the next repeat.
    final position = _arrowTarget ?? player.state.position;
    final target = _stepTarget(
      position,
      player.state.duration,
      held.key == .arrowRight,
    );
    if (target == position) {
      _cancelArrow();
      return;
    }
    _arrowTarget = target;
    _arrowTimer = Timer(const Duration(milliseconds: 300), _repeatArrow);
    controller.seekTo(target);
  }

  bool _shouldStepArrow(KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent && !event.synthesized) {
      _cancelArrow();
      _heldArrow = (key: key, hidden: _barHidden);
      if (_barHidden) _arrowTimer = Timer(kLongPressTimeout, _repeatArrow);
    }
    final held = _heldArrow;
    if (held == null || held.key != key) return false;
    final released = event is KeyUpEvent;
    if (event.synthesized || held.hidden != _barHidden) {
      _cancelArrow();
      return false;
    }
    if (!released) return !held.hidden;
    final tap = held.hidden && _arrowTarget == null;
    _cancelArrow();
    return tap;
  }

  void _step(KeyEvent event, {required bool forward}) {
    final key = event.logicalKey;
    final arrow = key == .arrowLeft || key == .arrowRight;
    if (!arrow && event is KeyUpEvent) {
      _repeatPosition = null;
      return;
    }
    final player = controller.videoPlayerController;
    if (player == null || controller.isLive || widget.startPlayback != null) {
      _cancelArrow();
      return;
    }
    if (arrow && !_shouldStepArrow(event)) return;
    var position = player.state.position;
    if (_previewing) {
      position = _previewTarget;
    } else if (!arrow && event is KeyRepeatEvent) {
      position = _repeatPosition ?? position;
    }
    final target = _stepTarget(position, player.state.duration, forward);
    if (_previewing || (arrow && !_barHidden)) {
      _showPreview(target);
    } else {
      if (!arrow) _repeatPosition = target;
      controller.seekTo(target);
    }
  }

  void _releaseOk(PlPlayerController owner) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _heldKey = null;
    final change = _speedChange;
    _speedChange = null;
    change?.whenComplete(() => owner.setLongPressStatus(false));
  }

  void _handleOk(KeyEvent event) {
    if (event is KeyDownEvent && !event.synthesized && _heldKey == null) {
      _heldKey = event.logicalKey;
      if (!controller.isLive && _barHidden) {
        _holdTimer = Timer(kLongPressTimeout, () {
          if (_barHidden &&
              controller.videoPlayerController?.state.playing == true) {
            _speedChange = controller.setLongPressStatus(true);
          }
        });
      }
    } else if (event is KeyUpEvent && event.logicalKey == _heldKey) {
      final toggle = !event.synthesized && _speedChange == null;
      _releaseOk(controller);
      if (toggle && controller.videoPlayerController != null) {
        controller.onDoubleTapCenter();
      }
    }
  }

  bool _hasControls(FocusNode node) =>
      controller.showControls.value || (node.hasFocus && !node.hasPrimaryFocus);

  void _closeControls(FocusNode node) {
    node.requestFocus();
    controller.controls = false;
  }

  void _focusBar(FocusNode node, {required bool top}) {
    final buttons = node.traversalDescendants;
    for (final button in buttons) {
      final bar = button.context?.findAncestorWidgetOfExactType<AppBarAni>();
      if (bar?.isTop == top) {
        controller.controls = true;
        button.requestFocus();
        return;
      }
    }
    if (widget.startPlayback == null) controller.controls = true;
    buttons.firstOrNull?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .goBack || key == .browserBack || key == .escape) {
      if (_previewing) {
        if (event is KeyDownEvent) _endPreview(controller);
        return .handled;
      }
      if (widget.externalBack || !_hasControls(node)) return .ignored;
      if (event is KeyDownEvent) _closeControls(node);
      return .handled;
    }
    final activate =
        key == .select || key == .enter || key == .numpadEnter || key == .space;
    if (activate && event is KeyRepeatEvent) return .handled;
    if (!node.hasPrimaryFocus) {
      if (widget.startPlayback == null &&
          (event is KeyDownEvent || event is KeyRepeatEvent) &&
          (key == .arrowUp ||
              key == .arrowDown ||
              key == .arrowLeft ||
              key == .arrowRight)) {
        controller.controls = true;
      }
      return .ignored;
    }
    _watchSurface(node);
    if (key == .arrowUp || key == .arrowDown) {
      if (event is! KeyDownEvent) return .handled;
      _cancelArrow();
      _releaseOk(controller);
      if (controller.isLive || widget.startPlayback != null) {
        _focusBar(node, top: key == .arrowUp);
      } else if (key == .arrowUp) {
        if (_previewing) {
          _endPreview(controller);
        } else {
          widget.openSegments?.call();
        }
      } else if (controller.videoPlayerController case final player?) {
        _showPreview(
          _previewing
              ? _previewTarget
              : player.state.position.clamp(
                  Duration.zero,
                  player.state.duration,
                ),
        );
      }
      return .handled;
    }
    final forward = key == .arrowRight || key == .mediaFastForward;
    final backward = key == .arrowLeft || key == .mediaRewind;
    if (forward || backward) {
      _step(event, forward: forward);
      return .handled;
    }
    final toggle = key == .mediaPlayPause;
    if (!activate && !toggle && key != .mediaPlay && key != .mediaPause) {
      return .ignored;
    }
    if (_previewing) {
      if (activate && event is KeyDownEvent) {
        _endPreview(controller, commit: true);
      }
      return .handled;
    }
    if (widget.startPlayback case final start?) {
      if (event is KeyDownEvent && key != .mediaPause) start();
      return .handled;
    }
    if (activate) {
      _handleOk(event);
      return .handled;
    }
    final player = controller.videoPlayerController;
    if (player == null || event is! KeyDownEvent) return .handled;
    if (toggle || (key == .mediaPlay && !player.state.playing)) {
      controller.onDoubleTapCenter();
    } else if (key == .mediaPause && player.state.playing) {
      controller.pause();
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.externalBack) {
      return _PlayerSurface(onKeyEvent: _onKey, child: widget.child);
    }
    return _PlayerSurface(
      onKeyEvent: _onKey,
      child: Builder(
        builder: (context) {
          final surface = Focus.of(context);
          return Obx(() {
            final closeControls = _hasControls(surface);
            return PopScope<Object?>(
              canPop: widget.canPop && !closeControls,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop && _previewing) {
                  _endPreview(controller);
                  return;
                }
                if (!didPop && closeControls) {
                  _closeControls(surface);
                  return;
                }
                controller.onPopInvokedWithResult(didPop, result);
              },
              child: widget.child,
            );
          });
        },
      ),
    );
  }
}
