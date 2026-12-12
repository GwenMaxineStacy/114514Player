import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

class TvVolumeDialog extends StatefulWidget {
  const TvVolumeDialog({super.key, required this.value, required this.max});

  final double value;
  final double max;

  @override
  State<TvVolumeDialog> createState() => _TvVolumeDialogState();
}

class _TvVolumeDialogState extends State<TvVolumeDialog> {
  late double _volume = widget.value.clamp(0.0, widget.max);

  void _save() => Navigator.pop(context, _volume);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('整体音量'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _volume == 0 ? '静音' : '${_volume.toStringAsFixed(0)}%',
            style: TextTheme.of(context).headlineMedium,
          ),
          CallbackShortcuts(
            bindings: {
              for (final key in const [
                LogicalKeyboardKey.select,
                LogicalKeyboardKey.enter,
                LogicalKeyboardKey.numpadEnter,
                LogicalKeyboardKey.gameButtonA,
              ])
                SingleActivator(key, includeRepeats: false): _save,
            },
            child: Slider(
              autofocus: true,
              value: _volume,
              max: widget.max,
              divisions: widget.max ~/ 5,
              semanticFormatterCallback: (value) => '${value.round()}%',
              onChanged: (value) =>
                  setState(() => _volume = value.roundToDouble()),
            ),
          ),
          const Text('左右调节，确认保存，返回取消'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: const Text('取消'),
        ),
        TextButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

class TvNormalizationDialog extends StatelessWidget {
  const TvNormalizationDialog({super.key, required this.value});

  final String value;

  static const _modes = {
    '0': '关闭',
    '1': '自动均衡',
    '2': '按视频响度信息均衡',
  };

  static String label(String value) => _modes[value] ?? '自定义';

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: const Text('响度均衡'),
      children: [
        for (final mode in {..._modes.keys, value})
          ListTile(
            autofocus: mode == value,
            selected: mode == value,
            title: Text(label(mode)),
            trailing: mode == value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    );
  }
}
