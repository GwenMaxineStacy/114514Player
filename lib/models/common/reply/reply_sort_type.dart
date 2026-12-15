import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';

enum ReplySortType implements EnumWithLabel {
  time('最新评论', '最新', label: '按时间'),
  hot('最热评论', '最热', label: '按热度'),
  select('精选评论', '精选'),
  ;

  @override
  final String label;
  final String desc;
  final String _short;
  String get descShort => trUi(_short, switch (this) {
    time => 'Newest',
    hot => 'Popular',
    select => 'Featured',
  });
  const ReplySortType(this.desc, this._short, {this.label = ''});
}
