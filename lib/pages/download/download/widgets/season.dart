import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/select_mask.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_info.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/download/download_menu.dart';
import 'package:PiliPlus/pages/download/page/view.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:material_ui/material_ui.dart';

class SeasonInfoItem extends StatelessWidget {
  const SeasonInfoItem({
    super.key,
    this.autofocus = false,
    required this.controller,
    required this.downloadService,
    required this.season,
    required this.seasonInfo,
    required this.enableMultiSelect,
    required this.progress,
    required this.updateSeasonDm,
    required this.updateSeasonSeg,
    required this.updateSeasonVolume,
    required this.updateSeasonPlayInfo,
    required this.updateSeasonSeasonInfo,
  });

  final bool autofocus;
  final BaseMultiSelectMixin<DownloadSeasonInfo> controller;
  final DownloadService downloadService;
  final DownloadSeasonInfo season;
  final SeasonInfo seasonInfo;
  final bool enableMultiSelect;
  final ChangeNotifier progress;
  final ValueChanged<DownloadSeasonInfo> updateSeasonDm;
  final ValueChanged<DownloadSeasonInfo> updateSeasonSeg;
  final ValueChanged<DownloadSeasonInfo> updateSeasonVolume;
  final ValueChanged<DownloadSeasonInfo> updateSeasonPlayInfo;
  final ValueChanged<DownloadSeasonInfo> updateSeasonSeasonInfo;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final videoCount = season.pages.fold(0, (a, b) => a + b.entries.length);

    return Material(
      type: MaterialType.transparency,
      child: DownloadInkWell(
        autofocus: autofocus,
        onDelete: enableMultiSelect
            ? null
            : () async {
                for (final pageInfo in season.pages) {
                  await GStorage.watchProgress.deleteAll(
                    pageInfo.entries.map((e) => e.cid.toString()),
                  );
                  downloadService.deletePage(pageDirPath: pageInfo.dirPath);
                }
              },
        managementOptions: () => {
          trUi('更新弹幕', 'Update danmaku'): () => updateSeasonDm(season),
          trUi('更新片段', 'Update segments'): () => updateSeasonSeg(season),
          trUi('更新合集信息', 'Update collection info'): () =>
              updateSeasonSeasonInfo(season),
          trUi('更新音量均衡', 'Update volume normalization'): () =>
              updateSeasonVolume(season),
          trUi('更新字幕、分段信息', 'Update subtitles and chapters'): () =>
              updateSeasonPlayInfo(season),
        },
        onTap: () {
          if (controller.enableMultiSelect.value) {
            controller.onSelect(season);
            return;
          }
          Get.to(
            DownloadPagePage(
              seasonInfo: seasonInfo,
              progress: progress,
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Style.safeSpace,
            vertical: 5,
          ),
          child: Row(
            spacing: 10,
            children: [
              Stack(
                clipBehavior: .none,
                children: [
                  AspectRatio(
                    aspectRatio: Style.aspectRatio,
                    child: LayoutBuilder(
                      builder: (context, constraints) => NetworkImgLayer(
                        src: seasonInfo.cover,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                    ),
                  ),
                  PBadge(text: trUi('合集', 'Collection'), top: 6.0, right: 6.0),
                  PBadge(
                    text: trUi('$videoCount个视频', 'Videos: $videoCount'),
                    right: 6.0,
                    bottom: 6.0,
                    isBold: false,
                    type: .gray,
                  ),
                  Positioned.fill(
                    child: selectMask(colorScheme, season.checked),
                  ),
                ],
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        seasonInfo.title,
                        textAlign: TextAlign.start,
                        style: const TextStyle(
                          height: 1.42,
                          letterSpacing: 0.3,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Row(
                      crossAxisAlignment: .end,
                      mainAxisAlignment: .spaceBetween,
                      children: [
                        Text(
                          seasonInfo.uname,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.6,
                            color: colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
