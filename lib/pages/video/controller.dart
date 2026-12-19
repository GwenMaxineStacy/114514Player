import 'package:PiliPlus/plugin/pl_player/legacy_playback.dart';
import 'package:PiliPlus/plugin/pl_player/playback.dart';

import 'dart:async';
import 'dart:convert' show LineSplitter, utf8, jsonDecode;
import 'dart:io' show File, FileSystemException, Platform;
import 'dart:math' show min;
import 'dart:ui';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_pbp/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/player_label.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show Options;
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart' show kDebugMode, compute;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;

typedef SubtitleData = ({bool isData, String id});

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late BiliDownloadEntryInfo entry;
  @override
  late bool isFileSource;
  late bool _mediaDesc = false;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  late PlayUrlModel data;
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;
  TvQualitySession _tvQuality = TvQualitySession();

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  final plPlayerController = PlPlayerController.getInstance()
    ..brightness.value = -1;
  bool get setSystemBrightness => plPlayerController.setSystemBrightness;
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  String? audioUrl;
  Duration? defaultST;
  bool _resumeFromHistory = false;
  Duration? playedTime;
  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  // 亮度
  double? brightness;

  int? _rotate = PlatformUtils.isDesktop ? 0 : null;
  int calcRotate(int value) => ((_rotate ?? 0) + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final player = this.player;
    if (player == null) return;
    _rotate = value;
    if (player is LegacyPlayback) {
      player.native.setProperty('video-rotate', _rotate.toString());
    } else if (player is TvMedia3) {
      player.send('rotate', _rotate);
    }
  }

  late final headerCtrKey = GlobalKey<TimeBatteryMixin>();

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isFileSource
      ? false
      : isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo =>
      isFileSource ? false : plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late bool isExpanding = false;
  late bool isCollapsing = false;

  late double minVideoHeight;
  late double maxVideoHeight;
  late double videoHeight;
  late double animHeight;

  // TV 起播先保持全屏；只有实际加载元数据确认竖屏后才展出侧栏。
  // 用户手动切换或返回恢复后，不再由加载结果覆盖当前状态。
  bool _tvLayoutPending = false;
  StreamSubscription<bool>? _tvFullScreenSub;
  StreamSubscription<TvMedia3?>? _tvNativeSub;
  TvMedia3? _tvWatchedNative;
  bool _tvWaitNativeReset = false;

  void startTvPlaybackLayout() {
    if (!isTelevision) return;
    _stopTvLayoutWatch();
    _tvLayoutPending = true;
    if (!isFullScreen) plPlayerController.triggerFullScreen(status: true);
    _tvFullScreenSub = plPlayerController.isFullScreen.listen(
      (fullScreen) {
        if (!fullScreen) stopTvPlaybackLayout();
      },
    );
    _tvNativeSub = plPlayerController.nativeVideo.listen(_watchTvNative);
    _watchTvNative(plPlayerController.nativeVideo.value);
  }

  void stopTvPlaybackLayout() {
    _tvLayoutPending = false;
    _stopTvLayoutWatch();
  }

  void _stopTvLayoutWatch() {
    _tvFullScreenSub?.cancel();
    _tvFullScreenSub = null;
    _tvNativeSub?.cancel();
    _tvNativeSub = null;
    _tvWatchedNative?.output.removeListener(_onTvNativeOutput);
    _tvWatchedNative = null;
    _tvWaitNativeReset = false;
  }

  void _watchTvNative(TvMedia3? native) {
    if (identical(native, _tvWatchedNative)) return;
    _tvWatchedNative?.output.removeListener(_onTvNativeOutput);
    _tvWatchedNative = native;
    if (native == null) {
      _tvWaitNativeReset = false;
      return;
    }
    // 复用的共享播放器仍保留上一个视频的尺寸，等待下一次 start 清空输出。
    _tvWaitNativeReset = native.output.value.$1 != null;
    native.output.addListener(_onTvNativeOutput);
    if (!_tvWaitNativeReset) _onTvNativeOutput();
  }

  void _onTvNativeOutput() {
    final native = _tvWatchedNative;
    if (native == null || !_tvLayoutPending || !_ownsPlayer) return;
    final ratio = native.output.value.$1;
    if (ratio == null) {
      _tvWaitNativeReset = false;
      return;
    }
    if (_tvWaitNativeReset) return;
    final width = native.state.width;
    final height = native.state.height;
    if (width > 0 && height > 0) {
      _confirmTvLoadedSize(width, height);
    }
  }

  void _confirmTvLoadedSize(int width, int height) {
    if (!isTelevision || width <= 0 || height <= 0) return;
    final portrait = height > width;
    if (isVertical.value != portrait) {
      isVertical.value = portrait;
      plPlayerController.isVertical = portrait;
    }
    if (!_tvLayoutPending) return;
    _tvLayoutPending = false;
    _stopTvLayoutWatch();
    if (portrait) {
      plPlayerController.triggerFullScreen(status: false);
    }
  }

  AnimationController? animController;
  AnimationController get animationController =>
      animController ??= (AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_animListener));

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void _animListener() {
    if (animationController.isForwardOrCompleted) {
      _calcAnimHeight();
      refreshPage();
    }
  }

  void _calcAnimHeight() {
    if (isExpanding) {
      animHeight = clampDouble(
        videoHeight * animationController.value,
        kToolbarHeight,
        videoHeight,
      );
    } else if (isCollapsing) {
      animHeight = clampDouble(
        maxVideoHeight -
            (maxVideoHeight - minVideoHeight) * animationController.value,
        minVideoHeight,
        maxVideoHeight,
      );
    }
  }

  void animToTop() {
    scrollKey.currentState?.animToTop();
  }

  bool _needAnimOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      var width = firstVideo.width;
      var height = firstVideo.height;
      if (width == null || height == null) {
        if (isUgc && !isFileSource) {
          final cid = this.cid.value;
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid,
          );
          if (part != null) {
            final dimension = part.dimension!;
            width = dimension.width!;
            height = dimension.height!;
          } else {
            return;
          }
        } else {
          return;
        }
      }
      final isVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.isVertical.value != isVertical) {
          this.isVertical.value = isVertical;
          _needAnimOnDimensionChanged(isVertical);
        }
        return;
      }
      if (this.isVertical.value != isVertical) {
        this.isVertical.value = isVertical;
        double videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.videoHeight != videoHeight) {
          if (videoHeight > this.videoHeight) {
            // current minVideoHeight
            if (_needAnimOnDimensionChanged(isVertical)) {
              isExpanding = true;
              animationController.forward(
                from: (minVideoHeight - scrollCtr.offset) / maxVideoHeight,
              );
            }
            this.videoHeight = maxVideoHeight;
          } else {
            // current maxVideoHeight
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            double minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              this.videoHeight = minVideoHeight;
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(from: 1);
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              // expand
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(
                  from: currentHeight / minVideoHeight,
                );
              }
              this.videoHeight = minVideoHeight;
            } else {
              // collapse
              if (_needAnimOnDimensionChanged(isVertical)) {
                isCollapsing = true;
                animationController.forward(
                  from: scrollCtr.offset / (maxVideoHeight - minVideoHeight),
                );
              }
              this.videoHeight = minVideoHeight;
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0) {
          isExpanding = true;
          animationController.forward(from: 1 - scrollCtr.offset / videoHeight);
        }
      }
    } catch (_) {}
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  late final watchProgress = GStorage.watchProgress;
  void cacheLocalProgress() {
    if (plPlayerController.playerStatus.isCompleted) {
      watchProgress.put(cid.value.toString(), entry.totalTimeMilli);
    } else if (playedTime case final playedTime?) {
      watchProgress.put(cid.value.toString(), playedTime.inMilliseconds);
    }
  }

  void _initLocalSkipIfNeeded() {
    if (plPlayerController.enableBlock) {
      resetBlock();
      if (entry.segments case final list? when list.isNotEmpty) {
        handleSBData(list);
      }
    }
  }

  void initFileSource(BiliDownloadEntryInfo entry) {
    this.entry = entry;
    // block
    _initLocalSkipIfNeeded();
    // viewPoint
    if (plPlayerController.showViewPoints) {
      final viewPoints = entry.viewPoints;
      if (viewPoints != null && viewPoints.isNotEmpty) {
        try {
          final duration = (entry.totalTimeMilli / 1000);
          viewPointList.value = viewPoints
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      }
    }
    // subtitle
    final subtitles = entry.subtitles;
    if (subtitles != null && subtitles.isNotEmpty) {
      this.subtitles.assignAll(subtitles);
      vttSubtitlesIndex.value = 0;
    }
    // volume
    volume = entry.volume;
    firstVideo = VideoItem(
      id: entry.preferedVideoQuality,
      quality: VideoQuality.fromCode(entry.preferedVideoQuality),
      width: entry.ep?.width ?? entry.pageData?.width ?? 1,
      height: entry.ep?.height ?? entry.pageData?.height ?? 1,
    );
    if (watchProgress.get(cid.value.toString()) case final int progress?) {
      if (progress >= entry.totalTimeMilli - 400) {
        defaultST = Duration.zero;
      } else {
        defaultST = Duration(milliseconds: progress);
      }
    } else {
      defaultST = Duration.zero;
    }
    data = PlayUrlModel(timeLength: entry.totalTimeMilli);
    if (isTelevision) {
      _resumeFromHistory = data.hasResumePosition(
        cid.value,
        historyMs: defaultST?.inMilliseconds,
      );
      if (!_resumeFromHistory) defaultST = Duration.zero;
    }
    _setVideoHeight();
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);

    sourceType = args['sourceType'] ?? SourceType.normal;
    isFileSource = sourceType == SourceType.file;
    isPlayAll = sourceType != SourceType.normal && !isFileSource;
    if (isFileSource) {
      initFileSource(args['entry']);
    } else if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _mediaDesc = args['desc'];
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
  }) async {
    final count = args['count'];
    if (!isReverse && count != null && mediaList.length >= count) {
      return;
    }
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      oid: isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _mediaDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode) {
          try {
            ugcIntroCtr.onChangeEpisode(episode);
          } catch (_) {}
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        desc: _mediaDesc,
        onReverse: () {
          _mediaDesc = !_mediaDesc;
          getMediaList(isReverse: true);
        },
        loadPrevious: args['isContinuePlaying'] == true
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete:
            sourceType == SourceType.watchLater ||
                (sourceType == SourceType.fav && args['isOwner'] == true)
            ? (item, index) async {
                if (sourceType == SourceType.watchLater) {
                  final res = await UserHttp.toViewDel(aids: item.aid!);
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                  }
                } else {
                  final res = await FavHttp.favVideo(
                    resources: '${item.aid}:${item.type}',
                    delIds: '${args['mediaId']}',
                  );
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                    SmartDialog.showToast(
                      trUi('取消收藏', 'Remove from favorites'),
                    );
                  } else {
                    res.toast();
                  }
                }
              }
            : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      (!horizontalScreen && !isPortrait) || plPlayerController.isDesktopPip;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  Playback? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  Future<void> seekTo(Duration duration) => plPlayerController.seekTo(duration);

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(-1.0, 0.0),
            end: Offset.zero,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                onRemoveItem(listData.indexOf(item), item);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: item is SegmentModel
                  ? trUi(
                      '跳过: ${item.segmentType.shortTitle}',
                      'Skip: ${playerLabel(item.segmentType.shortTitle)}',
                    )
                  : trUi(
                      '上次看到第${(item as int) + 1}P，点击跳转',
                      'Last watched part ${item + 1}. Jump there?',
                    ),
              onTap: (_) {
                if (item is int) {
                  try {
                    final part = ugcIntroCtr.videoDetail.value.pages![item];
                    ugcIntroCtr.onChangeEpisode(part);
                    SmartDialog.showToast(
                      trUi('已跳至第${item + 1}P', 'Jumped to part ${item + 1}'),
                    );
                  } catch (e) {
                    if (kDebugMode) debugPrint('$e');
                    SmartDialog.showToast(
                      trUi('跳转失败', 'Could not jump to part'),
                    );
                  }
                  onRemoveItem(listData.indexOf(item), item);
                } else if (item is SegmentModel) {
                  onSkip(item);
                  onRemoveItem(listData.indexOf(item), item);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  ({int mode, int fontSize, Color color})? dmConfig;
  String? savedDanmaku;

  /// 发送弹幕
  Future<void> showShootDanmakuSheet() async {
    if (plPlayerController.dmState.contains(cid.value)) {
      SmartDialog.showToast(trUi('UP主已关闭弹幕', 'The creator disabled danmaku'));
      return;
    }
    final isPlaying =
        _autoPlay.value && plPlayerController.playerStatus.isPlaying;
    if (isPlaying) {
      await plPlayerController.pause();
    }
    await Get.key.currentState!.push(
      PublishRoute(
        pageBuilder: (buildContext, animation, secondaryAnimation) {
          final child = SendDanmakuPanel(
            cid: cid.value,
            bvid: bvid,
            progress: plPlayerController.positionInMilliseconds,
            initialValue: savedDanmaku,
            onSave: (danmaku) => savedDanmaku = danmaku,
            onSuccess: (danmakuModel) {
              savedDanmaku = null;
              plPlayerController.danmakuController?.addDanmaku(danmakuModel);
            },
            dmConfig: dmConfig,
            onSaveDmConfig: (dmConfig) => this.dmConfig = dmConfig,
          );
          if (plPlayerController.darkVideoPage) {
            return Theme(data: ThemeUtils.darkTheme, child: child);
          }
          return child;
        },
      ),
    );
    if (isPlaying) {
      plPlayerController.play();
    }
  }

  VideoItem findVideoByQa(int qa, {bool setCodecs = false}) {
    if (isTelevision) {
      final video = _tvQuality.selectVideo(data.dash!.video!, quality: qa);
      if (setCodecs) {
        currentDecodeFormats = VideoDecodeFormatType.fromString(video.codecs!);
      }
      return video;
    }

    /// 根据currentVideoQa和currentDecodeFormats 重新设置videoUrl
    final videoList = data.dash!.video!.where((i) => i.id == qa).toList();

    final currentCodes = currentDecodeFormats.codes;
    VideoItem? bestVideo;
    int bestIndex = preferCodecs.length;
    for (final video in videoList) {
      final codecs = video.codecs!;
      if (currentCodes.any(codecs.startsWith)) {
        return video;
      }
      for (int i = 0; i < bestIndex; i++) {
        if (preferCodecs[i].codes.any(codecs.startsWith)) {
          bestIndex = i;
          bestVideo = video;
          break;
        }
      }
    }

    if (setCodecs) {
      if (bestIndex < preferCodecs.length) {
        currentDecodeFormats = preferCodecs[bestIndex];
      } else {
        currentDecodeFormats = VideoDecodeFormatType.fromString(
          videoList.first.codecs!,
        );
      }
    }

    return bestVideo ?? videoList.first;
  }

  void _applyTvTracks(Dash dash) {
    firstVideo = _tvQuality.selectVideo(dash.video!);
    plPlayerController.logTvPlayback(
      trUi(
        '片源 ${firstVideo.width}×${firstVideo.height} '
            '${firstVideo.frameRate} fps · ${firstVideo.codecs}',
        'Source ${firstVideo.width}×${firstVideo.height} '
            '${firstVideo.frameRate} fps · ${firstVideo.codecs}',
      ),
    );
    currentDecodeFormats = VideoDecodeFormatType.fromString(firstVideo.codecs!);
    videoUrl = Pref.tvParallelCdn
        ? VideoUtils.tvDashVideoUrl(firstVideo.playUrls, VideoUtils.cdnService)
        : VideoUtils.getCdnUrl(firstVideo.playUrls);
    final audio = _tvQuality.selectAudio(
      dash.audio,
      preferDolby: Pref.tvPreferSurround,
    );
    currentAudioQa = audio == null ? null : AudioQuality.fromCode(audio.id);
    audioUrl = audio == null
        ? ''
        : VideoUtils.getCdnUrl(audio.playUrls, isAudio: true);
    currentVideoQa.value = firstVideo.quality;
    _setVideoHeight();
  }

  /// 更新画质、音质
  void updatePlayer({
    TvVideoQuality? tvQuality,
    VideoDecodeFormatType? tvCodec,
  }) {
    final currentVideoQa = this.currentVideoQa.value;
    if (currentVideoQa == null) return;
    _resumeFromHistory = false;
    _autoPlay.value = true;
    playedTime = plPlayerController.videoPlayerController?.state.position;
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;

    if (isTelevision) {
      _tvQuality.change(
        playing: firstVideo,
        videoId: tvQuality?.id ?? currentVideoQa.code,
        quality: tvQuality,
        audioId: currentAudioQa?.code,
        codec: tvCodec ?? currentDecodeFormats,
      );
      _applyTvTracks(data.dash!);
      playerInit();
      return;
    }

    firstVideo = findVideoByQa(currentVideoQa.code, setCodecs: true);
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

    /// 根据currentAudioQa 重新设置audioUrl
    if (currentAudioQa != null) {
      final firstAudio = data.dash!.audio!.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => data.dash!.audio!.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }

    playerInit();
  }

  Future<void>? initPlayerIfNeeded(bool autoFullScreenFlag) {
    if (!_ownsPlayer) return null;
    if (_autoPlay.value ||
        (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
            (isFileSource
                ? true
                : videoPlayerKey.currentState?.mounted == true)) {
      return playerInit(
        autoFullScreenFlag:
            !isTelevision && autoFullScreenFlag && _autoPlay.value,
      );
    }
    return null;
  }

  Future<void> playerInit({
    bool? autoplay,
    bool autoFullScreenFlag = false,
    bool restoreEndScreen = false,
  }) async {
    if (!_ownsPlayer) return;
    final generation = _sourceGeneration;
    Duration? seek = defaultST ?? playedTime;
    final resumeFromHistory = _resumeFromHistory && defaultST != null;
    _resumeFromHistory = false;
    if (seek == .zero) seek = null;
    seek ??= getFirstSegment();
    final fallback = isTelevision && !isFileSource
        ? TvQualitySession.fallbackAudio(data.dash?.audio, currentAudioQa?.code)
        : null;
    await plPlayerController.setDataSource(
      isFileSource
          ? FileSource(
              dir: args['dirPath'],
              typeTag: entry.typeTag!,
              isMp4: entry.mediaType == 1,
              hasDashAudio: entry.hasDashAudio,
            )
          : NetworkSource(
              videoSource: videoUrl!,
              videoBandwidth: data.dash == null ? 0 : firstVideo.bandWidth ?? 0,
              audioSource: audioUrl,
              alternateAudio: isTelevision ? _audioSources() : const [],
              dashBackupUrls: isTelevision && data.dash != null
                  ? _dashBackups(fallback)
                  : const {},
              fallbackAudio: fallback == null
                  ? null
                  : VideoUtils.getCdnUrl(fallback.playUrls, isAudio: true),
              frameRate: VideoUtils.parseFrameRate(firstVideo.frameRate),
              videoCodec: firstVideo.codecs,
              allowTunneling:
                  (firstVideo.quality == VideoQuality.dolbyVision &&
                      (currentAudioQa == AudioQuality.dolby_30250 ||
                          currentAudioQa == AudioQuality.dolby_30255)) ||
                  (firstVideo.quality == VideoQuality.super4K &&
                      currentDecodeFormats == VideoDecodeFormatType.HEVC &&
                      currentAudioQa == AudioQuality.k192),
              segments:
                  isTelevision &&
                      data.dash == null &&
                      (data.durl?.length ?? 0) > 1
                  ? [
                      for (final segment in data.durl!)
                        {
                          'url': VideoUtils.getCdnUrl(segment.playUrls),
                          'duration': segment.length!,
                        },
                    ]
                  : null,
            ),
      seekTo: restoreEndScreen ? Duration.zero : seek,
      resumeFromHistory: !restoreEndScreen && resumeFromHistory,
      duration: data.timeLength == null
          ? null
          : Duration(milliseconds: data.timeLength!),
      isVertical: isVertical.value,
      aid: aid,
      bvid: bvid,
      cid: cid.value,
      autoplay: autoplay ?? _autoPlay.value,
      epid: isUgc ? null : epId,
      seasonId: isUgc ? null : seasonId,
      pgcType: isUgc ? null : pgcType,
      videoType: videoType,
      onInit: () {
        if (isClosed || generation != _sourceGeneration || !_ownsPlayer) return;
        videoState.value = true;
        setSubtitle(vttSubtitlesIndex.value);
      },
      width: firstVideo.width,
      height: firstVideo.height,
      volume: volume,
      autoFullScreenFlag: autoFullScreenFlag,
      rotate: _rotate,
    );

    if (isClosed || generation != _sourceGeneration || !_ownsPlayer) return;

    if (plPlayerController.enableBlock) {
      initSkip();
    }

    if (!isFileSource) {
      if (vttSubtitlesIndex.value == -1) {
        _queryPlayInfo();
      }

      if (plPlayerController.showDmChart && dmTrend.value == null) {
        _getDmTrend();
      }
    }

    defaultST = null;
  }

  bool isQuerying = false;
  int _sourceGeneration = 0;
  bool _tvRoutePopped = false;
  bool tvCovered = false;
  bool get _ownsPlayer => !isTelevision || (!tvCovered && !_tvRoutePopped);

  void retireTvRoute() {
    stopTvPlaybackLayout();
    _tvRoutePopped = true;
    _sourceGeneration++;
    cancelBlockListener();
  }

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  final _dubTracks = <String, List<AudioItem>>{};
  final _dubUrls = <String, String>{};
  final _dubQualities = <String, AudioQuality>{};
  bool _switchingDub = false;

  Future<void> _prepareDubs(PlayUrlModel model, int generation) async {
    final original = model.dash?.audio;
    final items = model.language?.items;
    if (original == null ||
        original.isEmpty ||
        items == null ||
        !isLoginVideo) {
      return;
    }
    final current = model.curLanguage ?? '';
    final codes = {for (final item in items) item.lang?.trim() ?? '', ''}
      ..remove(current);
    final tracks = <String, List<AudioItem>>{current: original};
    await Future.wait(
      codes.map((code) async {
        try {
          final result = await _getVideoUrl(
            VideoQuality.hdrVivid.code,
            language: code,
          );
          if (result case Success(:final response)) {
            if ((response.curLanguage ?? '') != code || response.dash == null) {
              return;
            }
            VideoUtils.prepareTvDash(response, tvCodecOrder);
            final audio = response.dash?.audio;
            if (audio != null && audio.isNotEmpty) tracks[code] = audio;
          }
        } on Exception {
          // An unavailable optional dub must not prevent original playback.
        }
      }),
    ).timeout(const Duration(seconds: 4), onTimeout: () => []);
    if (isClosed || generation != _sourceGeneration) return;
    _dubTracks
      ..clear()
      ..addAll(tracks);
  }

  Map<String, List<String>> _dashBackups(AudioItem? fallback) {
    final tracks = <String, List<String>>{};
    if (firstVideo.playUrls.contains(videoUrl) ||
        videoUrl == VideoUtils.getCdnUrl(firstVideo.playUrls)) {
      tracks[videoUrl!] = firstVideo.playUrls.toList();
    }
    final selected = {audioUrl, ..._dubUrls.values};
    if (fallback != null) {
      selected.add(VideoUtils.getCdnUrl(fallback.playUrls, isAudio: true));
    }
    for (final track in [
      ...?data.dash?.audio,
      ..._dubTracks.values.expand((tracks) => tracks),
    ]) {
      final urls = track.playUrls.toList();
      if (urls.isEmpty) continue;
      final primary = VideoUtils.getCdnUrl(urls, isAudio: true);
      if (selected.contains(primary)) tracks[primary] = urls;
    }
    return tracks;
  }

  List<String> _audioSources() {
    final current = currLang.value ?? '';
    _dubUrls.clear();
    _dubQualities.clear();
    if (audioUrl == null || currentAudioQa == null || _dubTracks.length < 2) {
      return const [];
    }
    _dubUrls[current] = audioUrl!;
    _dubQualities[current] = currentAudioQa!;
    for (final entry in _dubTracks.entries) {
      if (entry.key == current) continue;
      final track = entry.value.firstWhere(
        (item) => item.id == currentAudioQa?.code,
        orElse: () => entry.value.first,
      );
      _dubUrls[entry.key] = VideoUtils.getCdnUrl(track.playUrls, isAudio: true);
      _dubQualities[entry.key] = AudioQuality.fromCode(track.id);
    }
    return _dubUrls.values.skip(1).toList();
  }

  void setLanguage(String language) {
    if ((currLang.value ?? '') == language || isClosed || isFileSource) return;
    if (isQuerying) {
      SmartDialog.showToast(
        trUi('正在加载视频，请稍后切换配音', 'Video loading. Try switching audio later.'),
      );
      return;
    }
    if (!isLoginVideo) {
      SmartDialog.showToast(trUi('账号未登录', 'Sign in first'));
      return;
    }
    if (!isTelevision) {
      queryVideoUrl(fromReset: true, language: language);
      return;
    }
    if (!_switchingDub) unawaited(_selectDub(language));
  }

  Future<void> _selectDub(String language) async {
    final player = plPlayerController.videoPlayerController;
    final index = _dubUrls.keys.toList().indexOf(language);
    final tracks = _dubTracks[language];
    if (player is! TvMedia3 || index < 0 || tracks == null) {
      SmartDialog.showToast(
        trUi('该配音暂不可用', 'This audio track is temporarily unavailable'),
      );
      return;
    }
    final generation = _sourceGeneration;
    _switchingDub = true;
    try {
      final selected = await player.selectAudioTrack(index);
      if (isClosed ||
          generation != _sourceGeneration ||
          player != plPlayerController.videoPlayerController) {
        return;
      }
      if (!selected) {
        SmartDialog.showToast(
          trUi('该配音暂不可用', 'This audio track is temporarily unavailable'),
        );
        return;
      }
      data.dash!.audio = tracks;
      audioUrl = _dubUrls[language];
      currentAudioQa = _dubQualities[language];
      data.curLanguage = language;
      currLang.value = language;
    } finally {
      if (generation == _sourceGeneration) _switchingDub = false;
    }
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(
    int quality, {
    String? language,
  }) {
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: language ?? currLang.value,
      voiceBalance: plPlayerController.enableAudioNormalization,
    );
  }

  Future<Dash?> _supplementVideoQualities(
    PlayUrlModel data,
    String? language,
  ) async {
    final quality = data.missingVideoQualityBelowHighest;
    if (quality == -1) return null;
    final result = await _getVideoUrl(quality, language: language);
    if (result case Success(:final response)) {
      return response.dash;
    }
    return null;
  }

  Volume? volume;

  // 视频链接
  /// TODO: merge [DownloadHttp.getVideoUrl].
  Future<void> queryVideoUrl({
    bool fromReset = false,
    String? language,
    bool autoFullScreenFlag = false,
  }) async {
    if (isFileSource) {
      return initPlayerIfNeeded(autoFullScreenFlag);
    }
    if (isQuerying) {
      return;
    }
    isQuerying = true;
    final generation = _sourceGeneration;
    try {
      await _queryVideoUrl(fromReset, autoFullScreenFlag, generation, language);
    } finally {
      if (generation == _sourceGeneration) isQuerying = false;
    }
  }

  @pragma('vm:prefer-inline')
  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    int generation,
    String? language,
  ) async {
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    if (!isTelevision && (PlatformUtils.isMobile || Platform.isLinux)) {
      final isWiFi = await ConnectivityUtils.isWiFi;
      if (plPlayerController.cacheVideoQa == null) {
        plPlayerController
          ..cacheVideoQa = isWiFi
              ? Pref.defaultVideoQa
              : Pref.defaultVideoQaCellular
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    final timing = isTelevision ? (Stopwatch()..start()) : null;
    final result = await _getVideoUrl(
      VideoQuality.hdrVivid.code,
      language: language,
    );
    if (isClosed || generation != _sourceGeneration) return;
    if (timing != null && _ownsPlayer) {
      plPlayerController.tvPlaybackLog.clear();
      plPlayerController.logTvPlayback(
        trUi(
          '取流 ${timing.elapsedMilliseconds} ms',
          'Stream fetched in ${timing.elapsedMilliseconds} ms',
        ),
      );
    }

    if (result case Success(:final response)) {
      if (response.dash != null) {
        final supplement = await _supplementVideoQualities(response, language);
        if (timing != null) {
          plPlayerController.logTvPlayback(
            trUi(
              '画质列表就绪 ${timing.elapsedMilliseconds} ms',
              'Quality options ready in ${timing.elapsedMilliseconds} ms',
            ),
          );
        }
        if (isClosed || generation != _sourceGeneration) return;
        if (isTelevision) {
          VideoUtils.prepareTvDash(
            response,
            tvCodecOrder,
            supplement: supplement,
          );
          await VideoUtils.filterTvHdr(
            response,
            TvMedia3.hdrSupport,
            enabled: Pref.tvEnableHdr,
          );
          if (isClosed || generation != _sourceGeneration) return;
          if (response.dash!.video!.isEmpty &&
              (response.durl?.isEmpty ?? true)) {
            // Some manifests contain just the requested HDR rendition.
            final fallback = await _getVideoUrl(
              VideoQuality.super4K.code,
              language: language,
            );
            if (isClosed || generation != _sourceGeneration) return;
            if (fallback case Success(response: final sdr)) {
              VideoUtils.prepareTvDash(
                response,
                tvCodecOrder,
                supplement: sdr.dash,
              );
              await VideoUtils.filterTvHdr(
                response,
                TvMedia3.hdrSupport,
                enabled: false,
              );
              if (isClosed || generation != _sourceGeneration) return;
              response
                ..durl = sdr.durl
                ..quality = sdr.quality;
            }
          }
          final videos = response.dash!.video!;
          if (videos.isEmpty) {
            response.dash = null;
          } else {
            await VideoUtils.checkTvDecoderRates(
              videos,
              TvMedia3.decoderRates,
              preferences: Pref.tvResolutionCodecs,
            );
            if (isClosed || generation != _sourceGeneration) return;
          }
        } else if (supplement != null) {
          response.dash!.video!.merge(supplement.video);
        }
      }
      if (isTelevision) {
        _dubTracks.clear();
        await _prepareDubs(response, generation);
        if (isClosed || generation != _sourceGeneration) return;
      }
      data = response;

      languages.value =
          data.language?.items ?? (language == null ? null : languages.value);
      currLang.value = data.curLanguage;

      volume = data.volume;

      _resumeFromHistory = false;
      if (!fromReset) {
        final progress = args.remove('progress') as int?;
        final fromHistory = args.remove('fromHistory') == true;
        if (progress != null && (!isTelevision || !fromHistory)) {
          defaultST = Duration(milliseconds: progress);
        } else {
          _resumeFromHistory = data.hasResumePosition(
            cid.value,
            historyMs: progress,
          );
          defaultST = isTelevision && !_resumeFromHistory
              ? Duration.zero
              : Duration(milliseconds: progress ?? data.lastPlayTime);
        }
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          trUi('该视频为专属视频，仅提供试看', 'Exclusive video. Preview only.'),
          displayTime: const Duration(seconds: 3),
        );
      }
      final dash = data.dash;
      if (dash == null) {
        if (isTelevision) {
          currentAudioQa = null;
          VideoUtils.prepareTvDurl(data);
        }
        if (data.durl case final durl? when durl.isNotEmpty) {
          // it will cause all files to be opened simultaneously
          if (durl.length > 1 && !isTelevision) {
            // TODO: refa
            final sb = StringBuffer('edl://!no_chapters;');
            for (var i in durl) {
              final video = VideoUtils.getCdnUrl(i.playUrls);
              sb.write('%${video.length}%$video,length=${i.length! / 1000};');
            }
            videoUrl = sb.toString();
          } else {
            videoUrl = VideoUtils.getCdnUrl(durl.first.playUrls);
          }

          audioUrl = '';

          // 实际为FLV/MP4格式，但已被淘汰，这里仅做兜底处理
          final videoQuality = VideoQuality.fromFormat(
            data.quality!,
            data.supportFormats,
          );
          firstVideo = VideoItem(
            id: data.quality!,
            baseUrl: videoUrl,
            codecs: 'avc1',
            quality: videoQuality,
          );
          _setVideoHeight();
          currentDecodeFormats = VideoDecodeFormatType.AVC;
          currentVideoQa.value = videoQuality;
          await initPlayerIfNeeded(autoFullScreenFlag);
          return;
        } else {
          SmartDialog.showToast(trUi('视频资源不存在', 'Video unavailable'));
          _autoPlay.value = false;
          videoState.value = false;
          if (!isTelevision && plPlayerController.isFullScreen.value) {
            plPlayerController.triggerFullScreen(status: false);
          }
          return;
        }
      }

      final video = dash.video;
      if (video == null || video.isEmpty) {
        Utils.reportError(
          'null or empty dash video:\n'
          'bvid: $bvid, cid: $cid, seasonId: $seasonId, epId: $epId, '
          'videoType: $_actualVideoType',
        );
        return;
      }
      if (isTelevision) {
        _applyTvTracks(dash);
        await initPlayerIfNeeded(autoFullScreenFlag);
        return;
      }
      final cacheVideoQa = plPlayerController.cacheVideoQa!;
      final (
        int targetQuality,
        FormatItem targetFormat,
        VideoDecodeFormatType targetDecode,
        VideoItem targetVideo,
      ) = VideoUtils.findTargetVideo(
        video,
        cacheVideoQa,
        response.acceptQuality,
        response.supportFormats!,
        preferCodecs,
      );
      firstVideo = targetVideo;
      currentDecodeFormats = targetDecode;
      currentVideoQa.value = VideoQuality.fromCode(targetQuality);
      _setVideoHeight();
      videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

      AudioItem? firstAudio;
      final audioList = dash.audio;
      if (audioList != null && audioList.isNotEmpty) {
        firstAudio = VideoUtils.findTargetAudio(
          audioList,
          plPlayerController.cacheAudioQa,
        );
        audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
        currentAudioQa = AudioQuality.fromCode(firstAudio.id);
      } else {
        audioUrl = '';
      }
      await initPlayerIfNeeded(autoFullScreenFlag);
    } else {
      if (language != null && isTelevision) {
        result.toast();
        return;
      }
      _autoPlay.value = false;
      videoState.value = false;
      if (!isTelevision && plPlayerController.isFullScreen.value) {
        plPlayerController.triggerFullScreen(status: false);
      }
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(
        PostSegmentModel(
          segment: Pair(
            first: 0,
            second: plPlayerController.positionInMilliseconds / 1000,
          ),
          category: SegmentType.sponsor,
          actionType: ActionType.skip,
        ),
      );
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  late final showVP = true.obs;
  late final viewPointList = <ViewPointSegment>[].obs;

  final RxList<Subtitle> subtitles = RxList<Subtitle>();
  final Map<int, SubtitleData> vttSubtitles = {};
  final _tvSubtitles = TvSubtitleTimeline();
  RxInt get vttSubtitlesIndex => _tvSubtitles.primaryIndex;
  RxInt get tvSecondarySubtitleIndex => _tvSubtitles.secondaryIndex;
  final tvSubtitleText = ''.obs;
  int get _subtitleRequest => _tvSubtitles._primaryRequest;

  void _clearTvSubtitle({int primaryIndex = -1}) {
    _tvSubtitles.reset(primaryIndex: primaryIndex);
    plPlayerController.removePositionListener(_updateTvSubtitle);
    tvSubtitleText.value = '';
  }

  void _syncTvSubtitle() {
    if (!_tvSubtitles.active) {
      plPlayerController.removePositionListener(_updateTvSubtitle);
      tvSubtitleText.value = '';
      return;
    }
    plPlayerController.addPositionListener(_updateTvSubtitle);
    _updateTvSubtitle(
      Duration(milliseconds: plPlayerController.positionInMilliseconds),
    );
  }

  void _updateTvSubtitle(Duration position) {
    if (isClosed || plPlayerController.cid != cid.value) return;
    if (player is! TvMedia3) {
      final request = _subtitleRequest;
      scheduleMicrotask(() {
        if (isClosed ||
            request != _subtitleRequest ||
            plPlayerController.cid != cid.value ||
            player is TvMedia3) {
          return;
        }
        setSubtitle(vttSubtitlesIndex.value);
      });
      return;
    }
    tvSubtitleText.value = _tvSubtitles.at(position.inMilliseconds);
  }

  Future<SubtitleData?> loadFileSubtitle({
    required String path,
    required String fileName,
    int? cacheIndex,
    bool Function()? stale,
  }) async {
    SubtitleData? data;
    final index = cacheIndex ?? subtitles.length;
    final generation = _sourceGeneration;
    if (SubtitleUtils.isJson(fileName)) {
      final file = File(path);
      final stream = file.openRead().transform(utf8.decoder);
      final buffer = StringBuffer();
      await for (final chunk in stream) {
        if (isClosed) return null;
        buffer.write(chunk);
      }
      if (isClosed) return null;
      String sub = buffer.toString();
      sub = await compute<List, String>(
        SubtitleUtils.json2Vtt,
        jsonDecode(sub)['body'],
      );
      if (isClosed ||
          generation != _sourceGeneration ||
          stale?.call() == true) {
        return null;
      }
      data = (isData: true, id: sub);
    } else {
      data = (isData: false, id: path);
    }
    vttSubtitles[index] = data;
    return data;
  }

  Future<SubtitleData?> _loadSubtitle(int index, bool Function() stale) async {
    final rawSub = subtitles[index - 1];
    var subtitle = vttSubtitles[index - 1];
    if (subtitle == null) {
      if (rawSub is LocalSubtitle) {
        subtitle = await loadFileSubtitle(
          path: rawSub.path,
          fileName: PathUtils.subtitleExt,
          cacheIndex: index - 1,
          stale: stale,
        );
      } else {
        final url = rawSub.subtitleUrl;
        if (url == null || url.isEmpty) return null;
        final String? result;
        try {
          result = await VideoHttp.getSubtitles(url);
        } catch (error) {
          if (!stale()) {
            SmartDialog.showToast(trUi('字幕加载失败', 'Could not load subtitles'));
          }
          return null;
        }
        if (stale()) return null;
        if (result == null) {
          SmartDialog.showToast(trUi('字幕加载失败', 'Could not load subtitles'));
          return null;
        }
        subtitle = (isData: true, id: result);
        vttSubtitles[index - 1] = subtitle;
      }
    }
    return subtitle;
  }

  Future<void> setSecondarySubtitle(int index) async {
    if (isClosed || index < 0 || player is! TvMedia3) return;
    await _selectTvSubtitle(index, secondary: true);
  }

  Future<void> _selectTvSubtitle(int index, {required bool secondary}) async {
    if (isClosed || index > subtitles.length) return;
    final changed = await _tvSubtitles.select(
      index,
      secondary: secondary,
      load: (stale) => _loadSubtitle(index, stale),
    );
    if (isClosed || !changed) return;
    if (player is! TvMedia3) {
      await setSubtitle(vttSubtitlesIndex.value);
      return;
    }
    _syncTvSubtitle();
  }

  Future<void> setSubtitle(int index) async {
    if (isClosed || index > subtitles.length) return;
    if (player is TvMedia3) {
      await _selectTvSubtitle(index, secondary: false);
      return;
    }

    _clearTvSubtitle(primaryIndex: vttSubtitlesIndex.value);
    final request = _subtitleRequest;
    bool stale() => isClosed || request != _subtitleRequest;
    if (index <= 0) {
      if (player case final LegacyPlayback legacy when !tvBuild) {
        await legacy.native.setSubtitleTrack(.no());
      }
      if (!stale()) vttSubtitlesIndex.value = index;
      return;
    }
    final rawSub = subtitles[index - 1];
    final subtitle = await _loadSubtitle(index, stale);
    if (stale() || subtitle == null) return;
    if (player is TvMedia3) {
      await _selectTvSubtitle(index, secondary: false);
      return;
    }
    String subUri = subtitle.id;
    if (subtitle.isData) {
      subUri = 'memory://$subUri';
    }
    if (player case final LegacyPlayback legacy when !tvBuild) {
      await legacy.native.setSubtitleTrack(
        SubtitleTrack(subUri, rawSub.lanDoc, rawSub.lan, uri: true),
      );
    }
    if (!stale()) vttSubtitlesIndex.value = index;
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;

  Future<void> getSteinEdgeInfo([int? edgeId]) async {
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo error: ${res.data['message']}');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo: $e');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  Future<void> _queryPlayInfo() async {
    final generation = _sourceGeneration;
    _clearTvSubtitle(primaryIndex: 0);
    vttSubtitles.clear();
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    final res = await VideoHttp.playInfo(
      bvid: bvid,
      cid: cid.value,
      seasonId: seasonId,
      epId: epId,
    );
    if (isClosed || generation != _sourceGeneration) return;
    if (res case Success(:final response)) {
      if (isTelevision) {
        final url = response.maskUrl;
        if (url != null) {
          plPlayerController.logTvPlayback(
            trUi('片源提供防挡蒙版', 'Danmaku mask available'),
          );
        }
        plPlayerController.tvMask.value = url == null
            ? null
            : (cid: cid.value, url: url);
      }
      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if (ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('handle stein: $e');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (plPlayerController.showViewPoints &&
          response.viewPoints?.firstOrNull?.type == 2) {
        try {
          final duration = (data.timeLength! / 1000);
          viewPointList.value = response.viewPoints!
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {}
      }

      if (isClosed || generation != _sourceGeneration) return;
      if (response.subtitle?.subtitles case final sub? when (sub.isNotEmpty)) {
        _setSubtitle(sub);
      } else if (!Accounts.main.isLogin) {
        final res = await DmGrpc.dmView(aid, cid.value);
        if (isClosed || generation != _sourceGeneration) return;
        if (res case Success(:final response)) {
          if (DmGrpc.dmViewToSubtitle(response) case final sub?
              when (sub.isNotEmpty)) {
            _setSubtitle(sub);
          }
        } else {
          res.toast();
        }
      }
    }
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    final request = _subtitleRequest;
    subtitles.value = sub;
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await FlutterVolumeController.getVolume() ?? 0.0) <= 0.0)
            ? 1
            : 0,
    };
    if (!isClosed && request == _subtitleRequest) await setSubtitle(idx);
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _mediaDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      );
    }
  }

  void makeHeartBeat() {
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  @override
  void onClose() {
    stopTvPlaybackLayout();
    _clearTvSubtitle();
    cid.close();
    if (isFileSource) {
      cacheLocalProgress();
    }
    introScrollCtr?.dispose();
    introScrollCtr = null;
    tabCtr.dispose();
    _scrollCtr?.dispose();
    animController
      ?..removeListener(_animListener)
      ..dispose();
    subtitles.clear();
    vttSubtitles.clear();
    super.onClose();
  }

  void onReset({bool isStein = false}) {
    if (isTelevision) {
      // Episode changes reuse this route and bypass videoSourceInit.
      if (_ownsPlayer) startTvPlaybackLayout();
      plPlayerController.tvMask.value = null;
      _sourceGeneration++;
      _dubTracks.clear();
      _dubUrls.clear();
      _switchingDub = false;
      isQuerying = false;
      _tvQuality = TvQualitySession();
      currentVideoQa.value = null;
      currentAudioQa = null;
    }
    if (isFileSource) {
      cacheLocalProgress();
    }

    playedTime = null;
    defaultST = null;
    _resumeFromHistory = false;
    videoUrl = null;
    audioUrl = null;

    // danmaku
    savedDanmaku = null;

    // subtitle
    _clearTvSubtitle();
    subtitles.clear();
    vttSubtitles.clear();

    // sponsor block
    if (blockConfig.enableBlock) {
      resetBlock();
    }

    // view point
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }

    // volume
    volume = null;

    if (!isFileSource) {
      // language
      languages.value = null;
      currLang.value = null;

      // dm trend
      if (plPlayerController.showDmChart) {
        dmTrend.value = null;
      }

      // interactive video
      if (!isStein) {
        graphVersion = null;
      }
      steinEdgeInfo = null;
      showSteinEdgeInfo.value = false;
    }
  }

  late final Rx<LoadingState<List<double>>?> dmTrend =
      Rx<LoadingState<List<double>>?>(null);
  late final RxBool showDmTrendChart = true.obs;

  Future<void> _getDmTrend() async {
    dmTrend.value = LoadingState<List<double>>.loading();
    try {
      final res = await Request().get(
        'https://bvc.bilivideo.com/pbp/data',
        queryParameters: {
          'aid': aid,
          'bvid': bvid,
          'cid': cid.value,
          'r': 'loader',
        },
        options: Options(
          headers: {
            'user-agent': BrowserUa.pc,
            'origin': 'https://www.bilibili.com',
            'referer': 'https://www.bilibili.com/video/$bvid',
          },
        ),
      );
      dynamic json;
      try {
        json = (res.data['modules'] as List).first['params']['data'];
      } catch (_) {
        json = res.data;
      }
      final data = PbpData.fromJson(json);
      final stepSec = data.stepSec ?? 0;
      if (stepSec != 0 && data.events?.eDefault?.isNotEmpty == true) {
        dmTrend.value = Success(data.events!.eDefault!);
        return;
      }
      dmTrend.value = const Error(null);
    } catch (e) {
      dmTrend.value = const Error(null);
      if (kDebugMode) debugPrint('_getDmTrend: $e');
    }
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onSkip(item);
          onRemoveItem(listData.indexOf(item), item);
          return true;
        }
      }
    } catch (e, s) {
      Utils.reportError(e, s);
    }
    return false;
  }

  void toAudioPage() {
    int? id;
    int? extraId;
    PlaylistSource from = PlaylistSource.UP_ARCHIVE;
    if (isPlayAll) {
      id = args['mediaId'];
      extraId = sourceType.extraId;
      from = sourceType.playlistSource!;
    } else if (isUgc) {
      try {
        id = ugcIntroCtr.videoDetail.value.ugcSeason?.id;
        if (id != null) {
          extraId = 8;
          from = PlaylistSource.MEDIA_LIST;
        }
      } catch (_) {}
    }
    AudioPage.toAudioPage(
      itemType: 1,
      id: id,
      oid: aid,
      subId: [cid.value],
      from: from,
      heroTag: _autoPlay.value ? heroTag : null,
      start: playedTime,
      audioUrl: audioUrl,
      extraId: extraId,
    );
  }

  Future<void> onDownload(BuildContext context) async {
    VideoDetailData? videoDetail;
    List<ugc.BaseEpisodeItem>? episodes;
    PgcInfoModel? pgcItem;
    if (isUgc) {
      try {
        videoDetail = ugcIntroCtr.videoDetail.value;
        if (videoDetail.ugcSeason?.sections case final sections?) {
          episodes = <ugc.BaseEpisodeItem>[];
          for (final i in sections) {
            if (i.episodes case final e?) {
              episodes.addAll(e);
            }
          }
        } else {
          episodes = videoDetail.pages;
        }
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download ugc: $e\n\n$s');
        }
      }
    } else {
      try {
        pgcItem = pgcIntroCtr.pgcItem;
        episodes = pgcItem.episodes;
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download pgc: $e\n\n$s');
        }
      }
    }
    if (episodes != null && episodes.isNotEmpty) {
      final downloadService = Get.find<DownloadService>();
      await downloadService.waitForInitialization;
      if (!context.mounted) {
        return;
      }
      final Set<int> cidSet = downloadService.downloadList
          .followedBy(downloadService.waitDownloadQueue)
          .map((e) => e.cid)
          .toSet();
      final targetCid = isUgc ? ugcIntroCtr.seasonCid ?? cid.value : cid.value;
      final index = episodes.indexWhere((e) => e.cid == targetCid);

      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: min(640, MediaQuery.shortestSideOf(context)),
        ),
        builder: (context) {
          final maxChildSize =
              PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
              ? 1.0
              : 0.7;
          return DraggableScrollableSheet(
            snap: true,
            expand: false,
            minChildSize: 0,
            snapSizes: [maxChildSize],
            maxChildSize: maxChildSize,
            initialChildSize: maxChildSize,
            builder: (context, scrollController) => DownloadPanel(
              index: index,
              videoDetail: videoDetail,
              pgcItem: pgcItem,
              episodes: episodes!,
              scrollController: scrollController,
              videoDetailController: this,
              heroTag: heroTag,
              ugcIntroController: isUgc ? ugcIntroCtr : null,
              cidSet: cidSet,
            ),
          );
        },
      );
    }
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: Text(trUi('播放地址', 'Stream URL')),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: Text(trUi('确定', 'OK')),
          ),
        ],
      ),
    );
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast(trUi('不支持投屏', 'Casting unavailable'));
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        } else {
          title = Get.find<PgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint(title);
      }
      Get.toNamed(
        '/dlna',
        parameters: {
          'url': url,
          'title': ?title,
        },
      );
    } else {
      res.toast();
    }
  }
}

