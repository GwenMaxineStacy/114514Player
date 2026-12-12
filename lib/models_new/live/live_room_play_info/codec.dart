import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/url_info.dart';

class CodecItem {
  String? codecName;
  String? frameRate;
  int? width;
  int? height;
  LiveQuality currentQn;
  List<LiveQuality> acceptQn;
  String baseUrl;
  List<UrlInfo> urlInfo;

  CodecItem({
    this.codecName,
    this.frameRate,
    this.width,
    this.height,
    required this.currentQn,
    required this.acceptQn,
    required this.baseUrl,
    required this.urlInfo,
  });

  factory CodecItem.fromJson(
    Map<String, dynamic> json,
    List<LiveQuality>? liveQn,
  ) => CodecItem(
    codecName: json['codec_name'],
    frameRate: (json['frame_rate'] ?? json['frameRate'] ?? json['fps'])
        ?.toString(),
    width: int.tryParse('${json['width']}'),
    height: int.tryParse('${json['height']}'),
    currentQn: LiveQuality.fromFormat(json['current_qn'] ?? 0, liveQn),
    acceptQn: (json['accept_qn'] as List? ?? const [])
        .whereType<int>()
        .map((e) => LiveQuality.fromFormat(e, liveQn))
        .toList(),
    baseUrl: json['base_url'] ?? '',
    urlInfo: (json['url_info'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(UrlInfo.fromJson)
        .toList(),
  );
}
