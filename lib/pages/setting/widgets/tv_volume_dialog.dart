import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

class TvVolumeDialog extends StatefulWidget {
  const TvVolumeDialog({super.key, required this.value, required this.max})
    : multichannel = false;

  TvVolumeDialog.multichannel(int db, {super.key})
    : value = db.toDouble(),
      max = 24,
      multichannel = true;

  final bool multichannel;
  final double value;
  final double max;

  static String dbLabel(int db) => '${db > 0 ? '+' : ''}$db dB';

  @override
  State<TvVolumeDialog> createState() => _TvVolumeDialogState();
}

class _TvVolumeDialogState extends State<TvVolumeDialog> {
  double get _min => widget.multichannel ? -6.0 : 0.0;
  late double _volume = widget.value.clamp(_min, widget.max);

  void _save() {
    if (widget.multichannel) {
      Navigator.pop(context, _volume.round());
    } else {
      Navigator.pop(context, _volume);
    }
  }

  String _label(double value) {
    if (widget.multichannel) return TvVolumeDialog.dbLabel(value.round());
    return value == 0 ? '静音' : '${value.round()}%';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.multichannel ? '多声道补偿' : '整体音量'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _label(_volume),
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
              min: _min,
              max: widget.max,
              divisions: widget.multichannel ? (widget.max - _min).round() : widget.max ~/ 5,
              semanticFormatterCallback: _label,
              onChanged: (value) =>
                  setState(() => _volume = value.roundToDouble()),
            ),
          ),
          if (widget.multichannel)
            const Text('仅多声道 PCM 自动均衡时生效。所有声道等比例调整，手动补偿最高 +24 dB，仅在溢出时限制峰值。'),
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
            subtitle: mode == '1'
                ? const Text('优先按整片响度调整。缺少数据时采样 10 秒有效声音后锁定，直通时由功放控制')
                : null,
            trailing: mode == value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    );
  }
}
