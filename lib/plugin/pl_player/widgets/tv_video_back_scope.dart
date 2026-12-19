import 'dart:async';

import 'package:PiliPlus/common/widgets/custom_toast.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:material_ui/material_ui.dart';

class TvVideoBackScope extends StatefulWidget {
  const TvVideoBackScope({
    super.key,
    required this.controller,
    required this.child,
    this.undoSkip,
    this.ended = false,
  });

  // Keep notices above every video layer, including opaque end cards.
  TvVideoBackScope.layers({
    super.key,
    required this.controller,
    required this.ended,
    this.undoSkip,
    required List<Widget> layers,
  }) : child = Stack(alignment: Alignment.centerRight, children: layers);

  final PlPlayerController controller;
  final Widget child;
  final bool ended;
  final bool Function()? undoSkip;

  @override
  State<TvVideoBackScope> createState() => _TvVideoBackScopeState();
}

class _TvVideoBackScopeState extends State<TvVideoBackScope> {
  Timer? _timer;
  Duration? _resume;
  Timer? _exitTimer;

  void _clearExit() {
    _exitTimer?.cancel();
    _exitTimer = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) != true) _clearExit();
  }

  @override
  void initState() {
    super.initState();
    widget.controller.tvResumePosition.addListener(_syncResume);
    _syncResume();
  }

  @override
  void didUpdateWidget(TvVideoBackScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.tvResumePosition.removeListener(_syncResume);
      widget.controller.tvResumePosition.addListener(_syncResume);
      _syncResume();
    }
    if (oldWidget.ended != widget.ended ||
        (!widget.ended && !widget.controller.isFullScreen.value)) {
      _clearExit();
    }
  }

  void _syncResume() {
    _clearExit();
    _timer?.cancel();
    setState(() {
      _resume = widget.controller.tvResumePosition.value;
    });
    if (_resume != null) {
      _timer = Timer(const Duration(seconds: 5), () {
        widget.controller.tvResumePosition.value = null;
      });
    }
  }

  @override
  void dispose() {
    _clearExit();
    _timer?.cancel();
    widget.controller.tvResumePosition.removeListener(_syncResume);
    super.dispose();
  }

  void _onBack(bool didPop, Object? result) {
    final controller = widget.controller;
    if (didPop) {
      controller.onPopInvokedWithResult(true, result);
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    // MiniScaffold uses local history for reply threads and other sheets.
    if (route.willHandlePopInternally) {
      setState(_clearExit);
      _timer?.cancel();
      controller.tvResumePosition.value = null;
      Navigator.of(context).pop();
      return;
    }
    if (widget.ended) {
      _confirmExit();
    } else if (controller.isSeeking.value) {
      setState(_clearExit);
      controller.isSeeking.value = false;
      controller.controls = false;
    } else if (widget.undoSkip?.call() == true) {
      setState(_clearExit);
      return;
    } else if (_resume != null) {
      controller.tvResumePosition.value = null;
      unawaited(controller.seekTo(Duration.zero));
    } else if (!controller.isFullScreen.value) {
      setState(_clearExit);
      unawaited(controller.triggerFullScreen(status: true));
    } else {
      _confirmExit();
    }
  }

  void _confirmExit() {
    if (_exitTimer != null) {
      _clearExit();
      Navigator.of(context).pop();
    } else {
      setState(() {
        _exitTimer = Timer(const Duration(seconds: 2), () {
          setState(_clearExit);
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: _onBack,
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if ((!widget.ended && _resume != null) || _exitTimer != null)
          Positioned(
            left: 16,
            bottom: 58,
            right: 16,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TvNotice(
                  _exitTimer != null
                      ? trUi('再按一次返回键退出视频', 'Press Back again to exit')
                      : trUi(
                          '已续播至 ${DurationUtils.formatDuration(_resume!.inSeconds)} · 按返回键从头播放',
                          'Resumed at ${DurationUtils.formatDuration(_resume!.inSeconds)} · Back to restart',
                        ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
