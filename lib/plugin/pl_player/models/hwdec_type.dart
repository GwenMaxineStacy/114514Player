// mpv --hwdec=help
import 'dart:io' show Platform;

import 'package:PiliPlus/utils/app_language.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

enum HwDecType {
  no('no', '启用软解', 'Software decoding'),
  auto('auto', '启用任意可用解码器', 'Any available decoder'),
  autoSafe('auto-safe', '启用最佳解码器', 'Best available decoder'),
  autoCopy('auto-copy', '启用带拷贝功能的最佳解码器', 'Best copy-back decoder'),
  d3d12va('d3d12va', 'DirectX 12 (Windows10 及以上)', 'DirectX 12 (Windows 10+)'),
  d3d12vaCopy(
    'd3d12va-copy',
    'DirectX 12 (Windows10 及以上) (非直通)',
    'DirectX 12 (Windows 10+) (copy-back)',
  ),
  d3d11va('d3d11va', 'DirectX 11 (Windows8 及以上)', 'DirectX 11 (Windows 8+)'),
  d3d11vaCopy(
    'd3d11va-copy',
    'DirectX 11 (Windows8 及以上) (非直通)',
    'DirectX 11 (Windows 8+) (copy-back)',
  ),
  dxva2('dxva2', 'DXVA2 (Windows7 及以上)', 'DXVA2 (Windows 7+)'),
  dxva2Copy(
    'dxva2-copy',
    'DXVA2 (Windows7 及以上) (非直通)',
    'DXVA2 (Windows 7+) (copy-back)',
  ),
  videotoolbox('videotoolbox', 'VideoToolbox (macOS / iOS)'),
  videotoolboxCopy(
    'videotoolbox-copy',
    'VideoToolbox (macOS / iOS) (非直通)',
    'VideoToolbox (macOS / iOS) (copy-back)',
  ),
  vaapi('vaapi', 'VAAPI (Linux)'),
  vaapiCopy('vaapi-copy', 'VAAPI (Linux) (非直通)', 'VAAPI (Linux) (copy-back)'),
  nvdec('nvdec', 'NVDEC (NVIDIA独占)', 'NVDEC (NVIDIA only)'),
  nvdecCopy(
    'nvdec-copy',
    'NVDEC (NVIDIA独占) (非直通)',
    'NVDEC (NVIDIA only) (copy-back)',
  ),
  drm('drm', 'DRM (Linux)'),
  drmCopy('drm-copy', 'DRM (Linux) (非直通)', 'DRM (Linux) (copy-back)'),
  vulkan(
    'vulkan',
    'Vulkan (全平台) (实验性)',
    'Vulkan (all platforms) (experimental)',
  ),
  vulkanCopy(
    'vulkan-copy',
    'Vulkan (全平台) (实验性) (非直通)',
    'Vulkan (all platforms) (experimental) (copy-back)',
  ),
  vdpau('vdpau', 'VDPAU (Linux)'),
  vdpauCopy('vdpau-copy', 'VDPAU (Linux) (非直通)', 'VDPAU (Linux) (copy-back)'),
  mediacodec('mediacodec', 'MediaCodec (Android)'),
  mediacodecCopy(
    'mediacodec-copy',
    'MediaCodec (Android) (非直通)',
    'MediaCodec (Android) (copy-back)',
  ),
  cuda('cuda', 'CUDA (NVIDIA独占) (过时)', 'CUDA (NVIDIA only) (deprecated)'),
  cudaCopy(
    'cuda-copy',
    'CUDA (NVIDIA独占) (过时) (非直通)',
    'CUDA (NVIDIA only) (deprecated) (copy-back)',
  ),
  crystalhd(
    'crystalhd',
    'CrystalHD (全平台) (过时)',
    'CrystalHD (all platforms) (deprecated)',
  ),
  rkmpp(
    'rkmpp',
    'Rockchip MPP (仅部分Rockchip芯片)',
    'Rockchip MPP (select Rockchip chips)',
  ),
  amf('amf', 'AMF (AMD独占)', 'AMF (AMD only)'),
  amfCopy('amf-copy', 'AMF (AMD独占) (非直通)', 'AMF (AMD only) (copy-back)'),
  qsv('qsv', 'Quick Sync Video (Intel独占)', 'Quick Sync Video (Intel only)'),
  qsvCopy(
    'qsv-copy',
    'Quick Sync Video (Intel独占) (非直通)',
    'Quick Sync Video (Intel only) (copy-back)',
  ),
  ;

  final String hwdec;
  String get desc => trUi(_desc, _descEn ?? _desc);
  final String _desc;
  final String? _descEn;
  const HwDecType(this.hwdec, this._desc, [this._descEn]);

  static final String kHwdec = Platform.isAndroid
      ? kDebugMode
            ? autoSafe.hwdec
            : [mediacodec.hwdec, autoSafe.hwdec].join(',')
      : auto.hwdec;
}