typedef _TvCue = ({int start, int end, String text});

class TvSubtitleTimeline {
  final primaryIndex = (-1).obs;
  final secondaryIndex = 0.obs;
  _TvSubtitleTrack? _primary;
  _TvSubtitleTrack? _secondary;
  int _primaryRequest = 0;
  int _secondaryRequest = 0;

  bool get active => _primary != null || _secondary != null;

  void reset({int primaryIndex = -1}) {
    _primaryRequest++;
    _secondaryRequest++;
    _primary = null;
    _secondary = null;
    secondaryIndex.value = 0;
    this.primaryIndex.value = primaryIndex;
  }

  Future<bool> select(
    int index, {
    required bool secondary,
    required Future<SubtitleData?> Function(bool Function() stale) load,
  }) async {
    final request = secondary ? ++_secondaryRequest : ++_primaryRequest;
    bool stale() =>
        request != (secondary ? _secondaryRequest : _primaryRequest);

    _TvSubtitleTrack? track;
    if (index > 0 && !(secondary && index == primaryIndex.value)) {
      final data = await load(stale);
      if (stale() || data == null) return false;
      track = await compute(_TvSubtitleTrack.load, data);
      if (stale()) return false;
      if (track == null) {
        SmartDialog.showToast(trUi('字幕加载失败', 'Could not load subtitles'));
        return false;
      }
    }

    // 两个请求可能以任意顺序完成，同一轨道优先作为主字幕。
    if (secondary) {
      _secondary = index == primaryIndex.value ? null : track;
      secondaryIndex.value = _secondary == null ? 0 : index;
    } else {
      _primary = track;
      if (index > 0 && index == secondaryIndex.value) {
        _secondary = null;
        secondaryIndex.value = 0;
      }
      primaryIndex.value = index;
    }
    return true;
  }

