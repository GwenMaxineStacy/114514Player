import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/danmaku/tv_danmaku.dart';
import 'package:PiliPlus/pages/danmaku/tv_danmaku_screen.dart';
import 'package:PiliPlus/pages/danmaku/tv_smart_mask.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 传入播放器控制器，监听播放进度，加载对应弹幕
class PlDanmaku extends StatefulWidget {
  final int cid;
  final PlPlayerController playerController;
  final bool isPipMode;
  final bool isFullScreen;
  final bool isFileSource;
  final Size size;

  const PlDanmaku({
    super.key,
    required this.cid,
    required this.playerController,
    this.isPipMode = false,
    required this.isFullScreen,
    required this.isFileSource,
    required this.size,
  });

  @override
  State<PlDanmaku> createState() => _PlDanmakuState();

  bool get notFullscreen => !isFullScreen || isPipMode;
}

class _PlDanmakuState extends State<PlDanmaku> {
  PlPlayerController get playerController => widget.playerController;

  late final PlDanmakuController _plDanmakuController;
  DanmakuController<DanmakuExtra>? _controller;
  final _tvBudget = isTelevision ? TvDanmakuBudget() : null;
  final _timeline = TvDanmakuTimeline();
  AppLifecycleListener? _lifecycle;
  bool _foreground = true;
  int latestAddedPosition = -1;

  @override
  void initState() {
    super.initState();
    _plDanmakuController = PlDanmakuController(
      widget.cid,
      playerController,
      widget.isFileSource,
    );
    if (playerController.enableShowDanmaku.value) {
      if (widget.isFileSource) {
        _plDanmakuController.initFileDmIfNeeded();
      } else {
        _plDanmakuController.queryDanmaku(
          DmUtils.calcSegment(playerController.positionInMilliseconds),
        );
      }
    }
    playerController
      ..addStatusLister(playerListener)
      ..addPositionListener(videoPositionListen);
    if (_tvBudget != null) {
      _foreground =
          (WidgetsBinding.instance.lifecycleState ??
              AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;
      _lifecycle = AppLifecycleListener(
        onStateChange: (state) {
          final foreground = state == AppLifecycleState.resumed;
          if (foreground != _foreground) {
            if (!foreground && !widget.isPipMode) {
              _controller?.clear();
              _timeline.reset();
              _tvBudget.resetSample();
            }
            setState(() => _foreground = foreground);
          }
        },
      );
    }
  }

  @override
  void didUpdateWidget(PlDanmaku oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_tvBudget == null &&
        oldWidget.notFullscreen != widget.notFullscreen &&
        !DanmakuOptions.sameFontScale) {
      _controller?.updateOption(
        DanmakuOptions.get(
          notFullscreen: widget.notFullscreen,
          speed: playerController.playbackSpeed,
        ),
      );
    }
  }

  // 播放器状态监听
  void playerListener(PlayerStatus status) {
    if (_controller case final controller?) {
      if (status.isPlaying) {
        controller.resume();
      } else {
        controller.pause();
        _tvBudget?.resetSample();
        if (_tvBudget != null && status.isCompleted) {
          controller.clear();
          _timeline.reset();
        }
      }
    }
  }

  bool get _showing =>
      playerController.enableShowDanmaku.value &&
      (playerController.showDanmaku || widget.isPipMode);

  int _activeCount(DanmakuController<DanmakuExtra> controller) {
    int count =
        controller.staticDanmaku.nonNulls.length +
        controller.specialDanmaku.length;
    for (final track in controller.scrollDanmaku) {
      count += track.length;
    }
    return count;
  }

  @pragma('vm:notify-debugger-on-exception')
  void videoPositionListen(Duration position) {
    final controller = _controller;
    if (controller == null ||
        !_showing ||
        (_tvBudget != null && playerController.danmakuOpacity.value == 0)) {
      _timeline.reset();
      return;
    }
    if (!playerController.playerStatus.isPlaying) return;

    final manual = DanmakuOptions.danmakuWeight;
    final blockColorful = DanmakuOptions.blockColorful;
    if (_tvBudget case final budget?) {
      if (playerController.isSeeking.value ||
          !controller.running ||
          !identical(playerController.danmakuController, controller)) {
        _timeline.reset();
        return;
      }
      final active = _activeCount(controller);
      budget.updateActivity(active, position.inMilliseconds);
      final buckets = _timeline.advance(
        position.inMilliseconds,
        speed: playerController.playbackSpeed,
        ready: _plDanmakuController.isBucketReady,
      );
      final candidates = buckets.expand<DanmakuElem>(
        (progress) =>
            _plDanmakuController.getCurrentDanmaku(progress) ?? const [],
      );
      budget.dispatch(
        candidates.where(
          (item) => !controller.option.hideWhat(DmUtils.getPosition(item.mode)),
        ),
        manual: manual,
        active: active,
        add: (item) => _addItem(controller, item, blockColorful),
      );
    } else {
      final currentPosition = position.inMilliseconds ~/ 100 * 100;
      if (currentPosition == latestAddedPosition) return;
      latestAddedPosition = currentPosition;
      if (!_plDanmakuController.isBucketReady(currentPosition)) return;
      final current = _plDanmakuController.getCurrentDanmaku(currentPosition);
      if (current == null) return;
      for (final item in current) {
        if (item.weight >= manual) _addItem(controller, item, blockColorful);
      }
    }
  }

