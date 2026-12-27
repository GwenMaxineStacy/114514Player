import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

/// Cross-device import/export for portable, non-sensitive general settings.
///
/// Only explicitly whitelisted [SettingBoxKey] entries are exported or
/// imported. Credentials, account identifiers, local paths, proxy/update
/// endpoints, window geometry and other device-specific parameters are never
/// included.
abstract final class Preferences {
  /// Local rollback snapshot key stored in [GStorage.localCache].
  static const String snapshotKey = 'screeningPrefsBeforeRestore';

  /// Strict whitelist of general preferences that are safe to move between
  /// devices. Keep this list explicit; never derive it from every setting key.
  static const Set<String> whitelist = {
    SettingBoxKey.appLanguage,
    SettingBoxKey.btmProgressBehavior,
    SettingBoxKey.autoPlayEnable,
    SettingBoxKey.fullScreenMode,
    SettingBoxKey.defaultToastOp,
    SettingBoxKey.defaultPicQa,
    SettingBoxKey.videoSync,
    SettingBoxKey.enableAutoEnter,
    SettingBoxKey.enableAutoExit,
    SettingBoxKey.enableOnlineTotal,
    SettingBoxKey.keyboardControl,
    SettingBoxKey.pauseOnMinimize,
    SettingBoxKey.pgcSkipType,
    SettingBoxKey.audioPlayMode,
    SettingBoxKey.showBatteryLevel,
    SettingBoxKey.enableVerticalExpand,
    SettingBoxKey.feedBackEnable,
    SettingBoxKey.enableLongShowControl,
    SettingBoxKey.autoPiP,
    SettingBoxKey.enableAutoLongPressSpeed,
    SettingBoxKey.useRelativeSlide,
    SettingBoxKey.sliderDuration,
    SettingBoxKey.enableQuickDouble,
    SettingBoxKey.fullScreenGestureReverse,
    SettingBoxKey.enableBackgroundPlay,
    SettingBoxKey.continuePlayInBackground,
    SettingBoxKey.appRcmd,
    SettingBoxKey.rcmdSource,
    SettingBoxKey.enableSaveLastData,
    SettingBoxKey.minDurationForRcmd,
    SettingBoxKey.minPlayForRcmd,
    SettingBoxKey.minLikeRatioForRecommend,
    SettingBoxKey.exemptFilterForFollowed,
    SettingBoxKey.banWordForRecommend,
    SettingBoxKey.applyFilterToRelatedVideos,
    SettingBoxKey.defaultShowComment,
    SettingBoxKey.replySortType,
    SettingBoxKey.reply2SortType,
    SettingBoxKey.defaultDynamicType,
    SettingBoxKey.showDynInteraction,
    SettingBoxKey.enableHotKey,
    SettingBoxKey.enableSearchRcmd,
    SettingBoxKey.enableQuickFav,
    SettingBoxKey.enableWordRe,
    SettingBoxKey.enableSearchWord,
    SettingBoxKey.enableAi,
    SettingBoxKey.disableLikeMsg,
    SettingBoxKey.defaultHomePage,
    SettingBoxKey.previewQuality,
    SettingBoxKey.checkDynamic,
    SettingBoxKey.dynamicPeriod,
    SettingBoxKey.schemeVariant,
    SettingBoxKey.showViewPoints,
    SettingBoxKey.showRelatedVideo,
    SettingBoxKey.showVideoReply,
    SettingBoxKey.showBangumiReply,
    SettingBoxKey.alwaysExpandIntroPanel,
    SettingBoxKey.expandIntroPanelH,
    SettingBoxKey.horizontalSeasonPanel,
    SettingBoxKey.horizontalMemberPage,
    SettingBoxKey.replyLengthLimit,
    SettingBoxKey.showArgueMsg,
    SettingBoxKey.reverseFromFirst,
    SettingBoxKey.continuePlayingPart,
    SettingBoxKey.horizontalPreview,
    SettingBoxKey.banWordForReply,
    SettingBoxKey.banWordForZone,
    SettingBoxKey.savedRcmdTip,
    SettingBoxKey.openInBrowser,
    SettingBoxKey.refreshDisplacement,
    SettingBoxKey.showHotRcmd,
    SettingBoxKey.mainTabBarView,
    SettingBoxKey.searchSuggestion,
    SettingBoxKey.showDecorate,
    SettingBoxKey.showMedal,
    SettingBoxKey.enableLivePhoto,
    SettingBoxKey.showSeekPreview,
    SettingBoxKey.showDmChart,
    SettingBoxKey.enableCommAntifraud,
    SettingBoxKey.biliSendCommAntifraud,
    SettingBoxKey.enableCreateDynAntifraud,
    SettingBoxKey.coinWithLike,
    SettingBoxKey.isPureBlackTheme,
    SettingBoxKey.antiGoodsDyn,
    SettingBoxKey.antiGoodsReply,
    SettingBoxKey.expandDynLivePanel,
    SettingBoxKey.springDescription,
    SettingBoxKey.slideDismissReplyPage,
    SettingBoxKey.showFSActionItem,
    SettingBoxKey.enableShrinkVideoSize,
    SettingBoxKey.showDynActionBar,
    SettingBoxKey.darkVideoPage,
    SettingBoxKey.enableSlideVolumeBrightness,
    SettingBoxKey.enableScrollVolume,
    SettingBoxKey.enableSlideFS,
    SettingBoxKey.retryCount,
    SettingBoxKey.retryDelay,
    SettingBoxKey.fastForBackwardDuration,
    SettingBoxKey.recordSearchHistory,
    SettingBoxKey.showPgcTimeline,
    SettingBoxKey.pageTransition,
    SettingBoxKey.banWordForDyn,
    SettingBoxKey.memberTab,
    SettingBoxKey.dynamicDetailRatioV2,
    SettingBoxKey.directExitOnBack,
    SettingBoxKey.showFsScreenshotBtn,
    SettingBoxKey.showFsLockBtn,
    SettingBoxKey.silentDownImg,
    SettingBoxKey.showMemberShop,
    SettingBoxKey.enablePlayAll,
    SettingBoxKey.enableTapDm,
    SettingBoxKey.cachePlayInfo,
    SettingBoxKey.followOrderType,
    SettingBoxKey.enableImgMenu,
    SettingBoxKey.showDynDispute,
    SettingBoxKey.floatingNavBar,
    SettingBoxKey.liveStream,
    SettingBoxKey.enableEmoteTooltip,
    SettingBoxKey.mineTabs,
    SettingBoxKey.blockAtOnlyReply,
    SettingBoxKey.blockReplyAtCount,
    SettingBoxKey.filterIntro,
    SettingBoxKey.showRefreshFAB,
    SettingBoxKey.autoWearMedal,
    SettingBoxKey.superChatType,
    SettingBoxKey.enableFullScreenSC,
    SettingBoxKey.fullScreenSCOpacity,
    SettingBoxKey.fullScreenSCScale,
    SettingBoxKey.fullScreenSCWidth,
    SettingBoxKey.subtitlePreferenceV2,
    SettingBoxKey.enableDragSubtitle,
    SettingBoxKey.subtitlePaddingH,
    SettingBoxKey.subtitlePaddingB,
    SettingBoxKey.subtitleBgOpacity,
    SettingBoxKey.subtitleStrokeWidth,
    SettingBoxKey.subtitleFontScale,
    SettingBoxKey.subtitleFontScaleFS,
    SettingBoxKey.subtitleFontWeight,
    SettingBoxKey.enableSponsorBlock,
    SettingBoxKey.blockSettings,
    SettingBoxKey.blockLimit,
    SettingBoxKey.blockColor,
    SettingBoxKey.blockToast,
    SettingBoxKey.blockTrack,
    SettingBoxKey.enableShowDanmaku,
    SettingBoxKey.enableShowLiveDanmaku,
    SettingBoxKey.pipNoDanmaku,
    SettingBoxKey.showVipDanmaku,
    SettingBoxKey.mergeDanmaku,
    SettingBoxKey.danmakuWeight,
    SettingBoxKey.danmakuBlockType,
    SettingBoxKey.danmakuShowArea,
    SettingBoxKey.danmakuOpacity,
    SettingBoxKey.danmakuFontScale,
    SettingBoxKey.danmakuFontScaleFS,
    SettingBoxKey.danmakuDuration,
    SettingBoxKey.danmakuStaticDuration,
    SettingBoxKey.danmakuMassiveMode,
    SettingBoxKey.danmakuFixedV,
    SettingBoxKey.danmakuStatic2Scroll,
    SettingBoxKey.danmakuLineHeight,
    SettingBoxKey.danmakuStrokeWidth,
    SettingBoxKey.danmakuFontWeight,
    SettingBoxKey.themeMode,
    SettingBoxKey.defaultTextScale,
    SettingBoxKey.appFontWeightV2,
    SettingBoxKey.dynamicColor,
    SettingBoxKey.customColor,
    SettingBoxKey.dynamicsWaterfallFlow,
    SettingBoxKey.upPanelPosition,
    SettingBoxKey.dynamicsShowAllFollowedUp,
    SettingBoxKey.useSideBar,
    SettingBoxKey.hideSideBarLabel,
    SettingBoxKey.enableMYBar,
    SettingBoxKey.hideTopBar,
    SettingBoxKey.hideBottomBar,
    SettingBoxKey.barHideType,
    SettingBoxKey.tabBarSort,
    SettingBoxKey.dynamicBadgeMode,
    SettingBoxKey.msgBadgeMode,
    SettingBoxKey.msgUnReadTypeV2,
    SettingBoxKey.navBarSort,
    SettingBoxKey.reduceLuxColor,
    SettingBoxKey.saveReply,
    SettingBoxKey.foldDepth,
  };

