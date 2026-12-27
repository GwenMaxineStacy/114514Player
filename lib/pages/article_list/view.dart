import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_reverse.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/article/article_list/article.dart';
import 'package:PiliPlus/models_new/article/article_list/list.dart';
import 'package:PiliPlus/pages/article_list/controller.dart';
import 'package:PiliPlus/pages/article_list/widgets/item.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

class ArticleListPage extends StatefulWidget {
  const ArticleListPage({super.key});

  @override
  State<ArticleListPage> createState() => _ArticleListPageState();
}

class _ArticleListPageState extends State<ArticleListPage> with GridMixin {
  final _controller = Get.put(
    ArticleListController(),
    tag: Get.parameters['id']!,
  );

  bool _reverse = false;
  late ColorScheme colorScheme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      child: refreshIndicator(
        onRefresh: _controller.onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            Obx(() => _buildHeader(_controller.list.value)),
            ViewSliverSafeArea.all(
              sliver: Obx(
                () => _buildBody(_controller.loadingState.value),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget get gridSkeleton => SliverSafeArea(
    top: true,
    sliver: SliverPadding(
      padding: const .only(top: kToolbarHeight + 120),
      sliver: super.gridSkeleton,
    ),
  );

  Widget _buildBody(LoadingState<List<ArticleListItemModel>?> loadingState) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGridReverse.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) =>
                    ArticleListItem(item: response[index]),
                itemCount: response.length,
                reverse: _reverse,
              )
            : HttpError(onReload: _controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: _controller.onReload,
      ),
    };
  }

  Widget _buildHeader(ArticleListInfo? item) {
    if (item == null) {
      return const SliverToBoxAdapter();
    }
    late final style = TextStyle(fontSize: 13, color: colorScheme.outline);
    late final divider = TextSpan(
      text: '  |  ',
      style: TextStyle(color: colorScheme.outlineVariant),
    );
    return SliverAppBar.medium(
      title: Text(item.name!),
      pinned: true,
      expandedHeight: kToolbarHeight + 127,
      flexibleSpace: FlexibleSpaceBar(
        background: ViewSafeArea.only(
          left: true,
          top: true,
          minLeft: 12,
          minRight: 12,
          minBottom: 7,
          minTop: kToolbarHeight,
          child: Row(
            spacing: 10,
            crossAxisAlignment: .start,
            children: [
              if (item.imageUrl?.isNotEmpty == true)
                NetworkImgLayer(
                  width: 91,
                  height: 120,
                  src: item.imageUrl,
                  borderRadius: const .all(.circular(6)),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      item.name!,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: .bold,
                      ),
                    ),
                    if (_controller.author != null) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        behavior: .opaque,
                        onTap: () => Get.toNamed(
                          '/member?mid=${_controller.author!.mid}',
                        ),
                        child: Row(
                          spacing: 8,
                          mainAxisSize: .min,
                          children: [
                            NetworkImgLayer(
                              width: 20,
                              height: 20,
                              type: .avatar,
                              src: _controller.author!.face,
                            ),
                            Flexible(child: Text(_controller.author!.name!)),
                          ],
                        ),
                      ).withRemoteFocus(),
                    ],
                    const Spacer(),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: trUi(
                              '${NumUtils.numFormat(item.articlesCount)}篇专栏',
                              '${NumUtils.numFormat(item.articlesCount)} articles',
                            ),
                          ),
                          divider,
                          TextSpan(
                            text: trUi(
                              '${NumUtils.numFormat(item.words)}个字',
                              '${NumUtils.numFormat(item.words)} characters',
                            ),
                          ),
                          divider,
                          TextSpan(
                            text: trUi(
                              '${NumUtils.numFormat(item.read)}次阅读',
                              '${NumUtils.numFormat(item.read)} reads',
                            ),
                          ),
                        ],
                        style: style,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: trUi(
                              '${DateFormatUtils.dateFormat(item.updateTime)}更新',
                              'Updated ${DateFormatUtils.dateFormat(item.updateTime)}',
                            ),
                          ),
                          divider,
                          TextSpan(
                            text: trUi(
                              '文集号: ${item.id}',
                              'Collection ID: ${item.id}',
                            ),
                          ),
                        ],
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        PopupMenuButton<bool>(
          icon: _reverse
              ? const Icon(MdiIcons.sortNumericDescending)
              : const Icon(MdiIcons.sortNumericAscending),
          initialValue: _reverse,
          tooltip: trUi('排序方式', 'Sort by'),
          onSelected: (value) => setState(() => _reverse = value),
          itemBuilder: (context) => [
            PopupMenuItem(value: false, child: Text(trUi('正序', 'Ascending'))),
            PopupMenuItem(value: true, child: Text(trUi('倒序', 'Descending'))),
          ],
        ),
        IconButton(
          tooltip: trUi('浏览器打开', 'Open in browser'),
          onPressed: () => PageUtils.inAppWebview(
            '${HttpString.baseUrl}/read/mobile-readlist/rl${_controller.id}',
          ),
          icon: const Icon(Icons.open_in_browser_outlined, size: 19),
        ),
        const SizedBox(width: 10),
      ],
    );
  }
}
