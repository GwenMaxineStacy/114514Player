import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart' show BoxFit;

enum VideoFitType {
  fill('拉伸', 'Stretch', boxFit: BoxFit.fill),
  contain('自动', 'Auto', boxFit: BoxFit.contain),
  cover('裁剪', 'Crop', boxFit: BoxFit.cover),
  fitWidth('等宽', 'Fit width', boxFit: BoxFit.fitWidth),
  fitHeight('等高', 'Fit height', boxFit: BoxFit.fitHeight),
  none('原始', 'Original', boxFit: BoxFit.none),
  scaleDown('限制', 'Scale down', boxFit: BoxFit.scaleDown),
  ratio_4x3('4:3', '4:3', aspectRatio: 4 / 3),
  ratio_16x9('16:9', '16:9', aspectRatio: Style.aspectRatio16x9),
  ;

  String get desc => trUi(_desc, _descEn);
  final String _desc;
  final String _descEn;
  final BoxFit boxFit;
  final double? aspectRatio;
  const VideoFitType(
    this._desc,
    this._descEn, {
    this.boxFit = BoxFit.contain,
    this.aspectRatio,
  });
}
