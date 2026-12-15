import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/app_language.dart';

enum BtmProgressBehavior implements EnumWithLabel {
  alwaysShow('始终展示', 'Always show'),
  alwaysHide('始终隐藏', 'Always hide'),
  onlyShowFullScreen('仅全屏时展示', 'Show only in full screen'),
  onlyHideFullScreen('仅全屏时隐藏', 'Hide only in full screen'),
  ;

  @override
  String get label => trUi(_label, _labelEn);
  final String _label;
  final String _labelEn;
  const BtmProgressBehavior(this._label, this._labelEn);
}
