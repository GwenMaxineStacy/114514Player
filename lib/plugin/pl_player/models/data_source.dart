import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  DataSource({
    required this.videoSource,
    required this.audioSource,
  });
}

class NetworkSource extends DataSource {
  final String? fallbackAudio;
  final List<String> alternateAudio;
  final Map<String, List<String>> dashBackupUrls;
  final int videoBandwidth;
  final List<Map<String, Object>>? segments;
  final double? frameRate;
  final String? videoCodec;
  final bool allowTunneling;

  NetworkSource({
    required super.videoSource,
    required super.audioSource,
    this.fallbackAudio,
    this.alternateAudio = const [],
    this.dashBackupUrls = const {},
    this.videoBandwidth = 0,
    this.segments,
    this.frameRate,
    this.videoCodec,
    this.allowTunneling = false,
  });
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  FileSource({
    required this.dir,
    required this.isMp4,
    required bool hasDashAudio,
    required String typeTag,
  }) : super(
         videoSource: path.join(
           dir,
           typeTag,
           isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
         ),
         audioSource: isMp4 || !hasDashAudio
             ? null
             : path.join(dir, typeTag, PathUtils.audioNameType2),
       );
}