  String at(int milliseconds) {
    final primary = _primary?.at(milliseconds) ?? '';
    final secondary = _secondary?.at(milliseconds) ?? '';
    if (primary.isEmpty) return secondary;
    if (secondary.isEmpty || secondary == primary) return primary;
    return '$primary\n$secondary';
  }
}

class _TvSubtitleTrack {
  _TvSubtitleTrack(this._cues) {
    _cues.sort((first, second) => first.start.compareTo(second.start));
    var latestEnd = 0;
    for (final cue in _cues) {
      if (cue.end > latestEnd) latestEnd = cue.end;
      _latestEnds.add(latestEnd);
    }
  }

  final List<_TvCue> _cues;
  final _latestEnds = <int>[];
  static final _timing = RegExp(r'^\s*(\S+)\s+-->\s+(\S+)');
  static final _timestamp = RegExp(
    r'^(?:(\d+):)?(\d{2}):(\d{2})[.,](\d{1,3})$',
  );
  static final _ass = RegExp(
    r'^Dialogue:\s*[^,]*,([^,]+),([^,]+),(?:[^,]*,){6}(.*)$',
  );
  static final _tags = RegExp(
    r'</?(?:b|i|u|c|font|v|lang|ruby|rt)(?:[ .][^>]*)?>|<[\d:.]+>|\{\\[^}]*\}',
    caseSensitive: false,
  );

