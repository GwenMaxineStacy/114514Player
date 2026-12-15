import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:material_ui/material_ui.dart';

extension TvGestureFocus on GestureDetector {
  Widget withRemoteFocus() => withTvActivation(this, onTap ?? onLongPress);
}

Widget remoteReorderButtons({
  required int index,
  required int count,
  required void Function(int, int) onMove,
  int firstMovable = 0,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    IconButton(
      tooltip: trUi('上移', 'Move up'),
      onPressed: index > firstMovable ? () => onMove(index, index - 1) : null,
      icon: const Icon(Icons.arrow_upward),
    ),
    IconButton(
      tooltip: trUi('下移', 'Move down'),
      onPressed: index >= firstMovable && index + 1 < count
          ? () => onMove(index, index + 1)
          : null,
      icon: const Icon(Icons.arrow_downward),
    ),
  ],
);