  /// Synchronously returns a flat copy of currently stored whitelisted
  /// settings.
  static Map<String, dynamic> exportSettings() {
    final box = GStorage.setting;
    final exported = <String, dynamic>{};
    for (final key in whitelist) {
      if (box.containsKey(key)) {
        exported[key] = _copyValue(box.get(key));
      }
    }
    return exported;
  }

  /// Applies whitelisted entries from a flat `key -> value` map.
  ///
  /// Non-whitelisted entries are ignored. Before writing, the current
  /// whitelisted state is saved under [snapshotKey] in [GStorage.localCache].
  /// If any write fails, that snapshot is restored and the original error is
  /// rethrown.
  static Future<void> importSettings(
    Map<String, dynamic> data, {
    void Function()? checkSession,
  }) async {
    final box = GStorage.setting;
    final incoming = <String, dynamic>{
      for (final entry in data.entries)
        if (whitelist.contains(entry.key)) entry.key: _copyValue(entry.value),
    };

    final snapshot = <String, dynamic>{};
    for (final key in whitelist) {
      if (box.containsKey(key)) {
        snapshot[key] = _copyValue(box.get(key));
      }
    }
    final localCache = GStorage.localCache;
    await localCache.put(snapshotKey, snapshot);

    try {
      for (final entry in incoming.entries) {
        checkSession?.call();
        await box.put(entry.key, entry.value);
      }
      checkSession?.call();
    } catch (error, stackTrace) {
      final stored = localCache.get(snapshotKey);
      final restore = stored is Map
          ? Map<String, dynamic>.from(stored)
          : snapshot;
      try {
        for (final key in whitelist) {
          if (restore.containsKey(key)) {
            await box.put(key, _copyValue(restore[key]));
          } else if (box.containsKey(key)) {
            await box.delete(key);
          }
        }
      } catch (_) {
        // Preserve the original failure; the best-effort restore has already
        // been attempted.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static dynamic _copyValue(dynamic value) {
    if (value is Map) {
      return <dynamic, dynamic>{
        for (final entry in value.entries)
          entry.key: _copyValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(_copyValue).toList();
    }
    if (value is Set) {
      return value.map(_copyValue).toSet();
    }
    return value;
  }
}
