import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

class TvCodecDialog extends StatefulWidget {
  const TvCodecDialog({super.key, required this.value});

  final TvCodecPreferences value;

  static String summary(TvCodecPreferences value) => value.isEmpty
      ? trUi(
          '自动检测 · 同等条件优先 AVC、HEVC、AV1',
          'Auto · Ties favor AVC, then HEVC, then AV1',
        )
      : trUi(
          '已自定义 ${value.length} 个档位 · 其余自动检测',
          'Custom profiles: ${value.length} · Auto for others',
        );

  @override
  State<TvCodecDialog> createState() => _TvCodecDialogState();
}

class _TvCodecDialogState extends State<TvCodecDialog> {
  static const _choices = [null, ...tvCodecOrder];
  late final _values = {...widget.value};
  late final _output = TvMedia3.hdrSupport(const []);
  TvResolution _tier = .uhd4k;
  TvDynamicRange _range = .sdr;

  void _save() => Navigator.pop(context, <String, String>{
    for (final entry in _values.entries)
      tvProfileKey(entry.key): entry.value.name,
  });

  void _change(TvCodecProfile profile, int step) {
    final index = _choices.indexOf(_values[profile]);
    final next = _choices[(index + step) % _choices.length];
    if (next == null) {
      _values.remove(profile);
    } else {
      _values[profile] = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      child: SizedBox(
        width: 568,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    trUi('分辨率与编码', 'Resolution and codec'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  FutureBuilder(
                    future: _output,
                    builder: (context, snapshot) {
                      final support = snapshot.data;
                      final modes = [
                        'SDR',
                        if (support?.hdr == true) 'HDR10',
                        if (support?.dolbyVision == true)
                          trUi('杜比视界', 'Dolby Vision'),
                      ];
                      return Text(
                        support == null
                            ? trUi('检测显示设备…', 'Checking display…')
                            : trUi(
                                '当前输出可用  ${modes.join(' · ')}',
                                'Output  ${modes.join(' · ')}',
                              ),
                        style: theme.textTheme.bodySmall,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _row(trUi('分辨率', 'Resolution'), _tier.label, (step) {
                const tiers = TvResolution.values;
                _tier = tiers[(_tier.index + step) % tiers.length];
              }, autofocus: true),
              _row(
                trUi('动态范围', 'Dynamic range'),
                _range == TvDynamicRange.vision
                    ? trUi(_range.label, 'Dolby Vision')
                    : _range.label,
                (step) {
                  const ranges = TvDynamicRange.values;
                  _range = ranges[(_range.index + step) % ranges.length];
                },
              ),
              const Divider(height: 12),
              _columns(
                Text(trUi('帧率', 'Frame rate')),
                Center(child: Text(trUi('默认编码', 'Default codec'))),
                Text(trUi('硬解参考', 'Hardware'), textAlign: TextAlign.end),
              ),
              const SizedBox(height: 4),
              Flexible(
                child: FutureBuilder(
                  future: TvMedia3.decoderRates(_tier.width, _tier.height),
                  builder: (context, snapshot) {
                    final rates =
                        snapshot.connectionState == ConnectionState.done
                        ? snapshot.data
                        : null;
                    return SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final fps in tvFrameRates) _codecRow(fps, rates),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Text(
                trUi(
                  '上下选项目，左右调整，确定保存，返回取消',
                  'Up/down to select · Left/right to adjust · OK to save · Back to cancel',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _codecRow(int fps, Map<String, double>? rates) {
    final profile = (_tier, fps, _range);
    final available = _range == .vision
        ? const [VideoDecodeFormatType.DVH1]
        : tvCodecOrder;
    final recommendation = rates == null
        ? null
        : available.where((codec) {
            final speed = tvDecoderRate(codec, rates);
            return speed != null && speed > 0 && speed >= fps * 0.9;
          }).firstOrNull;
    return _row(
      fps == 0 ? trUi('其他帧率', 'Other rates') : trUi('$fps 帧', '$fps fps'),
      _values[profile]?.name ?? trUi('自动检测', 'Auto'),
      (step) => _change(profile, step),
      hint: rates == null
          ? '…'
          : fps == 0
          ? trUi('按片源', 'Source')
          : recommendation?.description ?? '—',
    );
  }

  Widget _columns(Widget label, Widget value, Widget hint) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        Expanded(child: label),
        Expanded(child: value),
        Expanded(child: hint),
      ],
    ),
  );

  Widget _row(
    String label,
    String value,
    ValueChanged<int> change, {
    bool autofocus = false,
    String hint = '',
  }) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          includeRepeats: false,
        ): () =>
            setState(() => change(-1)),
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          includeRepeats: false,
        ): () =>
            setState(() => change(1)),
      },
      child: InkWell(
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(8),
        onTap: _save,
        child: SizedBox(
          height: 34,
          child: _columns(
            Text(label),
            Row(
              children: [
                const Icon(Icons.chevron_left, size: 18),
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ColorScheme.of(context).primary),
                  ),
                ),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
            Text(hint, textAlign: TextAlign.end),
          ),
        ),
      ),
    );
  }
}
