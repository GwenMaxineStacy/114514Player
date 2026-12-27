import 'package:PiliPlus/common/widgets/modal_bottom_sheet_layout.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/search/video_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

mixin SearchVideoMixin on SearchVideoController {
  late bool _hasJump2Video = false;

  @override
  void onInit() {
    super.onInit();
    _jump2Video();
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<SearchVideoData> response) {
    if (isRefresh && !_hasJump2Video) {
      _hasJump2Video = true;
      _onPushDetail(response.response.list);
    }
    return super.customHandleResponse(isRefresh, response);
  }

  void _onPushDetail(List<SearchVideoItemModel>? resultList) {
    try {
      final aid = int.tryParse(keyword);
      if (aid != null && resultList?.firstOrNull?.aid == aid) {
        PiliScheme.videoPush(aid, null, showDialog: false);
      }
    } catch (_) {}
  }

  void _jump2Video() {
    if (IdUtils.avRegexExact.hasMatch(keyword)) {
      _hasJump2Video = true;
      PiliScheme.videoPush(
        int.parse(keyword.substring(2)),
        null,
        showDialog: false,
      );
    } else if (IdUtils.bvRegexExact.hasMatch(keyword)) {
      _hasJump2Video = true;
      PiliScheme.videoPush(null, keyword, showDialog: false);
    }
  }
}

class SearchVideoController
    extends SearchPanelController<SearchVideoData, SearchVideoItemModel> {
  SearchVideoController({
    required super.keyword,
    required super.searchType,
    required super.tag,
  });

  @override
  void onInit() {
    super.onInit();
    videoDurationType = .all;
    videoZoneType = .all;
    DateTime now = DateTime.now();
    pubBeginDate = DateTime(now.year, now.month, 1, 0, 0, 0);
    pubEndDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
  }

  @override
  List<SearchVideoItemModel>? getDataList(SearchVideoData response) {
    return response.list;
  }

  final Rx<ArchiveFilterType> selectedType = ArchiveFilterType.totalrank.obs;
  VideoPubTimeType? pubTimeType = VideoPubTimeType.all;
  late DateTime pubBeginDate;
  late DateTime pubEndDate;
  bool customPubBeginDate = false;
  bool customPubEndDate = false;

  void onShowFilterDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(),
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          Widget dateWidget([bool isFirst = true]) {
            final enable =
                pubTimeType == null &&
                (isFirst ? customPubBeginDate : customPubEndDate);
            return SearchText(
              text: DateFormatUtils.longFormat.format(
                isFirst ? pubBeginDate : pubEndDate,
              ),
              textAlign: TextAlign.center,
              onTap: (text) {
                showDatePicker(
                  context: context,
                  initialDate: isFirst ? pubBeginDate : pubEndDate,
                  firstDate: isFirst ? DateTime(2009, 6, 26) : pubBeginDate,
                  lastDate: isFirst ? pubEndDate : DateTime.now(),
                ).then((selectedDate) {
                  if (selectedDate != null) {
                    if (isFirst) {
                      customPubBeginDate = true;
                      pubBeginDate = selectedDate;
                    } else {
                      customPubEndDate = true;
                      pubEndDate = selectedDate;
                    }
                    pubTimeType = null;
                    SmartDialog.dismiss();
                    pubBegin =
                        DateTime(
                          pubBeginDate.year,
                          pubBeginDate.month,
                          pubBeginDate.day,
                          0,
                          0,
                          0,
                        ).millisecondsSinceEpoch ~/
                        1000;
                    pubEnd =
                        DateTime(
                          pubEndDate.year,
                          pubEndDate.month,
                          pubEndDate.day,
                          23,
                          59,
                          59,
                        ).millisecondsSinceEpoch ~/
                        1000;
                    setState(() {});
                    onSortSearch(getBack: false);
                  }
                });
              },
              bgColor: enable
                  ? theme.colorScheme.secondaryContainer
                  : theme.colorScheme.outline.withValues(alpha: 0.1),
              textColor: enable
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.outline.withValues(alpha: 0.8),
            );
          }

          final child = SingleChildScrollView(
            child: ViewSafeArea.bottom(
              minTop: 20,
              minLeft: 16,
              minRight: 16,
              minBottom: 100,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Text(
                    trUi('发布时间', 'Upload date'),
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: VideoPubTimeType.values.map(
                      (e) {
                        final isCurr = e == pubTimeType;
                        return SearchText(
                          autofocus: isTelevision && e == (pubTimeType ?? .all),
                          text: e.uiLabel,
                          onTap: (text) {
                            pubTimeType = e;
                            DateTime now = DateTime.now();
                            if (e == VideoPubTimeType.all) {
                              pubBegin = null;
                              pubEnd = null;
                            } else {
                              pubBegin =
                                  DateTime(
                                    now.year,
                                    now.month,
                                    now.day -
                                        (e == VideoPubTimeType.day
                                            ? 0
                                            : e == VideoPubTimeType.week
                                            ? 6
                                            : 179),
                                    0,
                                    0,
                                    0,
                                  ).millisecondsSinceEpoch ~/
                                  1000;
                              pubEnd =
                                  DateTime(
                                    now.year,
                                    now.month,
                                    now.day,
                                    23,
                                    59,
                                    59,
                                  ).millisecondsSinceEpoch ~/
                                  1000;
                            }
                            onSortSearch();
                          },
                          bgColor: isCurr
                              ? theme.colorScheme.secondaryContainer
                              : null,
                          textColor: isCurr
                              ? theme.colorScheme.onSecondaryContainer
                              : null,
                        );
                      },
                    ).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(child: dateWidget()),
                      Text(trUi('至', 'to'), style: TextStyle(fontSize: 13)),
                      Expanded(child: dateWidget(false)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    trUi('内容时长', 'Duration'),
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: VideoDurationType.values.map(
                      (e) {
                        final isCurr = e == videoDurationType;
                        return SearchText(
                          text: e.uiLabel,
                          onTap: (_) {
                            videoDurationType = e;
                            onSortSearch(label: e.uiLabel);
                          },
                          bgColor: isCurr
                              ? theme.colorScheme.secondaryContainer
                              : null,
                          textColor: isCurr
                              ? theme.colorScheme.onSecondaryContainer
                              : null,
                        );
                      },
                    ).toList(),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    trUi('内容分区', 'Category'),
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: VideoZoneType.values.map(
                      (e) {
                        final isCurr = e == videoZoneType;
                        return SearchText(
                          text: e.uiLabel,
                          onTap: (_) {
                            videoZoneType = e;
                            onSortSearch(label: e.uiLabel);
                          },
                          bgColor: isCurr
                              ? theme.colorScheme.secondaryContainer
                              : null,
                          textColor: isCurr
                              ? theme.colorScheme.onSecondaryContainer
                              : null,
                        );
                      },
                    ).toList(),
                  ),
                ],
              ),
            ),
          );
          return ModalBottomSheetLayout.width(child: child);
        },
      ),
    );
  }
}

