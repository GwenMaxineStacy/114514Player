import 'dart:async' show Timer;

import 'package:PiliPlus/common/widgets/custom_arc.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/pages/episode_panel/tv_panel_focus.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:material_ui/material_ui.dart';

class ActionItem extends StatelessWidget {
  const ActionItem({
    super.key,
    required this.icon,
    this.selectIcon,
    this.onTap,
    this.onLongPress,
    this.text,
    this.selectStatus = false,
    required this.semanticsLabel,
    this.expand = true,
    this.animation,
    this.onStartTriple,
    this.onCancelTriple,
  }) : assert(!selectStatus || selectIcon != null),
       _isThumbsUp = onStartTriple != null;

  final Icon icon;
  final Icon? selectIcon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? text;
  final bool selectStatus;
  final String semanticsLabel;
  final bool expand;
  final Animation<double>? animation;
  final VoidCallback? onStartTriple;
  final void Function([bool])? onCancelTriple;
  final bool _isThumbsUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    late final primary = !expand && colorScheme.isLight
        ? colorScheme.inversePrimary
        : colorScheme.primary;
    Widget child = Icon(
      selectStatus ? selectIcon!.icon! : icon.icon,
      size: 18,
      color: selectStatus ? primary : icon.color ?? colorScheme.outline,
      semanticLabel: semanticsLabel,
    );

    if (animation != null) {
      child = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: animation!,
            builder: (context, child) =>
                Arc(size: 28, color: primary, progress: -animation!.value),
          ),
          child,
        ],
      );
    } else {
      child = SizedBox.square(dimension: 28, child: child);
    }

    child = Material(
      type: .transparency,
      child: InkWell(
        borderRadius: const .all(.circular(6)),
        onTap: _isThumbsUp ? null : onTap,
        onLongPress: _isThumbsUp ? null : onLongPress,
        onSecondaryTap: PlatformUtils.isMobile || _isThumbsUp
            ? null
            : onLongPress,
        onTapDown: _isThumbsUp ? (_) => onStartTriple!() : null,
        onTapUp: _isThumbsUp ? (_) => onCancelTriple!(true) : null,
        onTapCancel: _isThumbsUp ? onCancelTriple : null,
        child: expand
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [child, _buildText(theme)],
              )
            : child,
      ),
    );
    if (isTelevision) {
      if (_isThumbsUp) {
        child = _TvLikeButton(
          start: onStartTriple!,
          finish: onCancelTriple!,
          animation: animation,
          child: child,
        );
      } else {
        if (onTap != null) {
          child = withTvActivation(ExcludeFocus(child: child), onTap);
        }
        if (onLongPress case final openMenu?) {
          child = child.withPanelMenu(openMenu);
        }
      }
    }
    return expand ? Expanded(child: child) : child;
  }

  Widget _buildText(ThemeData theme) {
    final hasText = text != null;
    final child = Text(
      hasText ? text! : '-',
      key: hasText ? ValueKey(text!) : null,
      style: TextStyle(
        color: selectStatus
            ? theme.colorScheme.primary
            : theme.colorScheme.outline,
        fontSize: theme.textTheme.labelSmall!.fontSize,
      ),
    );
    if (hasText) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: child,
      );
    }
    return child;
  }
}

class _TvLikeButton extends StatefulWidget {
  const _TvLikeButton({
    required this.start,
    required this.finish,
    required this.animation,
    required this.child,
  });

  final VoidCallback start;
  final void Function([bool]) finish;
  final Animation<double>? animation;
  final Widget child;

  @override
  State<_TvLikeButton> createState() => _TvLikeButtonState();
}

class _TvLikeButtonState extends State<_TvLikeButton> {
  Timer? _release;

  void _like() {
    if (_release != null) return;
    widget.start();
    widget.finish(true);
  }

  Future<void> _confirmTriple() async {
    if (_release != null) return;
    final confirmed = await showConfirmDialog(
      context: context,
      title: Text(trUi('一键三连', 'Like, tip and save')),
      content: Text(
        trUi('确认点赞、投币并收藏？', 'Like, send coins and add to favorites?'),
      ),
    );
    if (!mounted || !confirmed) return;
    widget.animation?.addStatusListener(_onStatus);
    _release = Timer(const Duration(seconds: 2), _finish);
    widget.start();
  }

  void _onStatus(AnimationStatus status) {
    if (status == .forward) _release?.cancel();
    if (status == .dismissed) _finish();
  }

  @override
  void didUpdateWidget(_TvLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation && _release != null) {
      _finish(oldWidget);
    }
  }

  void _finish([_TvLikeButton? previous]) {
    if (_release == null) return;
    _release!.cancel();
    _release = null;
    final button = previous ?? widget;
    button.animation?.removeStatusListener(_onStatus);
    button.finish();
  }

  @override
  void dispose() {
    _finish();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return withTvActivation(
      ExcludeFocus(child: widget.child),
      _like,
    ).withPanelMenu(_confirmTriple);
  }
}
