import 'package:PiliPlus/utils/app_language.dart';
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
    return value == 0 ? trUi('静音', 'Muted') : '${value.round()}%';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.multichannel
            ? trUi('多声道补偿', 'Multichannel gain')
            : trUi('整体音量', 'Master volume'),
      ),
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
              divisions: widget.multichannel
                  ? (widget.max - _min).round()
                  : widget.max ~/ 5,
              semanticFormatterCallback: _label,
              onChanged: (value) =>
                  setState(() => _volume = value.roundToDouble()),
            ),
          ),
          if (widget.multichannel)
            Text(
              trUi(
                '仅多声道 PCM 自动均衡时生效。所有声道等比例调整，手动补偿最高 +24 dB，仅在溢出时限制峰值。',
                'For auto leveling on multichannel PCM only. Adds up to +24 dB equally to all channels. Only peaks that would clip are limited.',
              ),
            ),
          Text(
            trUi(
              '左右调节，确认保存，返回取消',
              'Left/right to adjust · OK to save · Back to cancel',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: Text(trUi('取消', 'Cancel')),
        ),
        TextButton(onPressed: _save, child: Text(trUi('保存', 'Save'))),
      ],
    );
  }
}

class TvNormalizationDialog extends StatelessWidget {
  const TvNormalizationDialog({super.key, required this.value});

  final String value;

  static Map<String, String> get _modes => {
    '0': trUi('关闭', 'Off'),
    '1': trUi('自动均衡', 'Auto'),
    '2': trUi('按视频响度信息均衡', 'Use video loudness metadata'),
  };

  static String label(String value) => _modes[value] ?? trUi('自定义', 'Custom');

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: Text(trUi('响度均衡', 'Loudness normalization')),
      children: [
        for (final mode in {..._modes.keys, value})
          ListTile(
            autofocus: mode == value,
            selected: mode == value,
            title: Text(label(mode)),
            subtitle: mode == '1'
                ? Text(
                    trUi(
                      '优先按整片响度调整。缺少数据时采样 10 秒有效声音后锁定，直通时由功放控制',
                      'Uses overall loudness or sets gain after 10 seconds of active audio. Your receiver controls passthrough audio.',
                    ),
                  )
                : null,
            trailing: mode == value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    );
  }
}
