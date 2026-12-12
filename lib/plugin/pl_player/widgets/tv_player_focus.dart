import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart' show Obx;

class _PlayerSurface extends TvPlaybackSurface {
  const _PlayerSurface({required super.onKeyEvent, required super.child});

  @override
  bool get skipTraversal => true;
}

class TvPlayerFocus extends StatelessWidget {
  const TvPlayerFocus({
    super.key,
    required this.controller,
    required this.child,
    this.startPlayback,
    this.canPop = true,
    this.externalBack = false,
  });

  final PlPlayerController controller;
  final Widget child;
  final VoidCallback? startPlayback;
  final bool canPop;
  final bool externalBack;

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
    if (startPlayback == null) controller.controls = true;
    buttons.firstOrNull?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .goBack || key == .browserBack || key == .escape) {
      if (externalBack || !_hasControls(node)) return .ignored;
      if (event is KeyDownEvent) _closeControls(node);
      return .handled;
    }
    final activate =
        key == .select || key == .enter || key == .numpadEnter || key == .space;
    if (activate && event is KeyRepeatEvent) return .handled;
    if (!node.hasPrimaryFocus) {
      if (startPlayback == null &&
          (event is KeyDownEvent || event is KeyRepeatEvent) &&
          (key == .arrowUp ||
              key == .arrowDown ||
              key == .arrowLeft ||
              key == .arrowRight)) {
        controller.controls = true;
      }
      return .ignored;
    }
    if (key == .arrowUp || key == .arrowDown) {
      if (event is KeyDownEvent) _focusBar(node, top: key == .arrowUp);
      return .handled;
    }
    final toggle = activate || key == .mediaPlayPause;
    final forward = key == .arrowRight || key == .mediaFastForward;
    final backward = key == .arrowLeft || key == .mediaRewind;
    final seek = forward || backward;
    if (seek && controller.isLive) return .handled;
    if (!toggle && key != .mediaPlay && key != .mediaPause && !seek) {
      return .ignored;
    }
    if (event is! KeyDownEvent && !(seek && event is KeyRepeatEvent)) {
      return .handled;
    }

    if (startPlayback case final start?) {
      if (toggle || key == .mediaPlay) start();
      return .handled;
    }
    final player = controller.videoPlayerController;
    if (player == null) return .handled;
    controller.controls = true;
    if (seek) {
      final position = player.state.position;
      final step = controller.fastForBackwardDuration;
      final target = forward ? position + step : position - step;
      controller.seekTo(target.clamp(Duration.zero, player.state.duration));
    } else if (toggle || (key == .mediaPlay && !player.state.playing)) {
      controller.onDoubleTapCenter();
    } else if (key == .mediaPause && player.state.playing) {
      controller.pause();
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    if (externalBack) return _PlayerSurface(onKeyEvent: _onKey, child: child);
    return _PlayerSurface(
      onKeyEvent: _onKey,
      child: Builder(
        builder: (context) {
          final surface = Focus.of(context);
          return Obx(() {
            final closeControls = _hasControls(surface);
            return PopScope<Object?>(
              canPop: canPop && !closeControls,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop && closeControls) {
                  _closeControls(surface);
                  return;
                }
                controller.onPopInvokedWithResult(didPop, result);
              },
              child: child,
            );
          });
        },
      ),
    );
  }
}