extension on VideoPubTimeType {
  String get uiLabel => trUi(label, switch (this) {
    VideoPubTimeType.all => 'Any time',
    VideoPubTimeType.day => 'Past day',
    VideoPubTimeType.week => 'Past week',
    VideoPubTimeType.halfYear => 'Past 6 months',
  });
}

extension on VideoDurationType {
  String get uiLabel => trUi(label, switch (this) {
    VideoDurationType.all => 'Any length',
    VideoDurationType.tenMins => '0–10 min',
    VideoDurationType.halfHour => '10–30 min',
    VideoDurationType.hour => '30–60 min',
    VideoDurationType.hourPlus => '60+ min',
  });
}

extension on VideoZoneType {
  String get uiLabel => trUi(label, switch (this) {
    VideoZoneType.all => 'All',
    VideoZoneType.douga => 'Animation',
    VideoZoneType.anime => 'Anime',
    VideoZoneType.guochuang => 'Chinese animation',
    VideoZoneType.music => 'Music',
    VideoZoneType.dance => 'Dance',
    VideoZoneType.game => 'Gaming',
    VideoZoneType.knowledge => 'Knowledge',
    VideoZoneType.tech => 'Tech',
    VideoZoneType.sports => 'Sports',
    VideoZoneType.car => 'Cars',
    VideoZoneType.life => 'Lifestyle',
    VideoZoneType.food => 'Food',
    VideoZoneType.animal => 'Animals',
    VideoZoneType.kichiku => 'Remixes',
    VideoZoneType.fashion => 'Fashion',
    VideoZoneType.info => 'News',
    VideoZoneType.ent => 'Entertainment',
    VideoZoneType.cinephile => 'Film & TV',
    VideoZoneType.documentary => 'Documentaries',
    VideoZoneType.movie => 'Movies',
    VideoZoneType.tv => 'TV',
  });
}
