import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class TvSearchActions extends InheritedWidget {
  const TvSearchActions({
    super.key,
    required this.actions,
    required super.child,
  });

  final List<Widget> actions;

  @override
  bool updateShouldNotify(TvSearchActions oldWidget) =>
      actions != oldWidget.actions;
}

abstract class CommonSearchPanel extends StatefulWidget {
  const CommonSearchPanel({
    super.key,
    required this.keyword,
    required this.searchType,
    required this.tag,
  });

  final String keyword;
  final SearchType searchType;
  final String tag;
}

abstract class CommonSearchPanelState<
  S extends CommonSearchPanel,
  R extends SearchNumData<T>,
  T
>
    extends State<S>
    with AutomaticKeepAliveClientMixin {
  SearchPanelController<R, T> get controller;

  late ColorScheme colorScheme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    controller.cancelListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final navigation = context
        .dependOnInheritedWidgetOfExactType<TvSearchActions>();
    final results = refreshIndicator(
      onRefresh: controller.onRefresh,
      child: CustomScrollView(
        controller: controller.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (navigation == null) ?buildHeader(),
          SliverPadding(
            padding: navigation == null
                ? EdgeInsets.only(
                    bottom: MediaQuery.viewPaddingOf(context).bottom + 100,
                  )
                : const EdgeInsets.symmetric(vertical: 8),
            sliver: Obx(() => _buildBody(controller.loadingState.value)),
          ),
        ],
      ),
    );
    if (navigation == null) return results;
    return TvPageColumns(
      width: 168,
      actions: [
        ...navigation.actions,
        ...buildTvFilters(),
      ],
      body: results,
    );
  }

  List<Widget> buildTvFilters() => const [];

  Widget tvFilterButton(VoidCallback onPressed, {String? summary}) =>
      TextButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.filter_list_outlined, size: 18),
        label: Text(
          summary == null
              ? trUi('筛选', 'Filters')
              : trUi('筛选\n$summary', 'Filters\n$summary'),
          textAlign: .center,
        ),
      );

  Widget get buildLoading;

  Widget _buildBody(LoadingState<List<T>?> loadingState) {
    return switch (loadingState) {
      Loading() => buildLoading,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? buildList(response)
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget? buildHeader() => null;

  Widget buildList(List<T> list);
}
