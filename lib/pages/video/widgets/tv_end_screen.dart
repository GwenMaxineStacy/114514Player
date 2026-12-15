import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart'
    show pushVideoH;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

typedef TvEndCard = ({String title, String? cover, VoidCallback play});

class TvEndScreen extends StatefulWidget {
  const TvEndScreen({
    super.key,
    required this.rows,
    required this.replay,
    this.cover = '',
    this.related,
  });
  final Map<String, List<TvEndCard>> rows;
  final VoidCallback replay;
  final String cover;
  final Future<List<TvEndCard>>? related;

  static TvEndScreen forVideo(
    CommonIntroController intro, {
    VoidCallback? onSelect,
  }) {
    final detail = intro.videoDetailCtr;
    final video = intro.videoDetail.value;
    final rows = <String, List<TvEndCard>>{};
    final seen = <int>{intro.cid.value};
    TvEndCard card(BaseEpisodeItem item) {
      final title = switch (item) {
        Part() => 'P${item.page ?? ''}  ${item.part ?? ''}',
        pgc.EpisodeItem() => item.showTitle ?? item.longTitle ?? item.title,
        _ => item.title,
      };
      return (
        title: title ?? video.title ?? '',
        cover: item is Part
            ? item.firstFrame ?? detail.cover.value
            : item.cover,
        play: () {
          onSelect?.call();
          intro.onChangeEpisode(item);
        },
      );
    }

    void addFollowing(String label, List<BaseEpisodeItem> list, int? cid) {
      final index = list.indexWhere(
        (e) =>
            e.cid == cid ||
            (e is! Part &&
                e.bvid != null &&
                e.bvid == intro.bvid &&
                intro is UgcIntroController),
      );
      if (index < 0) return;
      final cards = list
          .skip(index + 1)
          .where((item) => item.cid != null && seen.add(item.cid!))
          .take(3)
          .map(card)
          .toList();
      if (cards.isNotEmpty) rows[label] = cards;
    }

    Future<List<TvEndCard>> recommendations() async {
      final bvid = intro.bvid;
      final cached = Get.isRegistered<RelatedController>(tag: intro.heroTag)
          ? Get.find<RelatedController>(tag: intro.heroTag)
          : null;
      final state = cached?.bvid == bvid ? cached?.loadingState.value : null;
      final result = state is Success
          ? state
          : await VideoHttp.relatedVideoList(bvid: bvid);
      if (result case Success(:final response?)) {
        return [
          for (final item
              in response
                  .where(
                    (e) =>
                        e.bvid != null &&
                        e.bvid != bvid &&
                        (e.cid == null || seen.add(e.cid!)),
                  )
                  .take(3))
            (
              title: item.title,
              cover: item.cover,
              play: () => pushVideoH(item),
            ),
        ];
      }
      return [];
    }

    if (intro is LocalIntroController) {
      final start = intro.index.value + 1;
      final cards = <TvEndCard>[
        for (var i = start; i < intro.list.length && i < start + 3; i++)
          (
            title: intro.list[i].showTitle,
            cover: null,
            play: () {
              onSelect?.call();
              intro.playIndex(i);
            },
          ),
      ];
      if (cards.isNotEmpty) rows[trUi('播放列表', 'Playlist')] = cards;
    } else if (intro is PgcIntroController) {
      addFollowing(trUi('接下来', 'Up next'), intro.episodes, intro.cid.value);
    } else if (intro is UgcIntroController) {
      if (video.hasParts) {
        addFollowing(trUi('分 P', 'Parts'), video.pages!, intro.cid.value);
      }
      if (detail.isPlayAll) {
        addFollowing(
          trUi('播放列表', 'Playlist'),
          detail.mediaList,
          intro.seasonCid ?? intro.cid.value,
        );
      } else if (video.hasSeason) {
        addFollowing(trUi('合集', 'Collection'), [
          for (final section in video.ugcSeason!.sections ?? [])
            ...?section.episodes,
        ], intro.seasonCid ?? intro.cid.value);
      }
    }
    return TvEndScreen(
      key: UniqueKey(),
      cover: detail.cover.value,
      rows: rows,
      replay: () {
        onSelect?.call();
        detail.plPlayerController.play(repeat: true);
      },
      related:
          intro is UgcIntroController &&
              detail.plPlayerController.showRelatedVideo
          ? recommendations()
          : null,
    );
  }

