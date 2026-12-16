import 'package:PiliPlus/pages/setting/models/dm_settings.dart';
import 'package:PiliPlus/pages/setting/models/dyn_settings.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/privacy_settings.dart';
import 'package:PiliPlus/pages/setting/models/recommend_settings.dart';
import 'package:PiliPlus/pages/setting/models/reply_settings.dart';
import 'package:PiliPlus/pages/setting/models/style_settings.dart';
import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/utils/app_language.dart';

enum SettingType {
  privacySetting('隐私设置', 'Privacy'),
  recommendSetting('推荐流设置', 'Recommendations'),
  videoSetting('音视频设置', 'Audio & video'),
  playSetting('播放器设置', 'Player'),
  dmSetting('弹幕设置', 'Danmaku'),
  replySetting('评论设置', 'Comments'),
  dynSetting('动态设置', 'Feed'),
  styleSetting('外观设置', 'Appearance'),
  extraSetting('其它设置', 'Other settings'),
  updateSetting('应用更新', 'App updates'),
  webdavSetting('WebDAV 设置', 'WebDAV settings'),
  about('关于', 'About'),
  ;

  final String _zh;
  final String _en;
  const SettingType(this._zh, this._en);

  String get title => trUi(_zh, _en);

  List<SettingsModel> get settings => switch (this) {
    .privacySetting => privacySettings,
    .recommendSetting => recommendSettings,
    .videoSetting => videoSettings,
    .playSetting => playSettings,
    .dmSetting => dmSettings,
    .dynSetting => dynSettings,
    .replySetting => replySettings,
    .styleSetting => styleSettings,
    .extraSetting => extraSettings,
    .updateSetting => updateSettings,
    .webdavSetting || .about => throw UnimplementedError(),
  };
}
