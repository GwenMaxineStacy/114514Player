import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvPlaybackInfo extends StatefulWidget {
  const TvPlaybackInfo({super.key, required this.player, this.controller});

  final TvMedia3 player;
  final PlPlayerController? controller;

  @override
  State<TvPlaybackInfo> createState() => _TvPlaybackInfoState();
}

class _TvPlaybackInfoState extends State<TvPlaybackInfo> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .select || key == .enter || key == .gameButtonA) {
      if (event is KeyDownEvent) Navigator.pop(context);
      return .handled;
    }
    if (key != .arrowDown && key != .arrowUp) return .ignored;
    if (event is! KeyUpEvent && _scroll.hasClients) {
      final position = _scroll.position;
      final target = position.pixels + (key == .arrowDown ? 96 : -96);
      _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = widget.player;
    final controller = widget.controller;
    final source = controller == null
        ? null
        : controller.isFileSource
        ? trUi('本地文件', 'Local file')
        : VideoUtils.isDirectCdn(controller.dataSource.videoSource)
        ? trUi('普通 CDN', 'Standard CDN')
        : trUi('其他或未知', 'Other or unknown');
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
      child: SizedBox(
        width: 608,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    trUi('播放信息', 'Playback info'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  Text(
                    ['Media3', ?source].join('  ·  '),
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                ],
              ),
              const Divider(height: 24),
              Flexible(
                child: Focus(
                  autofocus: true,
                  onKeyEvent: _onKey,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StreamBuilder<Duration>(
                          stream: player.statsUpdates,
                          builder: (_, _) => _metrics(player, theme),
                        ),
                        if (controller != null) ...[
                          const Divider(height: 24),
                          Text(
                            trUi('最近采样', 'Recent samples'),
                            style: theme.textTheme.titleMedium,
                          ),
                          for (final line in [
                            ...controller.tvSamples.reversed,
                            ...controller.tvPlaybackLog.reversed,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                line,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                trUi('上下翻阅，确定或返回关闭', 'Up/Down to scroll · OK or Back to close'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metrics(TvMedia3 player, ThemeData theme) {
    final state = player.state;
    final rate = player.audioSampleRate;
    final buffer = (state.buffer - state.position).inMilliseconds;
    final values = <String, String>{
      if (!player.audioOnly) ...{
        trUi('视频源', 'Video source'): [
          if (state.width > 0) '${state.width} × ${state.height}',
          if (player.frameRate case final fps?) '${fps.toStringAsFixed(2)} fps',
          ?player.videoFormat,
        ].join('   '),
        trUi('解码器', 'Decoder'): player.videoDecoder ?? '—',
        if (player.cdnStats?.trim() case final stats? when stats.isNotEmpty)
          trUi('多 CDN', 'Multi-CDN'): stats,
        trUi('输出帧数', 'Frames'): trUi(
          '${player.frames ?? '—'}     丢帧 ${player.droppedFrames ?? '—'}'
              '     跳过 ${player.skippedFrames ?? '—'}',
          '${player.frames ?? '—'}     Dropped ${player.droppedFrames ?? '—'}'
              '     Skipped ${player.skippedFrames ?? '—'}',
        ),
      },
      trUi('音频', 'Audio'): [
        player.audioFormat ?? '—',
        if (rate != null && rate > 0) '$rate Hz',
      ].join('   '),
      trUi('播放器输出', 'Audio output'):
          player.audioOutput ?? trUi('检测中', 'Detecting'),
      trUi('已缓冲', 'Buffered'): trUi(
        '${(buffer < 0 ? 0.0 : buffer / 1000).toStringAsFixed(1)} 秒',
        '${(buffer < 0 ? 0.0 : buffer / 1000).toStringAsFixed(1)} s',
      ),
    };
    return Column(
      children: [
        for (final entry in values.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 104,
                  child: Text(
                    entry.key,
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                Expanded(child: Text(entry.value)),
              ],
            ),
          ),
      ],
    );
  }
}