  bool _addItem(
    DanmakuController<DanmakuExtra> controller,
    DanmakuElem e,
    bool blockColorful,
  ) {
    if (e.mode == 7) {
      try {
        return controller.addDanmaku(
          SpecialDanmakuContentItem.fromList(
            DmUtils.decimalToColor(e.color),
            e.fontsize.toDouble(),
            jsonDecode(e.content.replaceAll('\n', '\\n')),
            extra: VideoDanmaku(
              id: e.id.toInt(),
              mid: e.midHash,
              like: e.likeCount.toInt(),
            ),
          ),
        );
      } catch (_) {
        return false;
      }
    }
    return controller.addDanmaku(
      DanmakuContentItem(
        e.content,
        color: blockColorful ? Colors.white : DmUtils.decimalToColor(e.color),
        type: DmUtils.getPosition(e.mode),
        isColorful:
            playerController.showVipDanmaku &&
            e.colorful == DmColorfulType.VipGradualColor,
        count: e.count > 1 ? e.count : null,
        selfSend: e.isSelf,
        extra: VideoDanmaku(
          id: e.id.toInt(),
          mid: e.midHash,
          like: e.likeCount.toInt(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    if (_tvBudget != null) {
      _lifecycle?.dispose();
      if (identical(playerController.danmakuController, _controller)) {
        playerController.danmakuController = null;
      }
    }
    playerController
      ..removePositionListener(videoPositionListen)
      ..removeStatusLister(playerListener);
    _plDanmakuController.dispose();
    _controller = null;
    super.dispose();
  }

  void _onCreated(DanmakuController<DanmakuExtra> controller) {
    playerController.danmakuController = _controller = controller;
    if (_tvBudget != null) playerListener(playerController.playerStatus);
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        _tvBudget != null &&
        (_foreground || widget.isPipMode) &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isActiveOf(context) != false;
    final covered =
        _tvBudget != null && ModalRoute.isCurrentOf(context) == false;
    final option = DanmakuOptions.get(
      notFullscreen: widget.notFullscreen,
      speed: playerController.playbackSpeed,
    );
    return Obx(() {
      final opacity = playerController.enableShowDanmaku.value
          ? playerController.danmakuOpacity.value
          : 0.0;
      if (_tvBudget case final budget?) {
        final blocked =
            covered ||
            playerController.isBuffering.value ||
            playerController.isSeeking.value;
        final screen = Opacity(
          opacity: visible ? opacity : 0,
          child: LayoutBuilder(
            builder: (context, constraints) => TvDanmakuScreen(
              createdController: _onCreated,
              budget: budget,
              manualWeight: () => DanmakuOptions.danmakuWeight,
              onReport: playerController.logTvPlayback,
              option: option,
              size: constraints.biggest,
              visible: visible && opacity > 0,
              blocked: blocked,
            ),
          ),
        );
        final native = playerController.nativeVideo.value;
        if (native == null || widget.isFileSource) return screen;
        final mask = playerController.tvMask.value;
        final url =
            visible &&
                opacity > 0 &&
                Pref.tvSmartMask &&
                mask?.cid == widget.cid
            ? mask?.url
            : null;
        return ValueListenableBuilder(
          valueListenable: native.output,
          child: screen,
          builder: (context, output, child) => TvSmartMask(
            player: playerController,
            url: url,
            aspect:
                output.$1 ??
                (playerController.width ?? 16) / (playerController.height ?? 9),
            child: child!,
          ),
        );
      }
      return AnimatedOpacity(
        opacity: opacity,
        duration: const Duration(milliseconds: 100),
        child: DanmakuScreen<DanmakuExtra>(
          createdController: _onCreated,
          option: option,
          size: widget.size,
        ),
      );
    });
  }
}
