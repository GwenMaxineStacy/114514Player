import 'package:PiliPlus/plugin/pl_player/legacy_playback.dart';
import 'package:PiliPlus/plugin/pl_player/playback.dart';

import 'dart:async' show Timer;
import 'dart:convert' show utf8;
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/marquee.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/tv_codec.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart'
    show showPlayerVolumeDialog;
import 'package:PiliPlus/pages/setting/widgets/popup_item.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/menu_row.dart';
import 'package:PiliPlus/pages/video/widgets/header_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/player_label.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_playback_info.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart'
    show shutdownTimerService, ShutdownPanel;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_utils.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart'
    show KeyEvent, KeyUpEvent, LogicalKeyboardKey;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide showBottomSheet;

mixin TimeBatteryMixin<T extends StatefulWidget> on State<T> {
  PlPlayerController get plPlayerController;
  late final titleKey = GlobalKey();
  ContextSingleTicker? provider;
  ContextSingleTicker get effectiveProvider => provider ??= ContextSingleTicker(
    context,
    autoStart: () =>
        plPlayerController.showControls.value &&
        !plPlayerController.controlsLock.value,
  );

  bool get isPortrait;
  bool get isFullScreen;
  bool get horizontalScreen;

  Timer? _clock;
  RxString now = ''.obs;

  static final _format = DateFormat('HH:mm');

  @override
  void dispose() {
    stopClock();
    super.dispose();
  }

  void startClock() {
    if (!_showCurrTime) return;
    if (_clock == null) {
      now.value = _format.format(DateTime.now());
      _clock ??= Timer.periodic(const Duration(seconds: 1), (Timer t) {
        if (!mounted) {
          stopClock();
          return;
        }
        now.value = _format.format(DateTime.now());
      });
    }
  }

  void stopClock() {
    _clock?.cancel();
    _clock = null;
  }

  bool _showCurrTime = false;
  void showCurrTimeIfNeeded(bool isFullScreen) {
    _showCurrTime = !isPortrait && (isFullScreen || !horizontalScreen);
    if (!_showCurrTime) {
      stopClock();
    }
  }

  late final _battery = Battery();
  late final RxnInt _batteryLevel = RxnInt();
  late final _showBatteryLevel = Pref.showBatteryLevel;
  void getBatteryLevelIfNeeded() {
    if (!_showCurrTime || !_showBatteryLevel) return;
    EasyThrottle.throttle(
      'getBatteryLevel$hashCode',
      const Duration(seconds: 30),
      () async {
        try {
          _batteryLevel.value = await _battery.batteryLevel;
        } catch (_) {}
      },
    );
  }

  List<Widget>? get timeBatteryWidgets {
    if (_showCurrTime) {
      return [
        if (_showBatteryLevel) ...[
          Obx(
            () {
              final batteryLevel = _batteryLevel.value;
              if (batteryLevel == null) {
                return const SizedBox.shrink();
              }
              return Text(
                '$batteryLevel%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                ),
              );
            },
          ),
          const SizedBox(width: 10),
        ],
        Obx(
          () => Text(
            now.value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
            ),
          ),
        ),
      ];
    }
    return null;
  }
}

class HeaderControl extends StatefulWidget {
  const HeaderControl({
    required this.isPortrait,
    required this.controller,
    required this.videoDetailCtr,
    required this.heroTag,
    super.key,
  });

  final bool isPortrait;
  final PlPlayerController controller;
  final VideoDetailController videoDetailCtr;
  final String heroTag;

  @override
  State<HeaderControl> createState() => HeaderControlState();

  static Future<bool> likeDanmaku(VideoDanmaku extra, int cid) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast(trUi('请先登录', 'Sign in first'));
      return false;
    }
    final isLike = !extra.isLike;
    final res = await DanmakuHttp.danmakuLike(
      isLike: isLike,
      cid: cid,
      id: extra.id,
    );
    if (res.isSuccess) {
      extra.isLike = isLike;
      if (isLike) {
        extra.like++;
      } else {
        extra.like--;
      }
      SmartDialog.showToast(
        trUi('${isLike ? '' : '取消'}点赞成功', isLike ? 'Liked' : 'Like removed'),
      );
      return true;
    } else {
      res.toast();
      if (res case Error(:final code)) {
        if (code == 65006) {
          extra.isLike = true;
          return true;
        }
        if (code == 65004) {
          extra.isLike = false;
          return true;
        }
      }
      return false;
    }
  }

  static Future<bool> deleteDanmaku(int id, int cid) async {
    final res = await DanmakuHttp.danmakuRecall(
      cid: cid,
      id: id,
    );
    if (res.isSuccess) {
      SmartDialog.showToast(trUi('删除成功', 'Deleted'));
      return true;
    } else {
      res.toast();
      return false;
    }
  }

  static Future<void> reportDanmaku(
    BuildContext context, {
    required VideoDanmaku extra,
    required PlPlayerController ctr,
  }) {
    if (Accounts.main.isLogin) {
      return autoWrapReportDialog(
        context,
        mid: () => int.parse(extra.mid),
        ReportOptions.danmakuReport,
        withContent: ReportOptions.danmakuReportCheck,
        contentRequired: ReportOptions.danmakuReportCheck,
        (reasonType, reasonDesc, banUid) {
          if (banUid) {
            final filter = ctr.filters;
            if (filter.dmUid.add(extra.mid)) {
              filter.count++;
              GStorage.localCache.put(LocalCacheKey.danmakuFilterRules, filter);
            }
            DanmakuFilterHttp.danmakuFilterAdd(filter: extra.mid, type: 2);
          }
          return DanmakuHttp.danmakuReport(
            reason: reasonType,
            cid: ctr.cid!,
            id: extra.id,
            content: reasonDesc,
          );
        },
      );
    } else {
      return SmartDialog.showToast(trUi('请先登录', 'Sign in first'));
    }
  }

  static Future<void> reportLiveDanmaku(
    BuildContext context, {
    required int roomId,
    required String msg,
    required LiveDanmaku extra,
  }) {
    if (Accounts.main.isLogin) {
      return autoWrapReportDialog(
        context,
        ReportOptions.liveDanmakuReport,
        withContent: ReportOptions.liveDanmakuReportCheck,
        contentRequired: ReportOptions.liveDanmakuReportCheck,
        (reasonType, reasonDesc, banUid) {
          // if (banUid) {
          //   final filter = ctr.filters;
          //   if (filter.dmUid.add(extra.mid)) {
          //     filter.count++;
          //     GStorage.localCache.put(
          //       LocalCacheKey.danmakuFilterRules,
          //       filter,
          //     );
          //   }
          //   DanmakuFilterHttp.danmakuFilterAdd(
          //     filter: extra.mid,
          //     type: 2,
          //   );
          // }
          return LiveHttp.liveDmReport(
            roomId: roomId,
            mid: extra.mid,
            msg: msg,
            reason: ReportOptions.liveDanmakuReport['']![reasonType]!,
            reasonId: reasonType,
            dmType: extra.dmType,
            idStr: extra.id,
            ts: extra.ts,
            sign: extra.ct,
          );
        },
      );
    } else {
      return SmartDialog.showToast(trUi('请先登录', 'Sign in first'));
    }
  }
}

