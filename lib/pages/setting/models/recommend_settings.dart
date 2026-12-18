import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/pages/setting/pages/screening_page.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide StatefulBuilder;

List<SettingsModel> get recommendSettings => [
  if (isTelevision)
    NormalModel(
      title: trUi('视频信息流列数', 'Video feed columns'),
      leading: const Icon(Icons.grid_view_outlined),
      getSubtitle: () => Pref.tvFeedColumns == 0
          ? trUi(
              '首页推荐 · 按卡片宽度自动排列',
              'Home recommendations · Fit columns to card width',
            )
          : trUi(
              '首页推荐 · ${Pref.tvFeedColumns} 列',
              'Home recommendations · ${Pref.tvFeedColumns} columns',
            ),
      onTap: (context, setState) async {
        final columns = await showDialog<int>(
          context: context,
          builder: (_) => SelectDialog<int>(
            title: trUi('视频信息流列数', 'Video feed columns'),
            value: Pref.tvFeedColumns,
            values: [
              for (var count = 2; count <= 6; count++)
                (count, trUi('$count 列', '$count columns')),
              (0, trUi('按卡片宽度自动排列', 'Fit columns to card width')),
            ],
          ),
        );
        if (columns == null || columns == Pref.tvFeedColumns) return;
        await GStorage.setting.put(SettingBoxKey.tvFeedColumns, columns);
        if (Get.isRegistered<RcmdController>()) {
          Get.find<RcmdController>().loadingState.refresh();
        }
        if (context.mounted) setState();
      },
    ),
  NormalModel(
    title: trUi('首页推荐来源', 'Home recommendation source'),
    getSubtitle: () => settingLabel(Pref.rcmdSource.label),
    leading: const Icon(Icons.swap_horiz_outlined),
    onTap: _showRcmdSourceDialog,
  ),
  NormalModel(
    title: trUi('智能筛选与云同步', 'Smart screening and cloud sync'),
    leading: const Icon(Icons.filter_alt_outlined),
    onTap: (context, setState) async {
      await Get.to(() => ScreeningPage(showAppBar: !isTelevision));
      if (context.mounted) setState();
    },
  ),
  SwitchModel(
    title: trUi('保留首页推荐刷新', 'Keep previous recommendations'),
    subtitle: trUi(
      '下拉刷新时保留上次内容',
      'Keep earlier results when pulling to refresh',
    ),
    leading: const Icon(Icons.refresh),
    setKey: SettingBoxKey.enableSaveLastData,
    defaultVal: true,
    onChanged: (value) {
      try {
        Get.find<RcmdController>()
          ..enableSaveLastData = value
          ..lastRefreshAt = null;
      } catch (e) {
        if (kDebugMode) debugPrint('$e');
      }
    },
  ),
  SwitchModel(
    title: trUi('显示上次看到位置提示', 'Show where you left off'),
    subtitle: trUi(
      '保留上次推荐时，在上次刷新位置显示提示',
      'Mark the last refresh position when earlier results are kept',
    ),
    leading: const Icon(Icons.tips_and_updates_outlined),
    setKey: SettingBoxKey.savedRcmdTip,
    defaultVal: true,
    onChanged: (value) {
      try {
        Get.find<RcmdController>()
          ..savedRcmdTip = value
          ..lastRefreshAt = null;
      } catch (e) {
        if (kDebugMode) debugPrint('$e');
      }
    },
  ),
  getVideoFilterSelectModel(
    title: trUi('点赞率', 'Like rate'),
    suffix: '%',
    key: SettingBoxKey.minLikeRatioForRecommend,
    defaultValue: Pref.minLikeRatioForRecommend,
    values: [0, 1, 2, 3, 4],
    onChanged: (value) => RecommendFilter.minLikeRatioForRecommend = value,
    filterScope: trUi(
      'Web推荐、热门、分区',
      'Web recommendations, Popular and categories',
    ),
  ),
  getBanWordModel(
    title: trUi('标题关键词过滤', 'Filter titles by keyword'),
    key: SettingBoxKey.banWordForRecommend,
    onChanged: (value) {
      RecommendFilter.rcmdRegExp = value;
      RecommendFilter.enableFilter = value.pattern.isNotEmpty;
    },
    banScope: trUi(
      '推荐、热门、分区、相关视频',
      'Recommendations, Popular, categories and related videos',
    ),
  ),
  getBanWordModel(
    title: trUi('分区关键词过滤', 'Filter categories by keyword'),
    key: SettingBoxKey.banWordForZone,
    onChanged: (value) {
      VideoHttp.zoneRegExp = value;
      VideoHttp.enableFilter = value.pattern.isNotEmpty;
    },
    banScope: trUi(
      'App推荐、热门、分区',
      'App recommendations, Popular and categories',
    ),
  ),
  getVideoFilterSelectModel(
    title: trUi('视频时长', 'Video duration'),
    suffix: 's',
    key: SettingBoxKey.minDurationForRcmd,
    defaultValue: Pref.minDurationForRcmd,
    values: [0, 30, 60, 90, 120],
    onChanged: (value) => RecommendFilter.minDurationForRcmd = value,
    filterScope: trUi('推荐、相关视频', 'Recommendations and related videos'),
  ),
  getVideoFilterSelectModel(
    title: trUi('播放量', 'View count'),
    key: SettingBoxKey.minPlayForRcmd,
    defaultValue: Pref.minPlayForRcmd,
    values: [0, 50, 100, 500, 1000],
    onChanged: (value) => RecommendFilter.minPlayForRcmd = value,
    filterScope: trUi(
      '推荐、热门、分区、相关视频',
      'Recommendations, Popular, categories and related videos',
    ),
  ),
  SwitchModel(
    title: trUi(
      '已关注UP豁免推荐过滤',
      'Exempt followed creators from recommendation filters',
    ),
    subtitle: trUi(
      '推荐中已关注用户发布的内容不会被过滤',
      'Always show recommendations from creators you follow',
    ),
    leading: const Icon(Icons.favorite_border_outlined),
    setKey: SettingBoxKey.exemptFilterForFollowed,
    defaultVal: true,
    onChanged: (value) => RecommendFilter.exemptFilterForFollowed = value,
  ),
  SwitchModel(
    title: trUi(
      '过滤器也应用于详情页相关视频',
      'Also filter related videos on details pages',
    ),
    subtitle: trUi(
      '其它（如热门视频、搜索等）均不受过滤器影响，无法豁免相关视频中的已关注UP',
      'Popular, search and other lists are unaffected. Followed creators cannot be exempted in related videos.',
    ),
    leading: const Icon(Icons.explore_outlined),
    setKey: SettingBoxKey.applyFilterToRelatedVideos,
    defaultVal: true,
    onChanged: (value) => RecommendFilter.applyFilterToRelatedVideos = value,
  ),
];

