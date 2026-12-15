import 'package:PiliPlus/plugin/pl_player/playback.dart';

import 'dart:async' show StreamSubscription, Timer;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/plugin/pl_player/player_label.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

mixin BlockConfigMixin {
  late final pgcSkipType = Pref.pgcSkipType;
  late final enablePgcSkip = pgcSkipType != SkipType.disable;
  late final enableSponsorBlock = Pref.enableSponsorBlock;
  late final enableBlock = enableSponsorBlock || enablePgcSkip;
  late final blockColor = Pref.blockColor;
  late final blockLimit = Pref.blockLimit * 1000;
  late final blockSettings = Pref.blockSettings;
  late final enableList = blockSettings
      .where((item) => item.second != SkipType.disable)
      .map((item) => item.first.name)
      .toSet();

  Color _getColor(SegmentType segment) => blockColor[segment.index];
}

enum TvSkipState { manual, skipped, undone }

mixin BlockMixin on GetxController {
  int? _lastBlockPos;
  BlockConfigMixin get blockConfig;
  StreamSubscription<Duration>? _blockListener;
  StreamSubscription<Duration>? get blockListener => _blockListener;
  late final List<SegmentModel> _segmentList = <SegmentModel>[];
  Iterable<SegmentModel> get playbackSegments => _segmentList;
  final tvSkipNotice = ValueNotifier<({SegmentModel item, TvSkipState state})?>(
    null,
  );
  Timer? _noticeTimer;

  void clearSkipNotice() {
    _noticeTimer?.cancel();
    tvSkipNotice.value = null;
  }

  void _notice(SegmentModel item, TvSkipState state) {
    _noticeTimer?.cancel();
    tvSkipNotice.value = (item: item, state: state);
    _noticeTimer = Timer(const Duration(seconds: 5), clearSkipNotice);
  }

  bool toggleTvSkip({required bool undo}) {
    final notice = tvSkipNotice.value;
    if (notice == null || (notice.state == TvSkipState.skipped) != undo) {
      return false;
    }
    final item = notice.item;
    watchSegmentOnce(undo ? item : null);
    if (notice.state == TvSkipState.manual) {
      clearSkipNotice();
      onSkip(item);
      return true;
    }
    _notice(item, undo ? .undone : .skipped);
    seekTo(Duration(milliseconds: undo ? item.segment.$1 : item.segment.$2));
    return true;
  }

  SegmentModel? _watchOnce;
  bool _enteredSegment = false;

  void watchSegmentOnce(SegmentModel? segment) {
    _watchOnce = segment;
    _enteredSegment = false;
  }

  List<int> get highlightPositions => ({
    for (final item in _segmentList)
      if (item.segmentType == SegmentType.poi_highlight) item.segment.$1,
  }.toList()..sort());
  late final RxList<Segment> segmentProgressList = <Segment>[].obs;

  Timer? _skipTimer;
  late final listKey = GlobalKey<AnimatedListState>();
  late final List<Object> listData = [];

  RxString? get videoLabel => null;
  Playback? get player;
  bool get autoPlay;
  int? get timeLength;
  bool get preInitPlayer;
  int get currPosInMilliseconds;
  bool get isFullScreen => false;

  bool get isUgc;
  bool get isFileSource => false;
  late final isBlock = isUgc || !blockConfig.enablePgcSkip;

  int _queryGeneration = 0;

  Future<void> querySponsorBlock({
    required String bvid,
    required int cid,
  }) async {
    resetBlock();
    final generation = _queryGeneration;
    final result = await SponsorBlock.getSkipSegments(bvid: bvid, cid: cid);
    if (isClosed || generation != _queryGeneration) return;
    switch (result) {
      case Success<List<SegmentItemModel>>(:final response):
        handleSBData(response);
      case Error(:final code) when code != 404:
        if (kDebugMode) {
          result.toast();
        }
      default:
    }
  }

  Future<void> initSkip() async {
    if (isClosed) return;
    if (_segmentList.isNotEmpty) {
      final current = player;
      if (current == null) return;
      final generation = _queryGeneration;
      _blockListener?.cancel();
      if (!isTelevision) await current.stream.buffer.first;
      if (isClosed || generation != _queryGeneration || current != player) {
        return;
      }
      _blockListener = current.stream.position.listen(_onPosChanged);
    }
  }

  void _onPosChanged(Duration position) {
    final notice = tvSkipNotice.value;
    if (notice != null &&
        notice.state == TvSkipState.manual &&
        !notice.item.segment.contains(position.inMilliseconds)) {
      clearSkipNotice();
    }
    final watch = _watchOnce;
    if (watch != null) {
      if (watch.segment.contains(position.inMilliseconds)) {
        _enteredSegment = true;
        return;
      }
      if (_enteredSegment) {
        watchSegmentOnce(null);
        if (notice?.state == TvSkipState.undone) clearSkipNotice();
      }
    }
    final currentPos = position.inSeconds;
    if (currentPos != _lastBlockPos) {
      _lastBlockPos = currentPos;
      final msPos = position.inMilliseconds;
      for (SegmentModel item in _segmentList) {
        // if (kDebugMode) {
        //   debugPrint(
        //       '${position.inSeconds},,${item.segment.first},,${item.segment.second},,${item.skipType.name},,${item.hasSkipped}');
        // }
        if (msPos >= item.segment.$1 && msPos < item.segment.$2) {
          switch (item.skipType) {
            case SkipType.alwaysSkip:
              onSkip(item);
              break;
            case SkipType.skipOnce:
              if (!item.hasSkipped) {
                item.hasSkipped = true;
                onSkip(item);
              }
              break;
            case SkipType.skipManually:
              if (!item.hasSkipped) {
                item.hasSkipped = true;
                if (isTelevision) {
                  _notice(item, .manual);
                } else {
                  onAddItem(item);
                }
              }
              break;
            default:
              break;
          }
          break;
        } else {
          switch (item.skipType) {
            case .skipManually:
              item.hasSkipped = false;
            default:
          }
        }
      }
    }
  }

  void handleSBData(List<SegmentItemModel> list) {
    if (isClosed) return;

    if (list.isNotEmpty) {
      try {
        final duration = list.first.videoDuration ?? timeLength!;
        // segmentList
        _segmentList.addAll(
          list
              .where(
                (item) =>
                    blockConfig.enableList.contains(item.category) &&
                    item.segment[1] >= item.segment[0],
              )
              .map(
                (item) {
                  final segmentModel = SegmentModel.fromItemModel(
                    item,
                    isBlock ? blockConfig : null,
                  );
                  if (segmentModel.segment == const (0, 0)) {
                    videoLabel?.value +=
                        '${videoLabel!.value.isNotEmpty ? '/' : ''}${playerLabel(segmentModel.segmentType.title)}';
                  }

                  return segmentModel;
                },
              ),
        );

        // _segmentProgressList
        segmentProgressList.addAll(
          _segmentList.map((e) {
            double start = (e.segment.$1 / duration).clamp(0.0, 1.0);
            double end = (e.segment.$2 / duration).clamp(0.0, 1.0);
            return Segment(
              start: start,
              end: end,
              color: blockConfig._getColor(e.segmentType),
            );
          }),
        );

        if (_blockListener == null && (autoPlay || preInitPlayer)) {
          initSkip();
        }
      } catch (e) {
        if (kDebugMode) debugPrint('failed to parse sponsorblock: $e');
      }
    }
  }

  void onAddItem(Object item) {
    if (listData.contains(item)) return;
    listData.insert(0, item);
    listKey.currentState?.insertItem(0);
    _skipTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (listData.isNotEmpty) {
        onRemoveItem(listData.length - 1, listData.last);
      }
    });
  }

  void onRemoveItem(int index, Object item) {
    EasyThrottle.throttle(
      'onRemoveItem',
      const Duration(milliseconds: 500),
      () {
        try {
          listData.removeAt(index);
          if (listData.isEmpty) {
            _stopSkipTimer();
          }
          listKey.currentState?.removeItem(
            index,
            (context, animation) => buildItem(item, animation),
          );
        } catch (_) {}
      },
    );
  }

  Widget buildItem(Object item, Animation<double> animation) =>
      throw UnimplementedError();

  void _stopSkipTimer() {
    if (_skipTimer != null) {
      _skipTimer!.cancel();
      _skipTimer = null;
    }
  }

  Future<void>? seekTo(Duration duration);

  void _skipToast(SegmentModel item) {
    if (isTelevision &&
        (item.skipType == SkipType.skipManually || Pref.blockToast) &&
        item.segment.$2 > item.segment.$1) {
      _notice(item, .skipped);
    } else if (autoPlay && Pref.blockToast) {
      _showBlockToast(
        trUi(
          '已跳过${item.segmentType.shortTitle}片段',
          'Skipped: ${playerLabel(item.segmentType.shortTitle)}',
        ),
      );
    }
    if (isBlock && Pref.blockTrack) {
      SponsorBlock.viewedVideoSponsorTime(item.uuid);
    }
  }

  Future<void> onSkip(SegmentModel item, {bool isSkip = true}) async {
    final generation = _queryGeneration;
    try {
      await seekTo(Duration(milliseconds: item.segment.$2));
      if (isClosed || generation != _queryGeneration) return;
      if (isSkip) {
        _skipToast(item);
      } else {
        _showBlockToast(
          trUi(
            '已跳至${item.segmentType.shortTitle}',
            'Jumped to: ${playerLabel(item.segmentType.shortTitle)}',
          ),
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('failed to skip: $e');
      if (isSkip) {
        _showBlockToast(
          trUi(
            '${item.segmentType.shortTitle}片段跳过失败',
            'Could not skip: ${playerLabel(item.segmentType.shortTitle)}',
          ),
        );
      } else {
        _showBlockToast(trUi('跳转失败', 'Could not jump'));
      }
    }
  }

  void _showBlockToast(String msg) {
    SmartDialog.showToast(
      msg,
      alignment: isFullScreen ? const Alignment(0, 0.7) : null,
    );
  }

  void _showVoteDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: [
          DialogOption(
            child: Text(
              trUi('赞成票', 'Upvote'),
              style: const TextStyle(fontSize: 14),
            ),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 1);
            },
          ),
          DialogOption(
            child: Text(
              trUi('反对票', 'Downvote'),
              style: const TextStyle(fontSize: 14),
            ),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 0);
            },
          ),
          DialogOption(
            child: Text(
              trUi('更改类别', 'Change category'),
              style: const TextStyle(fontSize: 14),
            ),
            onPressed: () {
              Get.back();
              _showCategoryDialog(segment);
            },
          ),
        ],
      ),
    );
  }

  void _doVote(String uuid, int type) =>
      SponsorBlock.voteOnSponsorTime(
        uuid: uuid,
        type: type,
      ).then(
        (i) => SmartDialog.showToast(
          i.isSuccess
              ? trUi('投票成功', 'Vote submitted')
              : trUi('投票失败: $i', 'Vote failed: $i'),
        ),
      );

  void _showCategoryDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: SegmentType.values
            .map(
              (item) => ListTile(
                dense: true,
                onTap: () {
                  Get.back();
                  SponsorBlock.voteOnSponsorTime(
                    uuid: segment.uuid,
                    category: item,
                  ).then((i) {
                    SmartDialog.showToast(
                      trUi(
                        '类别更改${i.isSuccess ? '成功' : '失败: $i'}',
                        i.isSuccess
                            ? 'Category changed'
                            : 'Could not change category: $i',
                      ),
                    );
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${playerLabel(item.title)}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void showSBDetail() {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: _segmentList
            .map(
              (item) => ListTile(
                onTap: () {
                  Get.back();
                  if (isBlock) {
                    _showVoteDialog(item);
                  }
                },
                dense: true,
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item.segmentType),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${playerLabel(item.segmentType.title)}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                subtitle: Text(
                  '${DurationUtils.formatDuration(item.segment.$1 / 1000)} ${trUi('至', 'to')} ${DurationUtils.formatDuration(item.segment.$2 / 1000)}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      playerLabel(item.skipType.label),
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.segment.$2 != 0)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: item.skipType == SkipType.showOnly
                              ? trUi('跳至此片段', 'Jump to segment')
                              : trUi('跳过此片段', 'Skip segment'),
                          onPressed: () {
                            Get.back();
                            onSkip(
                              item,
                              isSkip: item.skipType != SkipType.showOnly,
                            );
                          },
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            item.skipType == SkipType.showOnly
                                ? Icons.my_location
                                : MdiIcons.debugStepOver,
                            size: 18,
                            color: ColorScheme.of(
                              context,
                            ).onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 10),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void cancelBlockListener() {
    if (_blockListener != null) {
      _blockListener!.cancel();
      _blockListener = null;
    }
  }

  void resetBlock() {
    clearSkipNotice();
    watchSegmentOnce(null);
    _queryGeneration++;
    cancelBlockListener();
    _lastBlockPos = null;
    videoLabel?.value = '';
    _segmentList.clear();
    segmentProgressList.clear();
  }

  Duration? getFirstSegment([int pos = 0]) {
    for (var i in _segmentList..sort()) {
      final (start, end) = i.segment;
      if (start == end) {
        continue;
      } else if (start - pos < 100) {
        if (switch (i.skipType) {
          .alwaysSkip => true,
          .skipOnce => !i.hasSkipped,
          _ => false,
        }) {
          _skipToast(i);
          i.hasSkipped = true;
          pos = math.max(pos, i.segment.$2);
        }
      } else {
        break;
      }
    }
    if (pos != 0) {
      return Duration(milliseconds: pos);
    }
    return null;
  }

  @override
  void onClose() {
    _stopSkipTimer();
    if (blockConfig.enableBlock) {
      resetBlock();
    }
    _noticeTimer?.cancel();
    tvSkipNotice.dispose();
    super.onClose();
  }
}