class HeaderControlState extends State<HeaderControl>
    with HeaderMixin, TimeBatteryMixin {
  @override
  late final PlPlayerController plPlayerController = widget.controller;
  late final VideoDetailController videoDetailCtr = widget.videoDetailCtr;
  PlayUrlModel get videoInfo => videoDetailCtr.data;
  static const TextStyle subTitleStyle = TextStyle(fontSize: 12);
  static const TextStyle titleStyle = TextStyle(fontSize: 14);

  String get heroTag => widget.heroTag;
  late final UgcIntroController ugcIntroController;
  late final PgcIntroController pgcIntroController;
  late final LocalIntroController localIntroController;
  late CommonIntroController introController = isFileSource
      ? localIntroController
      : videoDetailCtr.isUgc
      ? ugcIntroController
      : pgcIntroController;

  @override
  bool get isPortrait => widget.isPortrait;
  @override
  late final horizontalScreen = videoDetailCtr.horizontalScreen;

  late final Box setting = GStorage.setting;

  @override
  void initState() {
    super.initState();
    if (isFileSource) {
      introController = Get.find<LocalIntroController>(tag: heroTag);
    } else if (videoDetailCtr.isUgc) {
      introController = Get.find<UgcIntroController>(tag: heroTag);
    } else {
      introController = Get.find<PgcIntroController>(tag: heroTag);
    }
  }

  List<VideoItem> get _tvQualities => {
    for (final video in videoInfo.dash?.video ?? <VideoItem>[])
      video.tvQuality: video,
  }.values.toList();

  bool get _canChangeVideoQuality =>
      videoDetailCtr.currentVideoQa.value != null && _tvQualities.length > 1;

  bool get _canChangeAudioQuality {
    final current = videoDetailCtr.currentAudioQa;
    final audio = videoInfo.dash?.audio;
    return current != null &&
        audio != null &&
        audio.any((track) => track.id == current.code) &&
        audio.any((track) => track.id != current.code);
  }

  List<String> get _tvCodecs => [
    for (final video in videoInfo.dash?.video ?? <VideoItem>[])
      if (video.tvQuality == videoDetailCtr.firstVideo.tvQuality) video.codecs!,
  ];

  bool get _canChangeCodec =>
      videoDetailCtr.currentVideoQa.value != null && _tvCodecs.length > 1;

  Map<String, String> get _tvLanguages {
    final languages = <String, String>{};
    for (final item in videoDetailCtr.languages.value ?? const []) {
      final code = item.lang?.trim();
      if (code == null || code.isEmpty) continue;
      final title = item.title?.trim();
      languages[code] =
          title == null || title.isEmpty || title.startsWith('null')
          ? code
          : playerLabel(title);
    }
    return languages;
  }

  Map<int, String> get _tvSubtitleTracks {
    final tracks = <int, String>{};
    for (final (index, sub) in videoDetailCtr.subtitles.indexed) {
      if (sub is! LocalSubtitle &&
          !videoDetailCtr.vttSubtitles.containsKey(index) &&
          (sub.subtitleUrl?.trim().isEmpty ?? true)) {
        continue;
      }
      final name = sub.lanDoc?.trim();
      tracks[index + 1] = name != null && name.isNotEmpty && name != 'null'
          ? sub is LocalSubtitle
                ? name
                : playerLabel(name)
          : sub.lan.isNotEmpty
          ? sub.lan
          : trUi('字幕 ${index + 1}', 'Subtitle ${index + 1}');
    }
    return tracks;
  }

  ({bool previous, bool next}) get _tvEpisodeActions {
    final intro = introController;
    final repeat = plPlayerController.repeatFor(intro.tvQueue);
    final cycle = repeat == PlayRepeat.listCycle;
    if (intro is LocalIntroController) {
      final index = intro.index.value;
      final count = intro.list.length;
      return (
        previous: index > 0,
        next: index >= 0 && count > 1 && (index + 1 < count || cycle),
      );
    }

    final cid = videoDetailCtr.cid.value;
    if (intro is PgcIntroController) {
      final episodes = intro.episodes;
      final index = episodes.indexWhere((episode) => episode.cid == cid);
      final valid = index >= 0 && episodes.length > 1;
      return (
        previous: valid && (cycle || index > 0),
        next: valid && (cycle || index + 1 < episodes.length),
      );
    }

    final detail = intro.videoDetail.value;
    if (!detail.hasSeasonOrParts && !videoDetailCtr.isPlayAll) {
      return (previous: false, next: false);
    }
    final parts = detail.hasParts ? detail.pages! : null;
    final partIndex = parts?.indexWhere((part) => part.cid == cid) ?? -1;
    final hasList = videoDetailCtr.isPlayAll || detail.hasSeason;
    final episodes = videoDetailCtr.isPlayAll
        ? videoDetailCtr.mediaList
        : detail.ugcSeason?.sections
              ?.expand((section) => section.episodes ?? const [])
              .toList();
    final target = parts == null
        ? cid
        : (intro as UgcIntroController).seasonCid;
    final index =
        episodes?.indexWhere((episode) => episode.cid == target) ?? -1;
    final canLoop =
        cycle && (hasList ? (episodes?.length ?? 0) > 1 : partIndex >= 0);
    return (
      previous: partIndex > 0 || index > 0 || canLoop,
      next:
          (partIndex >= 0 && partIndex + 1 < parts!.length) ||
          (index >= 0 && index + 1 < episodes!.length) ||
          canLoop ||
          (repeat == PlayRepeat.autoPlayRelated &&
              plPlayerController.showRelatedVideo),
    );
  }

  Future<void> _selectCdn() async {
    final result = await showDialog<CDNService>(
      context: context,
      builder: (context) => CdnSelectDialog(
        sample: videoInfo.dash?.video?.firstOrNull,
      ),
    );
    if (result != null) {
      VideoUtils.cdnService = result;
      setting.put(SettingBoxKey.CDNService, result.name);
      SmartDialog.showToast(
        trUi(
          '已设置为 ${result.desc}，正在重载视频',
          'Switched to ${playerLabel(result.desc)}. Reloading video...',
        ),
      );
      videoDetailCtr.queryVideoUrl(fromReset: true);
    }
  }

  Future<void> _importSubtitle() async {
    try {
      final result = await FilePicker.pickFile(
        type: .custom,
        allowedExtensions: SubtitleUtils.exts,
      );
      if (result != null) {
        final file = result.xFile;
        final path = file.path;
        final name = file.name;
        final length = videoDetailCtr.subtitles.length;
        await videoDetailCtr.loadFileSubtitle(
          path: path,
          fileName: name,
        );
        videoDetailCtr.subtitles.add(
          Subtitle(
            id: null,
            lan: '',
            lanDoc: name.split('.').firstOrNull ?? name,
          ),
        );
        await videoDetailCtr.setSubtitle(length + 1);
      }
    } catch (e) {
      SmartDialog.showToast(trUi('加载失败: $e', 'Could not load: $e'));
    }
  }

  void _toggleAudioOnly(bool onlyPlayAudio) {
    plPlayerController.onlyPlayAudio.value = !onlyPlayAudio;
    final player = plPlayerController.videoPlayerController!;
    if (plPlayerController.nativeVideo.value != null) {
      videoDetailCtr
        ..playedTime = player.state.position
        ..playerInit(
          autoplay: player.state.playing,
        );
    } else if (player is LegacyPlayback &&
        onlyPlayAudio &&
        player.native.state.tracks.video.length <= 2) {
      videoDetailCtr.playerInit();
    } else if (player is LegacyPlayback) {
      player.native.setProperty(
        'file-local-options/vid',
        onlyPlayAudio ? 'auto' : 'no',
      );
    }
  }

  void showTvMenu(List<Widget> entries) {
    final detail = introController.videoDetail.value;
    final owner = detail.owner;
    final player = plPlayerController..controls = false;
    final speeds = player.speedList;
    final tracks = _tvSubtitleTracks;
    final subtitleIndex = videoDetailCtr.vttSubtitlesIndex.value;
    final secondaryIndex = videoDetailCtr.tvSecondarySubtitleIndex.value;
    final secondaryTracks = {...tracks}..remove(subtitleIndex);
    final languages = _tvLanguages;
    final language = videoDetailCtr.currLang.value ?? '';
    final episodes = _tvEpisodeActions;
    final highlights = videoDetailCtr.highlightPositions;
    String timestamp(int ms) => DurationUtils.formatDuration(ms ~/ 1000);
    Future<void> jumpToHighlight(int index) async {
      await player.seekTo(Duration(milliseconds: highlights[index]));
      if (mounted) await player.play();
    }

    Widget item(
      IconData icon,
      String label,
      VoidCallback action, {
      String? value,
      bool fitValue = false,
    }) => ListTile(
      dense: true,
      leading: Icon(icon, size: 21),
      title: isEnglish && value != null
          ? Text(label, maxLines: 2, overflow: .ellipsis)
          : fitValue && value != null
          ? Row(
              children: [
                Text(label),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(value, maxLines: 1, softWrap: false),
                  ),
                ),
              ],
            )
          : Text(label, maxLines: 1, overflow: .ellipsis),
      subtitle: isEnglish && value != null
          ? Text(value, maxLines: 1, overflow: .ellipsis)
          : null,
      trailing: value == null || fitValue || isEnglish
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 116),
              child: Text(value, maxLines: 1, overflow: .ellipsis),
            ),
      onTap: () {
        Get.back();
        action();
      },
    );
    KeyEventResult moveInColumn(FocusNode column, KeyEvent event) {
      final key = event.logicalKey;
      if (key != LogicalKeyboardKey.arrowUp &&
          key != LogicalKeyboardKey.arrowDown) {
        return .ignored;
      }
      if (event is KeyUpEvent) return .handled;
      final rows = column.traversalDescendants.toList()
        ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      final index = rows.indexWhere((node) => node.hasPrimaryFocus);
      if (index < 0) return .ignored;
      final next = index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      // Up from the first row still reaches the creator in the header.
      if (next < 0) return .ignored;
      if (next < rows.length) {
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
          rows[next],
          alignmentPolicy: next > index
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
      return .handled;
    }

    Widget section(String name, List<Widget> children) => Expanded(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: ColorScheme.of(context).primary,
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              child: Focus(
                canRequestFocus: false,
                onKeyEvent: moveInColumn,
                child: Column(children: children),
              ),
            ),
          ),
        ],
      ),
    );
    void options(
      String title,
      List<String> labels,
      int current,
      ValueChanged<int> select,
    ) {
      showDialog<void>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(title),
          children: [
            for (final (index, label) in labels.indexed)
              Builder(
                builder: (row) => ListTile(
                  autofocus: index == (current < 0 ? 0 : current),
                  onFocusChange: (focused) {
                    if (focused && index == current) {
                      Scrollable.ensureVisible(
                        row,
                        alignmentPolicy:
                            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                      );
                    }
                  },
                  selected: index == current,
                  title: Text(label),
                  trailing: index == current ? const Icon(Icons.check) : null,
                  onTap: () {
                    Navigator.pop(dialog);
                    select(index);
                  },
                ),
              ),
          ],
        ),
      );
    }

    showDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 490),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 15, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      detail.title ?? trUi('播放菜单', 'Playback menu'),
                      maxLines: 2,
                      overflow: .ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (owner?.mid != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: TextButton.icon(
                        icon: CircleAvatar(
                          radius: 15,
                          backgroundImage: owner!.face == null
                              ? null
                              : NetworkImage(owner.face!),
                        ),
                        label: Text(
                          owner.name ?? trUi('UP 主', 'Creator'),
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                        onPressed: () {
                          Get
                            ..back()
                            ..toNamed('/member?mid=${owner.mid}');
                        },
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Row(
                crossAxisAlignment: .stretch,
                children: [
                  section(trUi('视频', 'Video'), [
                    ...entries,
                    if (episodes.previous)
                      item(
                        Icons.skip_previous,
                        trUi('上一集', 'Previous episode'),
                        () => introController.prevPlay(),
                      ),
                    if (episodes.next)
                      item(
                        Icons.skip_next,
                        trUi('下一集', 'Next episode'),
                        () => introController.nextPlay(),
                      ),
                    item(
                      Icons.replay,
                      trUi('从头播放', 'Restart'),
                      () => player.play(repeat: true),
                    ),
                    if (highlights.isNotEmpty)
                      item(
                        Icons.flag_outlined,
                        trUi('跳到精彩位置', 'Jump to highlight'),
                        () {
                          if (highlights.length == 1) {
                            jumpToHighlight(0);
                            return;
                          }
                          options(
                            trUi('空降助手 · 精彩位置', 'SponsorBlock · Highlights'),
                            highlights.map(timestamp).toList(),
                            highlights.indexWhere(
                              (ms) => ms > player.positionInMilliseconds,
                            ),
                            jumpToHighlight,
                          );
                        },
                        value: highlights.length == 1
                            ? timestamp(highlights.first)
                            : trUi(
                                '${highlights.length} 处',
                                '${highlights.length} highlights',
                              ),
                      ),
                    item(Icons.playlist_play, trUi('播完后', 'When video ends'), () {
                      final active = introController.tvQueue;
                      options(
                        trUi('播完后 · 分别设置', 'End behavior by video type'),
                        [
                          for (final queue in TvQueue.values)
                            '${queue.label}  ·  ${player.tvEndAction(queue).label}',
                        ],
                        active.index,
                        (index) {
                          final queue = TvQueue.values[index];
                          final choices = queue.choices;
                          if (queue == TvQueue.playlist &&
                              introController is! UgcIntroController) {
                            choices.remove(TvEndAction.continueRelated);
                          }
                          options(
                            queue.label,
                            [for (final action in choices) action.label],
                            choices.indexOf(player.tvEndAction(queue)),
                            (i) => player.setTvEndAction(queue, choices[i]),
                          );
                        },
                      );
                    }, value: player.tvEndAction(introController.tvQueue).label),
                    if (!isFileSource)
                      item(
                        Icons.watch_later_outlined,
                        trUi('稍后再看', 'Watch later'),
                        () => introController.viewLater(),
                      ),
                    item(
                      Icons.hourglass_top_outlined,
                      trUi('定时关闭', 'Sleep timer'),
                      () {
                        shutdownTimerService.showScheduleExitDialog(
                          context,
                          isFullScreen: isFullScreen,
                        );
                      },
                      value: shutdownTimerService.isActive
                          ? trUi('已开启', 'On')
                          : null,
                    ),
                    if (videoDetailCtr.epId == null)
                      item(
                        Icons.notes,
                        trUi('查看笔记', 'View notes'),
                        () => videoDetailCtr.showNoteList(context),
                      ),
                    if (!isFileSource)
                      item(
                        Icons.download_outlined,
                        trUi('离线缓存', 'Download'),
                        () => videoDetailCtr.onDownload(context),
                      ),
                    if (videoDetailCtr.cover.value.isNotEmpty)
                      item(
                        Icons.image_outlined,
                        trUi('保存封面', 'Save cover'),
                        () => ImageUtils.downloadImg([
                          videoDetailCtr.cover.value,
                        ]),
                      ),
                  ]),
                  const VerticalDivider(width: 1),
                  section(trUi('播放', 'Playback'), [
                    if (!isFileSource && _canChangeVideoQuality)
                      item(
                        Icons.hd_outlined,
                        trUi('画质', 'Video quality'),
                        showSetVideoQa,
                        value: playerLabel(
                          videoDetailCtr.firstVideo.tvQualityLabel,
                        ),
                        fitValue: true,
                      ),
                    if (speeds.any((speed) => speed != player.playbackSpeed))
                      item(Icons.speed, trUi('倍速', 'Speed'), () {
                        options(
                          trUi('播放倍速', 'Playback speed'),
                          [for (final speed in speeds) '$speed×'],
                          speeds.indexOf(player.playbackSpeed),
                          (index) => player.setPlaybackSpeed(speeds[index]),
                        );
                      }, value: '${player.playbackSpeed}×'),
                    if (!isFileSource && _canChangeAudioQuality)
                      item(
                        Icons.headphones,
                        trUi('音质', 'Audio quality'),
                        showSetAudioQa,
                        value: playerLabel(videoDetailCtr.currentAudioQa!.desc),
                      ),
                    if (!isFileSource && _canChangeCodec)
                      item(
                        Icons.memory,
                        trUi('解码格式', 'Video codec'),
                        showSetDecodeFormats,
                        value: tvBaseCodec(videoDetailCtr.firstVideo.codecs!)
                            .name,
                      ),
                    if (!isFileSource && languages.isNotEmpty)
                      item(
                        Icons.translate,
                        trUi('AI 配音', 'AI dubbing'),
                        () {
                          final codes = ['', ...languages.keys];
                          options(
                            trUi('AI 配音', 'AI dubbing'),
                            [trUi('原声', 'Original audio'), ...languages.values],
                            codes.indexOf(language),
                            (index) => videoDetailCtr.setLanguage(codes[index]),
                          );
                        },
                        value:
                            languages[language] ?? trUi('原声', 'Original audio'),
                      ),
                    if (tracks.isNotEmpty)
                      item(
                        Icons.subtitles_outlined,
                        trUi('字幕', 'Subtitles'),
                        () {
                          final indices = [0, ...tracks.keys];
                          options(
                            trUi('字幕', 'Subtitles'),
                            [
                              trUi('关闭字幕', 'Turn off subtitles'),
                              ...tracks.values,
                            ],
                            indices.indexOf(subtitleIndex),
                            (index) =>
                                videoDetailCtr.setSubtitle(indices[index]),
                          );
                        },
                        value: tracks[subtitleIndex] ?? trUi('关', 'Off'),
                      ),
                    if (tracks.isNotEmpty &&
                        (secondaryIndex > 0 ||
                            (tracks.containsKey(subtitleIndex) &&
                                secondaryTracks.isNotEmpty)))
                      item(
                        Icons.closed_caption_outlined,
                        trUi('双语字幕', 'Dual subtitles'),
                        () {
                          final indices = [0, ...secondaryTracks.keys];
                          options(
                            trUi('双语字幕', 'Dual subtitles'),
                            [
                              trUi('关闭双语字幕', 'Turn off dual subtitles'),
                              ...secondaryTracks.values,
                            ],
                            indices.indexOf(secondaryIndex),
                            (index) => videoDetailCtr.setSecondarySubtitle(
                              indices[index],
                            ),
                          );
                        },
                        value:
                            secondaryTracks[secondaryIndex] ?? trUi('关', 'Off'),
                      ),
                    if (player.videoPlayerController case final activePlayer?)
                      item(
                        Icons.info_outline,
                        trUi('播放信息', 'Playback info'),
                        () => showPlayerInfo(
                          context,
                          player: activePlayer,
                          controller: player,
                        ),
                      ),
                    if (!isFileSource) ...[
                      item(
                        Icons.refresh,
                        trUi('重载视频', 'Reload video'),
                        () => videoDetailCtr.queryVideoUrl(fromReset: true),
                      ),
                      item(
                        Icons.dns_outlined,
                        trUi('CDN 设置', 'CDN settings'),
                        _selectCdn,
                        value: playerLabel(VideoUtils.cdnService.desc),
                      ),
                    ],
                    if (player.dataSource.audioSource?.isNotEmpty == true &&
                        player.videoPlayerController != null)
                      item(
                        Icons.headphones_outlined,
                        trUi('听视频', 'Audio only'),
                        () => _toggleAudioOnly(player.onlyPlayAudio.value),
                        value: player.onlyPlayAudio.value
                            ? trUi('开', 'On')
                            : trUi('关', 'Off'),
                      ),
                    item(
                      Icons.closed_caption_outlined,
                      trUi('字幕设置', 'Subtitle settings'),
                      showSetSubtitle,
                    ),
                    item(
                      Icons.file_open_outlined,
                      trUi('加载字幕', 'Load subtitles'),
                      _importSubtitle,
                    ),
                    if (!isFileSource && videoDetailCtr.subtitles.isNotEmpty)
                      item(
                        Icons.save_alt,
                        trUi('保存字幕', 'Save subtitles'),
                        onExportSubtitle,
                      ),
                    if (!isFileSource)
                      item(
                        Icons.link,
                        trUi('播放地址', 'Stream URL'),
                        videoDetailCtr.editPlayUrl,
                      ),
                  ]),
                  const VerticalDivider(width: 1),
                  section(trUi('互动', 'Interaction'), [
                    item(
                      CustomIcons.dm_on,
                      trUi('弹幕', 'Danmaku'),
                      () {
                        final enabled = !player.enableShowDanmaku.value;
                        player.enableShowDanmaku.value = enabled;
                        if (!player.tempPlayerConf) {
                          setting.put(SettingBoxKey.enableShowDanmaku, enabled);
                        }
                      },
                      value: player.enableShowDanmaku.value
                          ? trUi('开', 'On')
                          : trUi('关', 'Off'),
                    ),
                    item(
                      Icons.settings_outlined,
                      trUi('弹幕设置', 'Danmaku settings'),
                      showSetDanmaku,
                    ),
                    if (!isFileSource) ...[
                      item(
                        Icons.edit_outlined,
                        trUi('发弹幕', 'Send danmaku'),
                        videoDetailCtr.showShootDanmakuSheet,
                      ),
                      item(
                        Icons.thumb_up_outlined,
                        introController.hasLike.value
                            ? trUi('取消点赞', 'Unlike')
                            : trUi('点赞', 'Like'),
                        introController.actionLikeVideo,
                      ),
                      item(
                        Icons.monetization_on_outlined,
                        trUi('投币', 'Send coins'),
                        introController.actionCoinVideo,
                      ),
                      item(
                        Icons.star_border,
                        trUi('收藏', 'Favorite'),
                        () => introController.showFavBottomSheet(context),
                      ),
                      item(
                        Icons.share_outlined,
                        trUi('分享', 'Share'),
                        () => introController.actionShareVideo(context),
                      ),
                    ],
                    item(
                      Icons.list_alt,
                      trUi('弹幕列表', 'Danmaku list'),
                      showDanmakuPool,
                    ),
                    if (Pref.showMobileFeatures) ...[
                      item(
                        Icons.flip,
                        trUi('水平翻转', 'Flip horizontally'),
                        player.flipX.toggle,
                        value: player.flipX.value
                            ? trUi('开', 'On')
                            : trUi('关', 'Off'),
                      ),
                      item(
                        Icons.flip,
                        trUi('垂直翻转', 'Flip vertically'),
                        player.flipY.toggle,
                        value: player.flipY.value
                            ? trUi('开', 'On')
                            : trUi('关', 'Off'),
                      ),
                      if (PlatformUtils.isMobile)
                        item(
                          Icons.picture_in_picture_alt,
                          trUi('后台播放', 'Background play'),
                          player.setContinuePlayInBackground,
                        ),
                    ],
                    if (!isFileSource)
                      item(Icons.error_outline, trUi('举报', 'Report'), () {
                        if (!Accounts.main.isLogin) {
                          SmartDialog.showToast(trUi('账号未登录', 'Sign in first'));
                          return;
                        }
                        PageUtils.reportVideo(videoDetailCtr.aid);
                      }),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  /// 设置面板
  void showSettingSheet({List<Widget> detailEntries = const []}) {
    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 14),
              children: [
                ...detailEntries,
                ListTile(
                  autofocus: isTelevision && detailEntries.isEmpty,
                  dense: true,
                  onTap: () {
                    Get.back();
                    introController.viewLater();
                  },
                  leading: const Icon(Icons.watch_later_outlined, size: 20),
                  title: Text(
                    trUi('添加至「稍后再看」', 'Add to Watch later'),
                    style: titleStyle,
                  ),
                ),
                if (videoDetailCtr.epId == null)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.showNoteList(context);
                    },
                    leading: const Icon(Icons.note_alt_outlined, size: 20),
                    title: Text(trUi('查看笔记', 'View notes'), style: titleStyle),
                  ),
                if (!isFileSource)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.onDownload(this.context);
                    },
                    leading: const Icon(
                      MdiIcons.folderDownloadOutline,
                      size: 20,
                    ),
                    title: Text(trUi('离线缓存', 'Download'), style: titleStyle),
                  ),
                if (widget.videoDetailCtr.cover.value.isNotEmpty)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      ImageUtils.downloadImg([
                        widget.videoDetailCtr.cover.value,
                      ]);
                    },
                    leading: const Icon(Icons.image_outlined, size: 20),
                    title: Text(trUi('保存封面', 'Save cover'), style: titleStyle),
                  ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    shutdownTimerService.showScheduleExitDialog(
                      this.context,
                      isFullScreen: isFullScreen,
                    );
                  },
                  leading: const Icon(Icons.hourglass_top_outlined, size: 20),
                  title: Text(trUi('定时关闭', 'Sleep timer'), style: titleStyle),
                  subtitle: shutdownTimerService.isActive
                      ? ShutdownPanel(
                          buildCountdownText: (text) => Text(
                            text == null
                                ? trUi('已结束', 'Finished')
                                : trUi('剩余 $text', '$text left'),
                          ),
                          builder: (
                            context,
                            countdown,
                            onCountdown,
                            setState,
                          ) => countdown,
                        )
                      : null,
                ),
                if (!isFileSource) ...[
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.editPlayUrl();
                    },
                    leading: const Icon(
                      Icons.link,
                      size: 20,
                    ),
                    title: Text(trUi('播放地址', 'Stream URL'), style: titleStyle),
                  ),
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.queryVideoUrl(fromReset: true);
                    },
                    leading: const Icon(Icons.refresh_outlined, size: 20),
                    title: Text(
                      trUi('重载视频', 'Reload video'),
                      style: titleStyle,
                    ),
                  ),
                ],
                if (!isTelevision ||
                    plPlayerController.nativeVideo.value == null)
                  PopupListTile<SuperResolutionType>(
                    dense: true,
                    leading: const Icon(
                      Icons.stay_current_landscape_outlined,
                      size: 20,
                    ),
                    title: Text(
                      trUi('超分辨率', 'Super resolution'),
                      style: titleStyle,
                    ),
                    titleStyle: theme.textTheme.bodyLarge,
                    value: () {
                      final value =
                          plPlayerController.superResolutionType.value;
                      return (value, playerLabel(value.label));
                    },
                    itemBuilder: (_) => enumItemBuilder(
                      SuperResolutionType.values,
                    ),
                    onSelected: (value, setState) {
                      plPlayerController.setShader(value);
                      setState();
                    },
                    descPosType: .subtitle,
                    descStyle: subTitleStyle,
                  ),
                if (PlatformUtils.isMobile && !isTelevision)
                  if (plPlayerController.videoPlayerController
                      case final player?)
                    Builder(
                      builder: (context) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.volume_up, size: 20),
                        title: Text(trUi('播放器音量', 'Player volume')),
                        subtitle: Text(
                          trUi(
                            '当前: ${Pref.playerVolume.toStringAsFixed(0)}%',
                            'Current: ${Pref.playerVolume.toStringAsFixed(0)}%',
                          ),
                        ),
                        onTap: () => showPlayerVolumeDialog(
                          context,
                          () => (context as Element).markNeedsBuild(),
                          onChanged: player.setVolume,
                        ),
                      ),
                    ),
                if (!isFileSource)
                  ListTile(
                    dense: true,
                    title: Text(
                      trUi('CDN 设置', 'CDN settings'),
                      style: titleStyle,
                    ),
                    leading: const Icon(MdiIcons.cloudPlusOutline, size: 20),
                    subtitle: Text(
                      trUi(
                        '当前：${VideoUtils.cdnService.desc}，无法播放请切换',
                        'Current: ${playerLabel(VideoUtils.cdnService.desc)}. Switch if playback fails.',
                      ),
                      style: subTitleStyle,
                    ),
                    onTap: () async {
                      Get.back();
                      await _selectCdn();
                    },
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    spacing: 10,
                    children: [
                      if (Pref.showMobileFeatures &&
                          PlatformUtils.isDesktop) ...[
                        ActionIconItem(
                          tooltip: trUi('向左旋转', 'Rotate left'),
                          onTap: () => videoDetailCtr.rotate = videoDetailCtr
                              .calcRotate(-90),
                          iconData: Icons.rotate_left,
                        ),
                        ActionIconItem(
                          tooltip: trUi('向右旋转', 'Rotate right'),
                          onTap: () => videoDetailCtr.rotate = videoDetailCtr
                              .calcRotate(90),
                          iconData: Icons.rotate_right,
                        ),
                      ],
                      if (Pref.showMobileFeatures) ...[
                        Obx(
                          () => ActionRowLineItem(
                            text: trUi(" 左右翻转 ", ' Flip horizontally '),
                            iconData: Icons.flip,
                            onTap: plPlayerController.flipX.toggle,
                            selectStatus: plPlayerController.flipX.value,
                          ),
                        ),
                        Obx(
                          () => ActionRowLineItem(
                            text: trUi(" 上下翻转 ", ' Flip vertically '),
                            iconData: CustomIcons.flip_rotate_90,
                            onTap: plPlayerController.flipY.toggle,
                            selectStatus: plPlayerController.flipY.value,
                          ),
                        ),
                      ],
                      if (isTelevision
                          ? plPlayerController
                                    .dataSource
                                    .audioSource
                                    ?.isNotEmpty ==
                                true
                          : (isFileSource &&
                                    !(plPlayerController.dataSource
                                            as FileSource)
                                        .isMp4) ||
                                (!isFileSource &&
                                    videoDetailCtr.audioUrl?.isNotEmpty ==
                                        true))
                        Obx(
                          () {
                            final onlyPlayAudio =
                                plPlayerController.onlyPlayAudio.value;
                            return ActionRowLineItem(
                              iconData: Icons.headphones,
                              onTap: () {
                                _toggleAudioOnly(onlyPlayAudio);
                              },
                              text: trUi(" 听视频 ", ' Audio only '),
                              selectStatus: onlyPlayAudio,
                            );
                          },
                        ),
                      if (Pref.showMobileFeatures && PlatformUtils.isMobile)
                        Obx(
                          () => ActionRowLineItem(
                            iconData: Icons.play_circle_outline,
                            onTap:
                                plPlayerController.setContinuePlayInBackground,
                            text: trUi(" 后台播放 ", ' Background play '),
                            selectStatus: plPlayerController
                                .continuePlayInBackground
                                .value,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!isFileSource) ...[
                  if (!isTelevision || _canChangeVideoQuality)
                    ListTile(
                      dense: true,
                      onTap: () {
                        Get.back();
                        showSetVideoQa();
                      },
                      leading: const Icon(Icons.play_circle_outline, size: 20),
                      title: Text(
                        trUi('选择画质', 'Select video quality'),
                        style: titleStyle,
                      ),
                      subtitle: Text(
                        trUi(
                          '当前画质 ${videoDetailCtr.currentVideoQa.value?.desc}',
                          'Video quality: ${playerLabel(videoDetailCtr.currentVideoQa.value?.desc ?? '—')}',
                        ),
                        style: subTitleStyle,
                      ),
                    ),
                  if (isTelevision
                      ? _canChangeAudioQuality
                      : videoDetailCtr.currentAudioQa != null)
                    ListTile(
                      dense: true,
                      onTap: () {
                        Get.back();
                        showSetAudioQa();
                      },
                      leading: const Icon(Icons.album_outlined, size: 20),
                      title: Text(
                        trUi('选择音质', 'Select audio quality'),
                        style: titleStyle,
                      ),
                      subtitle: Text(
                        trUi(
                          '当前音质 ${videoDetailCtr.currentAudioQa!.desc}',
                          'Audio quality: ${playerLabel(videoDetailCtr.currentAudioQa!.desc)}',
                        ),
                        style: subTitleStyle,
                      ),
                    ),
                  if (!isTelevision || _canChangeCodec)
                    ListTile(
                      dense: true,
                      onTap: () {
                        Get.back();
                        showSetDecodeFormats();
                      },
                      leading: const Icon(Icons.av_timer_outlined, size: 20),
                      title: Text(
                        trUi('解码格式', 'Video codec'),
                        style: titleStyle,
                      ),
                      subtitle: Text(
                        trUi(
                          '当前解码格式 ${videoDetailCtr.currentDecodeFormats.description}',
                          'Video codec: ${playerLabel(videoDetailCtr.currentDecodeFormats.description)}',
                        ),
                        style: subTitleStyle,
                      ),
                    ),
                ],
                PopupListTile(
                  dense: true,
                  leading: const Icon(Icons.repeat, size: 20),
                  title: Text(
                    trUi('播放顺序', 'Playback order'),
                    style: titleStyle,
                  ),
                  titleStyle: theme.textTheme.bodyLarge,
                  value: () {
                    final value = plPlayerController.playRepeat;
                    return (value, value.label);
                  },
                  itemBuilder: (_) => enumItemBuilder(PlayRepeat.values),
                  onSelected: (value, setState) {
                    plPlayerController.setPlayRepeat(value);
                    setState();
                  },
                  descPosType: .subtitle,
                  descStyle: subTitleStyle,
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showDanmakuPool();
                  },
                  leading: const Icon(CustomIcons.dm_on, size: 20),
                  title: Text(trUi('弹幕列表', 'Danmaku list'), style: titleStyle),
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showSetDanmaku();
                  },
                  leading: const Icon(CustomIcons.dm_settings, size: 20),
                  title: Text(
                    trUi('弹幕设置', 'Danmaku settings'),
                    style: titleStyle,
                  ),
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showSetSubtitle();
                  },
                  leading: const Icon(Icons.subtitles_outlined, size: 20),
                  title: Text(
                    trUi('字幕设置', 'Subtitle settings'),
                    style: titleStyle,
                  ),
                ),
                ListTile(
                  dense: true,
                  onTap: () async {
                    Get.back();
                    await _importSubtitle();
                  },
                  leading: const Icon(Icons.file_open_outlined, size: 20),
                  title: Text(
                    trUi('加载字幕', 'Load subtitles'),
                    style: titleStyle,
                  ),
                ),
                if (!videoDetailCtr.isFileSource &&
                    videoDetailCtr.subtitles.isNotEmpty)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      onExportSubtitle();
                    },
                    leading: const Icon(Icons.download_outlined, size: 20),
                    title: Text(
                      trUi('保存字幕', 'Save subtitles'),
                      style: titleStyle,
                    ),
                  ),
                if (plPlayerController.videoPlayerController case final player?)
                  ListTile(
                    dense: true,
                    title: Text(
                      trUi('播放信息', 'Playback info'),
                      style: titleStyle,
                    ),
                    leading: const Icon(Icons.info_outline, size: 20),
                    onTap: () => showPlayerInfo(
                      context,
                      player: player,
                      controller: plPlayerController,
                    ),
                  ),
                ListTile(
                  dense: true,
                  onTap: () {
                    if (!Accounts.main.isLogin) {
                      SmartDialog.showToast(trUi('账号未登录', 'Sign in first'));
                      return;
                    }
                    Get.back();
                    PageUtils.reportVideo(videoDetailCtr.aid);
                  },
                  leading: const Icon(Icons.error_outline, size: 20),
                  title: Text(trUi('举报', 'Report'), style: titleStyle),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static void showPlayerInfo(
    BuildContext context, {
    required Playback player,
    PlPlayerController? controller,
  }) {
    if (player is TvMedia3) {
      showDialog<void>(
        context: context,
        builder: (_) => TvPlaybackInfo(player: player, controller: controller),
      );
      return;
    }
    if (tvBuild || player is! LegacyPlayback) return;
    final hwdec = player.native.getProperty('hwdec-current');
    final volume = !isTelevision ? player.native.getProperty('volume') : null;
    showDialog(
      context: context,
      builder: (context) {
        final state = player.native.state;
        final colorScheme = ColorScheme.of(context);
        return AlertDialog(
          title: Text(trUi('播放信息', 'Playback info')),
          contentPadding: const EdgeInsets.only(top: 16),
          content: Material(
            type: MaterialType.transparency,
            child: ListTileTheme(
              contentPadding: const .symmetric(horizontal: 24),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      title: const Text("Resolution"),
                      subtitle: Text('${state.width}x${state.height}'),
                      onTap: () => Utils.copyText(
                        'Resolution\n${state.width}x${state.height}',
                      ),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("VideoParams"),
                      subtitle: Text(state.videoParams.toString()),
                      onTap: () =>
                          Utils.copyText('VideoParams\n${state.videoParams}'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("AudioParams"),
                      subtitle: Text(state.audioParams.toString()),
                      onTap: () =>
                          Utils.copyText('AudioParams\n${state.audioParams}'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("Media"),
                      subtitle: Text(state.playlist.toString()),
                      onTap: () => Utils.copyText('Media\n${state.playlist}'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("AudioTrack"),
                      subtitle: Text(state.track.audio.toString()),
                      onTap: () =>
                          Utils.copyText('AudioTrack\n${state.track.audio}'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("VideoTrack"),
                      subtitle: Text(state.track.video.toString()),
                      onTap: () =>
                          Utils.copyText('VideoTrack\n${state.track.video}'),
                    ),
                    ListTile(
                      dense: true,
                      title: const Text("rate"),
                      subtitle: Text(state.rate.toString()),
                      onTap: () => Utils.copyText('rate\n${state.rate}'),
                    ),
                    if (volume != null)
                      ListTile(
                        dense: true,
                        title: const Text("Volume"),
                        subtitle: Text(volume),
                        onTap: () => Utils.copyText('Volume\n$volume'),
                      ),
                    ListTile(
                      dense: true,
                      title: const Text('hwdec'),
                      subtitle: Text(hwdec),
                      onTap: () => Utils.copyText('hwdec\n$hwdec'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                trUi('确定', 'OK'),
                style: TextStyle(color: colorScheme.outline),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 选择画质
  void showSetVideoQa() {
    if (videoInfo.dash == null) {
      SmartDialog.showToast(
        trUi('当前视频不支持选择画质', 'Video quality selection unavailable'),
      );
      return;
    }
    final VideoQuality? currentVideoQa = videoDetailCtr.currentVideoQa.value;
    if (currentVideoQa == null) return;

    final List<FormatItem> videoFormat = videoInfo.supportFormats!;
    final tvChoices = isTelevision ? _tvQualities : null;
    final availableQa = videoInfo.dash!.video!.availableVideoQualities;

    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 45,
                    child: GestureDetector(
                      onTap: () => SmartDialog.showToast(
                        trUi(
                          '标灰画质需要bilibili会员（已是会员？请关闭无痕模式）；4k和杜比视界播放效果可能不佳',
                          'Grayed-out options require membership. Members can turn off incognito mode. 4K and Dolby Vision may play poorly.',
                        ),
                      ),
                      child: Row(
                        spacing: 8,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            trUi('选择画质', 'Select video quality'),
                            style: titleStyle,
                          ),
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: tvChoices?.length ?? videoFormat.length,
                  itemBuilder: (context, index) {
                    final track = tvChoices?[index];
                    if (track != null) {
                      final selected =
                          track.tvQuality ==
                          videoDetailCtr.firstVideo.tvQuality;
                      return ListTile(
                        autofocus: selected,
                        dense: true,
                        title: Text(playerLabel(track.tvQualityLabel)),
                        trailing: selected
                            ? Icon(Icons.done, color: theme.colorScheme.primary)
                            : null,
                        onTap: () {
                          if (selected) return;
                          Get.back();
                          videoDetailCtr.updatePlayer(
                            tvQuality: track.tvQuality,
                          );
                          SmartDialog.showToast(
                            trUi(
                              '画质已变为：${track.tvQualityLabel}',
                              'Video quality: ${playerLabel(track.tvQualityLabel)}',
                            ),
                          );
                        },
                      );
                    }
                    final item = videoFormat[index];
                    final isCurr = currentVideoQa.code == item.quality;
                    return ListTile(
                      autofocus: isTelevision && isCurr,
                      dense: true,
                      onTap: () async {
                        if (isCurr) {
                          return;
                        }
                        Get.back();
                        final int quality = item.quality!;
                        final newQa = VideoQuality.fromCode(quality);
                        videoDetailCtr
                          ..plPlayerController.cacheVideoQa = newQa.code
                          ..currentVideoQa.value = newQa
                          ..updatePlayer();

                        SmartDialog.showToast(
                          trUi(
                            "画质已变为：${newQa.desc}",
                            'Video quality: ${playerLabel(newQa.desc)}',
                          ),
                        );

                        // update
                        if (!plPlayerController.tempPlayerConf) {
                          setting.put(
                            await ConnectivityUtils.isWiFi
                                ? SettingBoxKey.defaultVideoQa
                                : SettingBoxKey.defaultVideoQaCellular,
                            quality,
                          );
                        }
                      },
                      // 可能包含会员解锁画质
                      enabled: availableQa.contains(item.quality),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      title: Text(playerLabel(item.newDesc!)),
                      trailing: isCurr
                          ? Icon(
                              Icons.done,
                              color: theme.colorScheme.primary,
                            )
                          : Text(
                              item.format!,
                              style: subTitleStyle,
                            ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 选择音质
  void showSetAudioQa() {
    final AudioQuality currentAudioQa = videoDetailCtr.currentAudioQa!;
    final List<AudioItem> audio = videoInfo.dash!.audio!;
    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 45,
                    child: Center(
                      child: Text(
                        trUi('选择音质', 'Select audio quality'),
                        style: titleStyle,
                      ),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: audio.length,
                  itemBuilder: (context, index) {
                    final item = audio[index];
                    final isCurr = currentAudioQa.code == item.id;
                    return ListTile(
                      autofocus: isTelevision && isCurr,
                      dense: true,
                      onTap: () async {
                        if (isCurr) {
                          return;
                        }
                        Get.back();
                        final int quality = item.id;
                        final newQa = AudioQuality.fromCode(quality);
                        videoDetailCtr
                          ..plPlayerController.cacheAudioQa = newQa.code
                          ..currentAudioQa = newQa
                          ..updatePlayer();

                        SmartDialog.showToast(
                          trUi(
                            "音质已变为：${newQa.desc}",
                            'Audio quality: ${playerLabel(newQa.desc)}',
                          ),
                        );

                        // update
                        if (!plPlayerController.tempPlayerConf) {
                          setting.put(
                            await ConnectivityUtils.isWiFi
                                ? SettingBoxKey.defaultAudioQa
                                : SettingBoxKey.defaultAudioQaCellular,
                            quality,
                          );
                        }
                      },
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      title: Text(playerLabel(item.quality)),
                      subtitle: Text(
                        item.codecs!,
                        style: subTitleStyle,
                      ),
                      trailing: isCurr
                          ? Icon(
                              Icons.done,
                              color: theme.colorScheme.primary,
                            )
                          : null,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 选择解码格式
  void showSetDecodeFormats() {
    final firstCode = videoDetailCtr.firstVideo.quality.code;
    // 当前视频可用的解码格式
    final videoFormat = videoInfo.supportFormats!;

    final list = isTelevision
        ? _tvCodecs
        : videoFormat.firstWhere((e) => e.quality == firstCode).codecs;
    if (list == null) {
      SmartDialog.showToast(
        trUi('当前视频不支持选择解码格式', 'Codec selection unavailable'),
      );
      return;
    }

    // 当前选中的解码格式
    final curCodecs = videoDetailCtr.currentDecodeFormats.codes;
    showBottomSheet(
      (context, setState) {
        final colorScheme = ColorScheme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Column(
              children: [
                SizedBox(
                  height: 45,
                  child: Center(
                    child: Text(
                      trUi('选择解码格式', 'Select video codec'),
                      style: titleStyle,
                    ),
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (context, index) {
                          final item = list[index];
                          final format = isTelevision
                              ? tvBaseCodec(item)
                              : VideoDecodeFormatType.fromString(item);
                          final isCurr = isTelevision
                              ? videoDetailCtr.firstVideo.codecs == item
                              : curCodecs.any(item.startsWith);
                          return ListTile(
                            autofocus: isTelevision && isCurr,
                            dense: true,
                            onTap: () {
                              if (isCurr) return;
                              Get.back();
                              if (isTelevision) {
                                videoDetailCtr.updatePlayer(tvCodec: format);
                              } else {
                                videoDetailCtr
                                  ..currentDecodeFormats = format
                                  ..updatePlayer();
                              }
                              SmartDialog.showToast(
                                trUi(
                                  "解码已变为：${format.name}",
                                  'Video codec: ${format.name}',
                                ),
                              );
                            },
                            contentPadding: const .symmetric(horizontal: 20),
                            title: Text(playerLabel(format.description)),
                            subtitle: Text(item, style: subTitleStyle),
                            trailing: isCurr
                                ? Icon(Icons.done, color: colorScheme.primary)
                                : null,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void onExportSubtitle() {
    showDialog(
      context: context,
      builder: (context) {
        SubtitleFormat format = .vtt;
        final subtitles = videoDetailCtr.subtitles;
        final secondary = ColorScheme.of(context).secondary;
        return SimpleDialog(
          clipBehavior: .hardEdge,
          contentPadding: const .only(bottom: 12),
          titlePadding: const .fromLTRB(20, 20, 20, 12),
          title: Row(
            children: [
              Expanded(child: Text(trUi('保存字幕', 'Save subtitles'))),
              Text(
                trUi('格式: ', 'Format: '),
                style: const TextStyle(fontSize: 14),
              ),
              Builder(
                builder: (context) => PopupMenuButton<SubtitleFormat>(
                  tooltip: '',
                  initialValue: format,
                  onSelected: (value) {
                    format = value;
                    (context as Element).markNeedsBuild();
                  },
                  itemBuilder: (_) => SubtitleFormat.values
                      .map(
                        (e) => PopupMenuItem(
                          value: e,
                          height: 35,
                          child: Text(e.label),
                        ),
                      )
                      .toList(),
                  child: Padding(
                    padding: const .symmetric(horizontal: 2, vertical: 5),
                    child: Text.rich(
                      style: .new(fontSize: 14, color: secondary),
                      TextSpan(
                        children: [
                          TextSpan(text: format.label),
                          WidgetSpan(
                            alignment: .middle,
                            child: Icon(
                              size: 14,
                              MdiIcons.unfoldMoreHorizontal,
                              color: secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          children: List.generate(subtitles.length, (i) {
            final item = subtitles[i];
            return DialogOption(
              onPressed: () async {
                Get.back();
                final url = item.subtitleUrl;
                if (url == null || url.isEmpty) return;
                try {
                  final Uint8List bytes;
                  switch (format) {
                    case .vtt || .srt:
                      var subtitle = format == .vtt
                          ? videoDetailCtr.vttSubtitles[i]?.id
                          : null;
                      if (subtitle == null) {
                        final res = await VideoHttp.getSubtitles(
                          url,
                          format: format,
                        );
                        if (res == null) return;
                        subtitle = res;
                        if (format == .vtt) {
                          videoDetailCtr.vttSubtitles[i] = (
                            isData: true,
                            id: res,
                          );
                        }
                      }
                      bytes = utf8.encode(subtitle);
                    case .json:
                      final res = await SubtitleUtils.getSubtitle(url);
                      if (res == null) return;
                      bytes = res;
                  }
                  final videoDetail = introController.videoDetail.value;
                  final name =
                      '${videoDetail.title}-${videoDetail.owner?.name}(${videoDetail.owner?.mid})-${videoDetailCtr.bvid}-${videoDetailCtr.cid.value}-${item.lanDoc}.${format.name}'
                          .replaceAll(
                            Platform.isWindows ? RegExp(r'[<>:/\\|?*"]') : '/',
                            '_',
                          );
                  // Reserved characters may not be used in file names. See: https://docs.microsoft.com/en-us/windows/win32/fileio/naming-a-file#naming-conventions
                  StorageUtils.saveBytes2File(name: name, bytes: bytes);
                } catch (e, s) {
                  Utils.reportError(e, s);
                  SmartDialog.showToast(e.toString());
                }
              },
              child: Text(playerLabel(item.lanDoc ?? item.lan)),
            );
          }),
        );
      },
    );
  }

  double get subtitleFontScale => plPlayerController.subtitleFontScale;
  double get subtitleFontScaleFS => plPlayerController.subtitleFontScaleFS;
  int get subtitlePaddingH => plPlayerController.subtitlePaddingH;
  int get subtitlePaddingB => plPlayerController.subtitlePaddingB;
  double get subtitleBgOpacity => plPlayerController.subtitleBgOpacity;
  double get subtitleStrokeWidth => plPlayerController.subtitleStrokeWidth;
  int get subtitleFontWeight => plPlayerController.subtitleFontWeight;

  /// 字幕设置
  void showSetSubtitle() {
    showBottomSheet(
      padding: () => isFullScreen ? const .only(bottom: 70) : .zero,
      (context, setState) {
        final theme = Theme.of(context);

        const EdgeInsets sliderPadding = .symmetric(vertical: 16);

        final sliderTheme = SliderThemeData(
          trackHeight: 10,
          padding: const .symmetric(horizontal: 6),
          trackShape: const MSliderTrackShape(),
          thumbColor: theme.colorScheme.primary,
          activeTrackColor: theme.colorScheme.primary,
          inactiveTrackColor: theme.colorScheme.onInverseSurface,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0),
        );

        void updateStrokeWidth(double val) {
          plPlayerController
            ..subtitleStrokeWidth = val
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateOpacity(double val) {
          plPlayerController
            ..subtitleBgOpacity = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateBottomPadding(double val) {
          plPlayerController
            ..subtitlePaddingB = val.round()
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateHorizontalPadding(double val) {
          plPlayerController
            ..subtitlePaddingH = val.round()
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontScaleFS(double val) {
          plPlayerController
            ..subtitleFontScaleFS = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontScale(double val) {
          plPlayerController
            ..subtitleFontScale = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontWeight(double val) {
          plPlayerController
            ..subtitleFontWeight = val.toInt()
            ..updateSubtitleStyle();
          setState(() {});
        }

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SliderTheme(
                data: sliderTheme,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    SizedBox(
                      height: 45,
                      child: Center(
                        child: Text(
                          trUi('字幕设置', 'Subtitle settings'),
                          style: titleStyle,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '字体大小 ${(subtitleFontScale * 100).toStringAsFixed(1)}%',
                            'Font size ${(subtitleFontScale * 100).toStringAsFixed(1)}%',
                          ),
                        ),
                        resetBtn(theme, '100.0%', () => updateFontScale(1.0)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0.5,
                        max: 2.5,
                        value: subtitleFontScale,
                        divisions: 200,
                        label:
                            '${(subtitleFontScale * 100).toStringAsFixed(1)}%',
                        onChanged: updateFontScale,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '全屏字体大小 ${(subtitleFontScaleFS * 100).toStringAsFixed(1)}%',
                            'Full-screen font size ${(subtitleFontScaleFS * 100).toStringAsFixed(1)}%',
                          ),
                        ),
                        resetBtn(theme, '150.0%', () => updateFontScaleFS(1.5)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0.5,
                        max: 2.5,
                        value: subtitleFontScaleFS,
                        divisions: 200,
                        label:
                            '${(subtitleFontScaleFS * 100).toStringAsFixed(1)}%',
                        onChanged: updateFontScaleFS,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '字体粗细 ${subtitleFontWeight + 1}（可能无法精确调节）',
                            'Font weight ${subtitleFontWeight + 1} (approx.)',
                          ),
                        ),
                        resetBtn(theme, 6, () => updateFontWeight(5)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 8,
                        value: subtitleFontWeight.toDouble(),
                        divisions: 8,
                        label: '${subtitleFontWeight + 1}',
                        onChanged: updateFontWeight,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '描边粗细 $subtitleStrokeWidth',
                            'Outline width $subtitleStrokeWidth',
                          ),
                        ),
                        resetBtn(theme, 2.0, () => updateStrokeWidth(2.0)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 5,
                        value: subtitleStrokeWidth,
                        divisions: 10,
                        label: '$subtitleStrokeWidth',
                        onChanged: updateStrokeWidth,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '左右边距 $subtitlePaddingH',
                            'Side margins $subtitlePaddingH',
                          ),
                        ),
                        resetBtn(theme, 24, () => updateHorizontalPadding(24)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 100,
                        value: subtitlePaddingH.toDouble(),
                        divisions: 100,
                        label: '$subtitlePaddingH',
                        onChanged: updateHorizontalPadding,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '底部边距 $subtitlePaddingB',
                            'Bottom margin $subtitlePaddingB',
                          ),
                        ),
                        resetBtn(theme, 24, () => updateBottomPadding(24)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 200,
                        value: subtitlePaddingB.toDouble(),
                        divisions: 200,
                        label: '$subtitlePaddingB',
                        onChanged: updateBottomPadding,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi(
                            '背景不透明度 ${(subtitleBgOpacity * 100).toStringAsFixed(1)}%',
                            'Background opacity ${(subtitleBgOpacity * 100).toStringAsFixed(1)}%',
                          ),
                        ),
                        resetBtn(theme, '67%', () => updateOpacity(0.67)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 1,
                        divisions: 100,
                        value: subtitleBgOpacity,
                        onChanged: updateOpacity,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    )?.whenComplete(plPlayerController.putSubtitleSettings);
  }

  void showDanmakuPool() {
    final ctr = plPlayerController.danmakuController;
    if (ctr == null) return;
    showBottomSheet((context, setState) {
      final theme = Theme.of(context);
      return Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              height: 45,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(trUi('弹幕列表', 'Danmaku list')),
                  iconButton(
                    onPressed: () => setState(() {}),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Material(
                type: .transparency,
                clipBehavior: .hardEdge,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(12),
                ),
                child: CustomScrollView(
                  slivers: [
                    ?_buildDanmakuList(ctr.staticDanmaku.nonNulls.toList()),
                    ?_buildDanmakuList(
                      ctr.scrollDanmaku.expand((e) => e).toList(),
                    ),
                    ?_buildDanmakuList(ctr.specialDanmaku.toList()),
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget? _buildDanmakuList(List<DanmakuItem<DanmakuExtra>> list) {
    if (list.isEmpty) return null;

    return SliverList.builder(
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        final extra = item.content.extra! as VideoDanmaku;
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          onLongPress: () => Utils.copyText(item.content.text),
          title: Text(
            item.content.text,
            style: const TextStyle(fontSize: 14),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Builder(
                builder: (context) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    iconButton(
                      onPressed: () async {
                        if (await HeaderControl.likeDanmaku(
                              extra,
                              plPlayerController.cid!,
                            ) &&
                            context.mounted) {
                          (context as Element).markNeedsBuild();
                        }
                      },
                      icon: extra.isLike
                          ? const Icon(CustomIcons.player_dm_tip_like_solid)
                          : const Icon(CustomIcons.player_dm_tip_like),
                    ),
                    if (extra.like > 0)
                      Positioned(
                        left: 24.5,
                        top: 1.5,
                        child: Text(
                          extra.like.toString(),
                          style: const TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 0,
                            // fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (item.content.selfSend)
                iconButton(
                  onPressed: () => HeaderControl.deleteDanmaku(
                    extra.id,
                    plPlayerController.cid!,
                  ).then((_) => item.expired = true),
                  icon: const Icon(CustomIcons.player_dm_tip_recall),
                )
              else
                iconButton(
                  onPressed: () => HeaderControl.reportDanmaku(
                    context,
                    extra: extra,
                    ctr: plPlayerController,
                  ),
                  icon: const Icon(CustomIcons.player_dm_tip_back),
                ),
            ],
          ),
        );
      },
    );
  }

  late final isFileSource = videoDetailCtr.isFileSource;

  static const btnWidth = 42.0;
  static const btnHeight = 34.0;
  static const btnStyle = ButtonStyle(padding: WidgetStatePropertyAll(.zero));

  @override
  Widget build(BuildContext context) {
    if (isTelevision) return const SizedBox.shrink();
    final isFullScreen = this.isFullScreen;
    final isFSOrPip = isFullScreen || plPlayerController.isDesktopPip;
    final showFSActionItem =
        !isFileSource &&
        plPlayerController.showFSActionItem &&
        (isFSOrPip || isTelevision);
    showCurrTimeIfNeeded(isFullScreen);

    Widget? title;
    if (introController.videoDetail.value.title != null &&
        (isFullScreen ||
            ((!horizontalScreen || plPlayerController.isDesktopPip) &&
                !isPortrait))) {
      title = Padding(
        key: titleKey,
        padding: isPortrait
            ? EdgeInsets.zero
            : const EdgeInsets.only(right: 10),
        child: Obx(
          () {
            final videoDetail = introController.videoDetail.value;
            final String title;
            if (isFileSource || videoDetail.videos == 1) {
              title = videoDetail.title!;
            } else {
              title =
                  videoDetail.pages
                      ?.firstWhereOrNull(
                        (e) => e.cid == videoDetailCtr.cid.value,
                      )
                      ?.part ??
                  videoDetail.title!;
            }
            return MarqueeText(
              title,
              spacing: 30,
              velocity: 30,
              strutStyle: const StrutStyle(fontSize: 16, leading: 0),
              style: const TextStyle(color: Colors.white, fontSize: 16),
              provider: effectiveProvider,
            );
          },
        ),
      );
      if (introController.isShowOnlineTotal) {
        title = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            Obx(
              () => Text(
                trUi(
                  '${introController.total.value}人正在看',
                  '${introController.total.value} watching',
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        );
      }
    }

    return Padding(
      padding: const .symmetric(vertical: 12),
      child: Column(
        mainAxisSize: .min,
        children: [
          PlayerBar(
            left: Row(
              mainAxisSize: .min,
              children: [
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: IconButton(
                    tooltip: trUi('返回', 'Back'),
                    style: btnStyle,
                    icon: const Icon(
                      FontAwesomeIcons.arrowLeft,
                      size: 15,
                      color: Colors.white,
                    ),
                    onPressed: () =>
                        plPlayerController.onPopInvokedWithResult(false, null),
                  ),
                ),
                if (!plPlayerController.isDesktopPip &&
                    (!isFullScreen || !isPortrait))
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: trUi('返回主页', 'Home'),
                      style: btnStyle,
                      icon: const Icon(
                        FontAwesomeIcons.house,
                        size: 15,
                        color: Colors.white,
                      ),
                      onPressed: plPlayerController.onCloseAll,
                    ),
                  ),
              ],
            ),
            right: Row(
              mainAxisSize: .min,
              children: [
                // show current datetime
                ...?timeBatteryWidgets,
                if (PlatformUtils.isDesktop && !plPlayerController.isDesktopPip)
                  Obx(() {
                    final isAlwaysOnTop =
                        plPlayerController.isAlwaysOnTop.value;
                    return SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        style: btnStyle,
                        tooltip: trUi(
                          '${isAlwaysOnTop ? '取消' : ''}置顶',
                          isAlwaysOnTop ? 'Unpin' : 'Always on top',
                        ),
                        onPressed: () =>
                            plPlayerController.setAlwaysOnTop(!isAlwaysOnTop),
                        icon: isAlwaysOnTop
                            ? const Icon(
                                size: 19,
                                Icons.push_pin,
                                color: Colors.white,
                              )
                            : const Icon(
                                size: 19,
                                Icons.push_pin_outlined,
                                color: Colors.white,
                              ),
                      ),
                    );
                  }),
                if (!isFileSource) ...[
                  if (!isFSOrPip) ...[
                    if (videoDetailCtr.isUgc)
                      SizedBox(
                        width: btnWidth,
                        height: btnHeight,
                        child: IconButton(
                          tooltip: trUi('听音频', 'Audio only'),
                          style: btnStyle,
                          onPressed: videoDetailCtr.toAudioPage,
                          icon: const Icon(
                            Icons.headphones_outlined,
                            size: 19,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        tooltip: trUi('投屏', 'Cast'),
                        style: btnStyle,
                        onPressed: videoDetailCtr.onCast,
                        icon: const Icon(
                          Icons.cast,
                          size: 19,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (kDebugMode || plPlayerController.enableSponsorBlock)
                    SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        tooltip: trUi('提交片段', 'Submit segment'),
                        style: btnStyle,
                        onPressed: () => videoDetailCtr.onBlock(context),
                        icon: const Icon(
                          CustomIcons.shield_play_arrow,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
                if (plPlayerController.enableBlock)
                  Obx(
                    () => videoDetailCtr.segmentProgressList.isNotEmpty
                        ? SizedBox(
                            width: btnWidth,
                            height: btnHeight,
                            child: IconButton(
                              tooltip: trUi('片段信息', 'Segment info'),
                              style: btnStyle,
                              onPressed: videoDetailCtr.showSBDetail,
                              icon: const Icon(
                                MdiIcons.advertisements,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                if (!isPortrait || isFullScreen || PlatformUtils.isDesktop) ...[
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: trUi('发弹幕', 'Send danmaku'),
                      style: btnStyle,
                      onPressed: videoDetailCtr.showShootDanmakuSheet,
                      icon: const Icon(
                        Icons.comment_outlined,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: Obx(
                      () {
                        final enableShowDanmaku =
                            plPlayerController.enableShowDanmaku.value;
                        return IconButton(
                          tooltip: trUi(
                            "${enableShowDanmaku ? '关闭' : '开启'}弹幕",
                            enableShowDanmaku ? 'Hide danmaku' : 'Show danmaku',
                          ),
                          style: btnStyle,
                          onPressed: () {
                            final newVal = !enableShowDanmaku;
                            plPlayerController.enableShowDanmaku.value = newVal;
                            if (!plPlayerController.tempPlayerConf) {
                              setting.put(
                                SettingBoxKey.enableShowDanmaku,
                                newVal,
                              );
                            }
                          },
                          icon: enableShowDanmaku
                              ? const Icon(
                                  size: 20,
                                  CustomIcons.dm_on,
                                  color: Colors.white,
                                )
                              : const Icon(
                                  size: 20,
                                  CustomIcons.dm_off,
                                  color: Colors.white,
                                ),
                        );
                      },
                    ),
                  ),
                ],
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: IconButton(
                    tooltip: trUi('弹幕设置', 'Danmaku settings'),
                    style: btnStyle,
                    onPressed: showSetDanmaku,
                    icon: const Icon(
                      size: 20,
                      CustomIcons.dm_settings,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (Pref.showMobileFeatures &&
                    ((Platform.isAndroid && PiliAndroidHelper.isPipAvailable) ||
                        (Platform.isIOS && IOSPipHelper.isAvailable) ||
                        (PlatformUtils.isDesktop && !isFullScreen)))
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: trUi('画中画', 'Picture in picture'),
                      style: btnStyle,
                      onPressed: () {
                        if (PlatformUtils.isDesktop) {
                          plPlayerController.toggleDesktopPip();
                        } else {
                          plPlayerController.enterPip();
                        }
                      },
                      icon: const Icon(
                        Icons.picture_in_picture_outlined,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (!isTelevision)
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: trUi("更多设置", 'More settings'),
                      style: btnStyle,
                      onPressed: showSettingSheet,
                      icon: const Icon(
                        Icons.more_vert_outlined,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            title: title,
          ),
          if (showFSActionItem)
            Row(
              mainAxisAlignment: .end,
              crossAxisAlignment: .start,
              children: [
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      icon: const Icon(
                        FontAwesomeIcons.thumbsUp,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.solidThumbsUp),
                      selectStatus: introController.hasLike.value,
                      semanticsLabel: trUi('点赞', 'Like'),
                      animation: introController.tripleAnimation,
                      onStartTriple: () {
                        plPlayerController.tripling = true;
                        introController.onStartTriple();
                      },
                      onCancelTriple: ([bool isTapUp = false]) {
                        plPlayerController
                          ..tripling = false
                          ..hideTaskControls();
                        introController.onCancelTriple(isTapUp);
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      animation: introController.tripleAnimation,
                      icon: const Icon(
                        FontAwesomeIcons.b,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.b),
                      onTap: introController.actionCoinVideo,
                      selectStatus: introController.hasCoin,
                      semanticsLabel: trUi('投币', 'Send coins'),
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      animation: introController.tripleAnimation,
                      icon: const Icon(
                        FontAwesomeIcons.star,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.solidStar),
                      onTap: () => introController.showFavBottomSheet(context),
                      onLongPress: () => introController.showFavBottomSheet(
                        context,
                        isLongPress: true,
                      ),
                      selectStatus: introController.hasFav.value,
                      semanticsLabel: trUi('收藏', 'Favorite'),
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: ActionItem(
                    expand: false,
                    icon: const Icon(CustomIcons.download, color: Colors.white),
                    onTap: () => videoDetailCtr.onDownload(context),
                    text: trUi('缓存', 'Download'),
                    semanticsLabel: trUi('缓存', 'Download'),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: ActionItem(
                    expand: false,
                    icon: const Icon(
                      FontAwesomeIcons.shareFromSquare,
                      color: Colors.white,
                    ),
                    onTap: () => introController.actionShareVideo(context),
                    semanticsLabel: trUi('分享', 'Share'),
                  ),
                ),
                if (isTelevision)
                  const SizedBox(width: kMinInteractiveDimension + 16),
              ],
            ),
        ],
      ),
    );
  }
}
