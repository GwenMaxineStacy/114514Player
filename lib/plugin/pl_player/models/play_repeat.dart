import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/app_language.dart';

enum TvQueue {
  parts('分 P', 'Parts'),
  playlist('播放列表、合集与剧集', 'Playlists, collections and episodes'),
  related('推荐视频与单条视频', 'Recommendations and single videos');

  const TvQueue(this._label, this._labelEn);
  String get label => trUi(_label, _labelEn);
  final String _label;
  final String _labelEn;
  String get key => 'tvEndAction.$name';

  List<TvEndAction> get choices => [
    TvEndAction.stay,
    TvEndAction.exit,
    TvEndAction.replay,
    if (this != related) ...[TvEndAction.next, TvEndAction.loop],
    if (this != related) TvEndAction.continueRelated,
    if (this == related) TvEndAction.recommend,
  ];

  TvEndAction resolve(String? saved, PlayRepeat legacy, bool exitFullscreen) {
    for (final action in choices) {
      if (action.name == saved) return action;
    }
    return switch (legacy) {
      .singleCycle => .replay,
      .listCycle => this == related ? .replay : .loop,
      .autoPlayRelated => this == related ? .recommend : .continueRelated,
      .listOrder when this != related => .next,
      _ => exitFullscreen ? .exit : .stay,
    };
  }
}

enum TvEndAction {
  stay('暂停，保持当前画面', 'Pause on last frame', PlayRepeat.pause),
  exit('暂停，退出全屏', 'Pause and exit full screen', PlayRepeat.pause),
  replay('单集循环', 'Repeat episode', PlayRepeat.singleCycle),
  next('顺序播放', 'Play in order', PlayRepeat.listOrder),
  loop('循环播放', 'Loop playlist', PlayRepeat.listCycle),
  continueRelated(
    '顺播后接推荐',
    'Play in order, then recommendations',
    PlayRepeat.autoPlayRelated,
  ),
  recommend('播放下一条推荐', 'Play next recommendation', PlayRepeat.autoPlayRelated);

  const TvEndAction(this._label, this._labelEn, this.repeat);
  String get label => trUi(_label, _labelEn);
  final String _label;
  final String _labelEn;
  final PlayRepeat repeat;
}

enum PlayRepeat implements EnumWithLabel {
  pause('播完暂停', 'Pause at end'),
  listOrder('顺序播放', 'Play in order'),
  singleCycle('单个循环', 'Repeat one'),
  listCycle('列表循环', 'Loop playlist'),
  autoPlayRelated('自动连播', 'Autoplay'),
  ;

  @override
  String get label => trUi(_label, _labelEn);
  final String _label;
  final String _labelEn;
  const PlayRepeat(this._label, this._labelEn);
}