Future<void> _showRcmdSourceDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<RcmdSource>(
    context: context,
    builder: (context) => SelectDialog<RcmdSource>(
      title: trUi('首页推荐来源', 'Home recommendation source'),
      value: Pref.rcmdSource,
      values: RcmdSource.values.map((e) => (e, settingLabel(e.label))).toList(),
      subtitleBuilder: (context, index, type) {
        if (type == .desktop) {
          return Text(
            trUi(
              '沿用公开的网页推荐接口，按哔哩哔哩官方 Windows 客户端'
                  '首页实际发送的参数组合请求，不涉及私有接口与设备指纹',
              'Uses the public web recommendations API with the same parameters as the official Bilibili Windows home page. No private APIs or device fingerprints are used.',
            ),
          );
        }
        return null;
      },
    ),
  );
  if (res != null) {
    _switchRcmdSource(res, setState);
  }
}

void _switchRcmdSource(RcmdSource value, VoidCallback setState) {
  // 同步旧键（旧版本只有 app / web 二选一），保证降级后语义一致
  GStorage.setting
      .put(SettingBoxKey.appRcmd, value == RcmdSource.app)
      .whenComplete(setState);
  GStorage.setting.put(SettingBoxKey.rcmdSource, value.index);
  try {
    Get.find<RcmdController>()
      ..rcmdSource = value
      ..lastRefreshAt = null
      // 用 onReload 而不是 onRefresh：切换来源后不应把旧来源的列表
      // 拼到新来源的数据前面（"保留上次内容"只在同一来源内生效）
      ..onReload();
  } catch (e) {
    if (kDebugMode) debugPrint('$e');
  }
  SmartDialog.showToast(
    trUi('已切换为${value.label}', 'Switched to ${settingLabel(value.label)}'),
  );
}
