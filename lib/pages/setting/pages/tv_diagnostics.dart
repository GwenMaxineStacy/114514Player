import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

void showTvDiagnostics(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(builder: (_) => const _TvDiagnostics()),
  );
}

class _TvDiagnostics extends StatefulWidget {
  const _TvDiagnostics();

  @override
  State<_TvDiagnostics> createState() => _TvDiagnosticsState();
}

class _TvDiagnosticsState extends State<_TvDiagnostics> {
  static const _channel = MethodChannel('piliplus/tv_diagnostics');
  final _scroll = ScrollController();
  List<_Reading> _rows = const [];
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final data = await _channel.invokeMapMethod<String, String>('inspect');
      if (!mounted) return;
      if (data == null || data.isEmpty) {
        _failed = true;
      } else {
        _rows = _readings(data).toList();
      }
    } on PlatformException {
      _failed = true;
    } on MissingPluginException {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .select || key == .enter || key == .numpadEnter) {
      if (event is KeyDownEvent) _refresh();
      return .handled;
    }
    if (key != .arrowUp && key != .arrowDown) return .ignored;
    if (_scroll.hasClients &&
        (event is KeyDownEvent || event is KeyRepeatEvent)) {
      final position = _scroll.position;
      final step =
          position.viewportDimension * (key == .arrowDown ? .75 : -.75);
      position.jumpTo(
        (position.pixels + step).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Focus(
      autofocus: true,
      descendantsAreFocusable: false,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('设备诊断', 'Device diagnostics')),
          actions: [
            FilledButton.icon(
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
              label: Text(trUi('确定键刷新', 'OK to refresh')),
            ),
            const SizedBox(width: 24),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 4,
                child: _busy ? const LinearProgressIndicator() : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 24,
                ),
                child: Text(
                  _failed
                      ? (_rows.isEmpty
                            ? trUi(
                                '读取失败，按确定键重试',
                                'Read failed. Press OK to retry.',
                              )
                            : trUi(
                                '刷新失败，仍显示上次结果',
                                'Refresh failed. Showing previous results.',
                              ))
                      : trUi('↑ ↓ 滚动', '↑ ↓ Scroll'),
                  style: _failed
                      ? TextStyle(color: theme.colorScheme.error)
                      : null,
                ),
              ),
              Expanded(
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
                    itemCount: _rows.length,
                    itemBuilder: (_, index) {
                      final (label, value) = _rows[index];
                      if (value == null) {
                        return Container(
                          margin: const EdgeInsets.only(top: 12, bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          color: theme.colorScheme.surfaceContainerHigh,
                          child: Text(
                            label,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 2,
                              child: Text(
                                value,
                                style: theme.textTheme.bodyLarge,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef _Reading = (String label, String? value);

String _details(String text) {
  if (isEnglish) return text;
  return text
      .replaceAll('[unverified]', '[未经验证]')
      .replaceAll('channels=', '声道数=')
      .replaceAll('direct=', '直接播放=')
      .replaceAll('bitstream=', '码流直通=')
      .replaceAll('=true', '=是')
      .replaceAll('=false', '=否')
      .replaceAll(RegExp(r'\bunknown\b'), '未知');
}

Iterable<_Reading> _readings(Map<String, String> data) sync* {
  _Reading field(String key, String zh, String en, [String unit = '']) {
    final raw = data[key]?.trim() ?? '';
    final value = switch (raw) {
      '' || 'unknown' => trUi('未知', 'Unknown'),
      'none' => trUi('无', 'None'),
      'unsupported' => trUi('不支持', 'Unsupported'),
      'true' => key == 'process64Bit' ? '64-bit' : trUi('是', 'Yes'),
      'false' => key == 'process64Bit' ? '32-bit' : trUi('否', 'No'),
      _ => switch (key) {
        'audioOutputs' ||
        'audioEncodings' ||
        'audioPassthrough' ||
        'hardwareDecoders' => _details(raw),
        _ => '$raw$unit',
      },
    };
    return (trUi(zh, en), value);
  }

  yield (trUi('设备与系统', 'Device and system'), null);
  yield field('manufacturer', '制造商', 'Manufacturer');
  yield field('model', '型号', 'Model');
  yield field('androidVersion', 'Android 版本', 'Android version');
  yield field('sdkInt', 'API 级别', 'API level');
  yield field('soc', '芯片', 'SoC');
  yield field('abis', '支持的 ABI', 'Supported ABIs');
  yield field('process64Bit', '应用进程位数', 'App process');
  yield (trUi('内存', 'Memory'), null);
  yield field('totalMemoryMiB', '总内存', 'Total memory', ' MiB');
  yield field('availableMemoryMiB', '可用内存', 'Available memory', ' MiB');
  yield field('lowRamDevice', '低内存设备', 'Low RAM device');
  yield (trUi('网络', 'Network'), null);
  yield field('networkTransport', '连接方式', 'Transport');
  yield field('networkValidated', '已验证互联网连接', 'Internet validated');
  yield field('networkMetered', '按流量计费', 'Metered');
  yield field('downstreamKbps', '预估下行带宽', 'Estimated downstream', ' kbps');
  yield field('upstreamKbps', '预估上行带宽', 'Estimated upstream', ' kbps');
  yield (trUi('显示与版权保护', 'Display and DRM'), null);
  yield field('displayMode', '当前模式', 'Current mode');
  yield field('refreshRateHz', '刷新率', 'Refresh rate', ' Hz');
  yield field('hdrTypes', 'HDR 类型', 'HDR types');
  yield field('widevineLevel', 'Widevine 安全级别', 'Widevine security level');
  yield field('displayModes', '支持的模式', 'Supported modes');
  yield (trUi('音频', 'Audio'), null);
  yield field('audioOutputs', '输出与声道数', 'Outputs and channels');
  yield field('audioEncodings', '音频编码', 'Encodings');
  yield field('audioPassthrough', '音频直通', 'Audio passthrough');
  yield (trUi('视频解码', 'Video decoding'), null);
  yield field('hardwareDecoders', '硬件解码器', 'Hardware decoders');
  yield (trUi('解码能力上限', 'Decoder limits'), null);
  final (label, limits) = field('decoderLimits', '解码能力', 'Capabilities');
  // The bitrate ceiling applies to the whole codec/MIME pair.
  final pattern = RegExp(
    r'^(.+?) (\d+x\d+) (unsupported|maxFps=\S+) codecMaxBps=(\S+)$',
  );
  String? previous;
  for (final line in limits!.split('\n')) {
    final match = pattern.firstMatch(line);
    if (match == null) {
      yield (label, _details(line));
      previous = null;
      continue;
    }
    final codec = match[1]!;
    if (codec != previous) {
      yield (_details(codec), null);
      final bitrate = match[4]!;
      yield (
        trUi('编码最大码率', 'Codec max bitrate'),
        bitrate == 'unknown' ? trUi('未知', 'Unknown') : '$bitrate bps',
      );
      previous = codec;
    }
    final rate = match[3]!;
    yield (
      match[2]!,
      switch (rate) {
        'unsupported' => trUi('不支持', 'Unsupported'),
        'maxFps=unknown' => trUi('未知', 'Unknown'),
        _ => '${rate.substring(7)} fps',
      },
    );
  }
}
