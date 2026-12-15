import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/pages/danmaku/tv_mask_data.dart';
import 'package:flutter/foundation.dart';

Uri? maskUri(String url) {
  final uri = Uri.tryParse(url.startsWith('//') ? 'https:$url' : url);
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      !uri.host.endsWith('.bilivideo.com') &&
          !uri.host.endsWith('.hdslb.com') &&
          !uri.host.endsWith('.bilivideo.cn')) {
    return null;
  }
  return uri.replace(scheme: 'https');
}

class MaskSource {
  MaskSource(this.uri);
  final Uri uri;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  static const _limit = 4 * 1024 * 1024;
  Uint8List? _whole;

  Future<Uint8List> _range(int start, int? end) async {
    if (_whole case final bytes?) {
      return Uint8List.sublistView(bytes, start, end);
    }
    if (end != null && end - start > _limit) {
      throw const FormatException('Oversized range');
    }
    final request = await _client.getUrl(uri);
    request.headers.set('Referer', 'https://www.bilibili.com/');
    request.headers.set('Range', 'bytes=$start-${end == null ? '' : end - 1}');
    final response = await request.close().timeout(const Duration(seconds: 8));
    final whole = response.statusCode == 200;
    if ((!whole &&
            (response.statusCode != 206 ||
                response.headers
                        .value('content-range')
                        ?.startsWith('bytes $start-') !=
                    true)) ||
        response.contentLength > _limit) {
      await response.listen(null).cancel();
      throw const FormatException('Invalid webmask range response');
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 8))) {
      if (buffer.length + chunk.length > _limit) {
        throw const FormatException('Oversized webmask');
      }
      buffer.add(chunk);
    }
    final bytes = buffer.takeBytes();
    if (!whole) return bytes;
    _whole = bytes;
    return Uint8List.sublistView(
      bytes,
      start,
      end == null || end > bytes.length ? bytes.length : end,
    );
  }

  Future<MaskIndex> index() async {
    final bytes = await _range(0, 4096);
    final length = MaskIndex.headerLength(bytes);
    return MaskIndex.parse(
      length <= bytes.length ? bytes : await _range(0, length),
    );
  }

  Future<MaskSegment> load(MaskIndex index, int segment) async {
    final offsets = index.offsets;
    final end = segment + 1 < offsets.length ? offsets[segment + 1] : null;
    final bytes = await _range(offsets[segment], end);
    return compute(MaskSegment.decode, bytes);
  }

  void close() => _client.close(force: true);
}