  @override
  State<TvEndScreen> createState() => _TvEndScreenState();
}

class _TvEndScreenState extends State<TvEndScreen> {
  late final rows = {
    for (final entry in widget.rows.entries)
      if (entry.value.isNotEmpty) entry.key: entry.value,
  };
  int row = 0;
  late int column = rows.isEmpty ? -1 : 0;
  bool interacted = false;

  @override
  void initState() {
    super.initState();
    widget.related?.then((cards) {
      if (!mounted || cards.isEmpty) return;
      setState(() {
        if (rows.isEmpty && !interacted) column = 0;
        rows[trUi('推荐视频', 'Recommended')] = cards;
      });
    }, onError: (Object _) {});
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .enter || key == .select || key == .numpadEnter) {
      if (event is KeyDownEvent && !event.synthesized) {
        interacted = true;
        final play = column < 0
            ? widget.replay
            : rows.values.elementAt(row)[column].play;
        play();
      }
      return .handled;
    }
    if (key != .arrowLeft &&
        key != .arrowRight &&
        key != .arrowUp &&
        key != .arrowDown) {
      return .ignored;
    }
    if (event is! KeyUpEvent && !event.synthesized) {
      interacted = true;
      if (rows.isEmpty) return .handled;
      setState(() {
        if (key == .arrowLeft) column--;
        if (key == .arrowRight) column++;
        if (column >= 0) {
          if (key == .arrowUp && row > 0) row--;
          if (key == .arrowDown && row + 1 < rows.length) row++;
        }
        final count = rows.values.elementAt(row).length.clamp(1, 3);
        column = column.clamp(-1, count - 1);
      });
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) => TvPlaybackSurface(
    onKeyEvent: _key,
    child: LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          if (widget.cover.trim().isNotEmpty)
            ExcludeSemantics(
              child: Image(
                image: CachedNetworkImageProvider(
                  ImageUtils.safeThumbnailUrl(widget.cover.trim()),
                ),
                fit: BoxFit.cover,
                // Keep the underlying video visible if the cover is unavailable.
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          _layout(context, constraints.maxWidth < 700),
        ],
      ),
    ),
  );

  Widget _layout(BuildContext context, bool compact) {
    final accent = Theme.of(context).colorScheme.primary;
    final focused = Focus.of(context).hasPrimaryFocus;
    final replayFocused = focused && column < 0;
    return Material(
      color: const Color(0x88121416),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 32,
            vertical: 16,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: compact ? 52 : 88,
                child: Center(
                  child: CircleAvatar(
                    radius: compact ? 22 : 31,
                    backgroundColor: replayFocused ? accent : Colors.white12,
                    child: Icon(
                      Icons.replay_rounded,
                      size: compact ? 28 : 38,
                      semanticLabel: trUi('重播', 'Replay'),
                      color: replayFocused
                          ? Theme.of(context).colorScheme.onPrimary
                          : Colors.white,
                    ),
                  ),
                ),
              ),
              if (rows.isNotEmpty)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final (r, entry) in rows.entries.indexed)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.only(
                              left: 12,
                              bottom: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  entry.key,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Flexible(
                                  child: Row(
                                    children: [
                                      for (var c = 0; c < 3; c++)
                                        Expanded(
                                          child: c >= entry.value.length
                                              ? const SizedBox.shrink()
                                              : Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 10,
                                                      ),
                                                  child: AspectRatio(
                                                    aspectRatio: 16 / 9,
                                                    child: _card(
                                                      entry.value[c],
                                                      focused &&
                                                          r == row &&
                                                          c == column,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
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

  Widget _card(TvEndCard item, bool selected) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      color: selected ? Colors.white : Colors.transparent,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: LayoutBuilder(
        builder: (_, box) => Stack(
          fit: StackFit.expand,
          children: [
            if (item.cover?.isNotEmpty == true)
              NetworkImgLayer(
                src: item.cover,
                width: box.maxWidth,
                height: box.maxHeight,
                cacheWidth: true,
              )
            else
              const ColoredBox(
                color: Color(0xFF323638),
                child: Icon(
                  Icons.video_library_outlined,
                  color: Colors.white54,
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
