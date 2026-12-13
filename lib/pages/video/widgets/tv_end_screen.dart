import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

typedef TvEndCard = ({String title, String? cover, VoidCallback play});

class TvEndScreen extends StatefulWidget {
  const TvEndScreen({
    super.key,
    required this.rows,
    required this.replay,
    this.related,
  });
  final Map<String, List<TvEndCard>> rows;
  final VoidCallback replay;
  final Future<List<TvEndCard>>? related;

  Future<VoidCallback?> showWhileEnded(
    BuildContext context,
    Stream<bool> completed,
  ) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = RawDialogRoute<VoidCallback>(
      barrierLabel: '关闭片尾推荐',
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => this,
    );
    void dismiss() {
      if (route.isActive) navigator.removeRoute(route);
    }

    final subscription = completed.listen((ended) {
      if (!ended) dismiss();
    }, onDone: dismiss);
    try {
      return await navigator.push(route);
    } finally {
      subscription.cancel();
    }
  }

  static TvEndScreen forVideo(CommonIntroController intro) {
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
        play: () => intro.onChangeEpisode(item),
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
            card(
              BaseEpisodeItem(
                aid: item.aid,
                bvid: item.bvid,
                cid: item.cid,
                title: item.title,
                cover: item.cover,
              ),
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
            play: () => intro.playIndex(i),
          ),
      ];
      if (cards.isNotEmpty) rows['播放列表'] = cards;
    } else if (intro is PgcIntroController) {
      addFollowing('接下来', intro.episodes, intro.cid.value);
    } else if (intro is UgcIntroController) {
      if (video.hasParts) addFollowing('分 P', video.pages!, intro.cid.value);
      if (detail.isPlayAll) {
        addFollowing(
          '播放列表',
          detail.mediaList,
          intro.seasonCid ?? intro.cid.value,
        );
      } else if (video.hasSeason) {
        addFollowing('合集', [
          for (final section in video.ugcSeason!.sections ?? [])
            ...?section.episodes,
        ], intro.seasonCid ?? intro.cid.value);
      }
    }
    return TvEndScreen(
      rows: rows,
      replay: () => detail.plPlayerController.play(repeat: true),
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
  late final rows = {...widget.rows};
  int row = 0;
  late int column = rows.isEmpty ? -1 : 0;
  bool moved = false;

  @override
  void initState() {
    super.initState();
    widget.related?.then((cards) {
      if (!mounted || cards.isEmpty) return;
      setState(() {
        if (rows.isEmpty && !moved) column = 0;
        rows['推荐视频'] = cards;
      });
    }, onError: (Object _) {});
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == .enter || key == .select || key == .numpadEnter) {
      if (event is KeyDownEvent) {
        Navigator.pop(
          context,
          column < 0 ? widget.replay : rows.values.elementAt(row)[column].play,
        );
      }
      return .handled;
    }
    if (key != .arrowLeft &&
        key != .arrowRight &&
        key != .arrowUp &&
        key != .arrowDown) {
      return .ignored;
    }
    if (event is! KeyUpEvent && rows.isNotEmpty) {
      setState(() {
        moved = true;
        if (key == .arrowLeft) column--;
        if (key == .arrowRight) column++;
        if (column >= 0) {
          if (key == .arrowUp && row > 0) row--;
          if (key == .arrowDown && row + 1 < rows.length) row++;
        }
        column = column.clamp(-1, rows.values.elementAt(row).length - 1);
      });
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Material(
        color: const Color(0xFF121416),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 88,
                  child: Center(
                    child: CircleAvatar(
                      radius: 31,
                      backgroundColor: column < 0 ? accent : Colors.white12,
                      child: Icon(
                        Icons.replay_rounded,
                        size: 38,
                        semanticLabel: '重播',
                        color: column < 0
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
                                                        r == row && c == column,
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
