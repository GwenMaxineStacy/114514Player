import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:material_ui/material_ui.dart';

class TvVideoBackScope extends StatefulWidget {
  const TvVideoBackScope({
    super.key,
    required this.controller,
    required this.child,
    this.undoSkip,
  });

  final PlPlayerController controller;
  final Widget child;
  final bool Function()? undoSkip;

  @override
  State<TvVideoBackScope> createState() => _TvVideoBackScopeState();
}

class _TvVideoBackScopeState extends State<TvVideoBackScope> {
  Timer? _timer;
  Duration? _resume;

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
  }

  void _syncResume() {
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
      _timer?.cancel();
      controller.tvResumePosition.value = null;
      Navigator.of(context).pop();
      return;
    }
    if (controller.isSeeking.value) {
      controller.isSeeking.value = false;
      controller.controls = false;
    } else if (widget.undoSkip?.call() == true) {
      return;
    } else if (controller.isFullScreen.value) {
      controller.triggerFullScreen(status: false);
    } else {
      Navigator.of(context).pop();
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
        if (_resume != null)
          Positioned(
            left: 16,
            bottom: 58,
            right: 16,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xDD161616),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Text(
                      '已续播至 ${DurationUtils.formatDuration(_resume!.inSeconds)}',
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