  static int? _milliseconds(String value) {
    final match = _timestamp.firstMatch(value);
    if (match == null) return null;
    final hours = int.tryParse(match[1] ?? '0');
    if (hours == null) return null;
    final minutes = hours * 60 + int.parse(match[2]!);
    final seconds = minutes * 60 + int.parse(match[3]!);
    return seconds * 1000 + int.parse(match[4]!.padRight(3, '0'));
  }

  static Future<_TvSubtitleTrack?> load(SubtitleData data) async {
    final String source;
    try {
      source = data.isData ? data.id : await File(data.id).readAsString();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    final cues = <_TvCue>[];
    final lines = LineSplitter.split(source).iterator;
    while (lines.moveNext()) {
      final line = lines.current;
      final timing = _timing.firstMatch(line) ?? _ass.firstMatch(line);
      if (timing == null) continue;
      final start = _milliseconds(timing[1]!);
      final end = _milliseconds(timing[2]!);
      if (start == null || end == null || end <= start) continue;
      String text;
      if (timing.groupCount == 3) {
        text = timing[3]!.replaceAll(r'\N', '\n').replaceAll(r'\n', '\n');
      } else {
        final body = <String>[];
        while (lines.moveNext() && lines.current.trim().isNotEmpty) {
          body.add(lines.current);
        }
        text = body.join('\n');
      }
      text = text
          .replaceAll(_tags, '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&')
          .trim();
      if (text.isNotEmpty) cues.add((start: start, end: end, text: text));
    }
    return cues.isEmpty ? null : _TvSubtitleTrack(cues);
  }

  String at(int milliseconds) {
    final first = lowerBound(_latestEnds, milliseconds + 1);
    final active = <String>{};
    for (var index = first; index < _cues.length; index++) {
      final cue = _cues[index];
      if (cue.start > milliseconds) break;
      if (cue.end > milliseconds) active.add(cue.text);
    }
    return active.join('\n');
  }
}
