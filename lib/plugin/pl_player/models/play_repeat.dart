import 'package:PiliPlus/models/common/enum_with_label.dart';

enum TvQueue {
  parts('分 P'),
  playlist('播放列表、合集与剧集'),
  related('推荐视频与单条视频');

  const TvQueue(this.label);
  final String label;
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
  stay('暂停，保持当前画面', PlayRepeat.pause),
  exit('暂停，退出全屏', PlayRepeat.pause),
  replay('单集循环', PlayRepeat.singleCycle),
  next('顺序播放', PlayRepeat.listOrder),
  loop('循环播放', PlayRepeat.listCycle),
  continueRelated('顺播后接推荐', PlayRepeat.autoPlayRelated),
  recommend('播放下一条推荐', PlayRepeat.autoPlayRelated);

  const TvEndAction(this.label, this.repeat);
  final String label;
  final PlayRepeat repeat;
}

enum PlayRepeat implements EnumWithLabel {
  pause('播完暂停'),
  listOrder('顺序播放'),
  singleCycle('单个循环'),
  listCycle('列表循环'),
  autoPlayRelated('自动连播'),
  ;

  @override
  final String label;
  const PlayRepeat(this.label);
}
