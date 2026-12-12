import 'dart:convert';

import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/sliver_wrap.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/search/search_rcmd/data.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search/widgets/hot_keyword.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/utils/em.dart' show Em;
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart' show KeyUpEvent;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _tag = Utils.generateRandomString(6);
  late final SSearchController _searchController;
  late ThemeData theme;
  late bool isPortrait;
  late EdgeInsets padding;

  @override
  void initState() {
    super.initState();
    _searchController = Get.put(SSearchController(_tag), tag: _tag);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
    padding = MediaQuery.viewPaddingOf(context);
    isPortrait = MediaQuery.isPortraitOf(context);
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision) return _tvSearch();
    final trending = _searchController.enableTrending
        ? _buildHotSearch()
        : null;
    final rcmd = _searchController.enableSearchRcmd
        ? _buildHotSearch(isTrending: false)
        : null;

    return SimpleScaffold(
      appBar: _buildAppBar,
      body: Padding(
        padding: .only(left: padding.left, right: padding.right),
        child: ViewInsetsSafeArea(
          child: CustomScrollView(
            slivers: [
              if (_searchController.searchSuggestion) _buildSearchSuggest(),
              if (isPortrait) ...[
                ?trending,
                _buildHistory,
                ?rcmd,
              ] else if (trending != null || rcmd != null)
                SliverCrossAxisGroup(
                  slivers: [
                    SliverMainAxisGroup(slivers: [?trending, ?rcmd]),
                    _buildHistory,
                  ],
                )
              else
                _buildHistory,
              SliverPadding(padding: .only(bottom: padding.bottom)),
            ],
          ),
        ),
      ),
    );
  }

  void _openUid() =>
      Get.toNamed('/member?mid=${_searchController.controller.text}');

  Widget _tvSearch() {
    final search = _searchController;
    return TvPageColumns(
      width: 184,
      actions: [
        const BackButton(),
        _tvQueryButton(),
        FilledButton.icon(
          onPressed: search.submit,
          icon: const Icon(Icons.search),
          label: const Text('搜索'),
        ),
        Obx(
          () => search.showUidBtn.value
              ? TextButton(onPressed: _openUid, child: const Text('UID搜索用户'))
              : const SizedBox.shrink(),
        ),
        ValueListenableBuilder(
          valueListenable: search.controller,
          builder: (_, value, _) => TextButton(
            onPressed: value.text.isEmpty ? null : search.onClear,
            child: const Text('清空输入'),
          ),
        ),
        if (search.enableTrending) ...[
          TextButton(
            onPressed: () => Get.toNamed('/searchTrending'),
            child: const Text('完整榜单'),
          ),
          TextButton(
            onPressed: search.queryTrendingList,
            child: const Text('刷新热搜'),
          ),
        ],
        if (search.enableSearchRcmd)
          TextButton(
            onPressed: search.queryRecommendList,
            child: const Text('刷新搜索发现'),
          ),
        const Divider(),
        _recordBtn,
        _exportBtn,
        Obx(
          () => TextButton(
            onPressed: search.historyList.isEmpty
                ? null
                : search.onClearHistory,
            child: const Text('清空搜索历史'),
          ),
        ),
      ],
      body: Obx(() {
        final suggestions =
            search.searchSuggestion &&
            search.searchSuggestList.isNotEmpty &&
            search.controller.text.isNotEmpty;
        final history = search.historyList;
        return Focus(
          canRequestFocus: false,
          onKeyEvent: _moveBetweenLists,
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              if (suggestions || history.isNotEmpty)
                _tvColumn([
                  if (suggestions) _buildSearchSuggest(),
                  if (history.isNotEmpty) ...[
                    _tvHeading('搜索历史'),
                    SliverList.builder(
                      itemCount: history.length,
                      itemBuilder: (_, index) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: SearchText(
                          text: history[index],
                          onTap: search.onClickKeyword,
                          onLongPress: search.onLongSelect,
                          maxLines: 1,
                          overflow: .ellipsis,
                          padding: const EdgeInsets.all(10),
                        ),
                      ),
                    ),
                  ],
                ]),
              if (search.enableTrending)
                _tvColumn([
                  _tvHeading('大家都在搜'),
                  _buildHotKey(search.trendingState.value, true),
                ]),
              if (search.enableSearchRcmd)
                _tvColumn([
                  _tvHeading('搜索发现'),
                  _buildHotKey(search.recommendData.value, false),
                ]),
            ],
          ),
        );
      }),
    );
  }

  KeyEventResult _moveBetweenLists(FocusNode lists, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    if (event is KeyUpEvent) return .handled;
    final current = primaryFocus;
    if (current == null || current is FocusScopeNode) return .ignored;
    final origin = current.rect;
    final bounds = lists.rect;
    FocusNode? target;
    var nearestColumn = double.infinity;
    var nearestRow = double.infinity;
    for (final candidate in lists.traversalDescendants) {
      if (candidate is FocusScopeNode) continue;
      final rect = candidate.rect;
      if (rect.isEmpty || !rect.isFinite || !rect.overlaps(bounds)) continue;
      final gap = key == .arrowLeft
          ? origin.left - rect.right
          : rect.left - origin.right;
      if (gap < 0 || gap > nearestColumn) continue;
      final row = (rect.center.dy - origin.center.dy).abs();
      if (gap == nearestColumn && row >= nearestRow) continue;
      nearestColumn = gap;
      nearestRow = row;
      target = candidate;
    }
    if (target == null) return .ignored;
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(target);
    return .handled;
  }

  Widget _tvHeading(String label) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Text(label, style: theme.textTheme.titleMedium),
    ),
  );

  Widget _tvColumn(List<Widget> slivers) => Expanded(
    child: TvRailColumn(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: CustomScrollView(primary: false, slivers: slivers),
      ),
    ),
  );

  PreferredSizeWidget get _buildAppBar => AppBar(
    shape: Border(
      bottom: BorderSide(
        color: theme.dividerColor.withValues(alpha: 0.08),
        width: 1,
      ),
    ),
    actions: [
      Obx(
        () => _searchController.showUidBtn.value
            ? IconButton(
                tooltip: 'UID搜索用户',
                icon: const Icon(Icons.person_outline, size: 22),
                onPressed: _openUid,
              )
            : const SizedBox.shrink(),
      ),
      IconButton(
        tooltip: '清空',
        icon: const Icon(Icons.clear, size: 22),
        onPressed: _searchController.onClear,
      ),
      IconButton(
        tooltip: '搜索',
        onPressed: _searchController.submit,
        icon: const Icon(Icons.search, size: 22),
      ),
      const SizedBox(width: 10),
    ],
    title: _queryField(),
  );

  Widget _queryField({BuildContext? dialogContext}) => TextField(
    autofocus: true,
    focusNode: dialogContext == null ? _searchController.searchFocusNode : null,
    controller: _searchController.controller,
    textInputAction: TextInputAction.search,
    onChanged: _searchController.onChange,
    decoration: InputDecoration(
      visualDensity: .standard,
      hintText: _searchController.hintText ?? '搜索',
      border: InputBorder.none,
    ),
    onSubmitted: (_) {
      if (dialogContext != null) {
        Navigator.of(dialogContext).pop(true);
      } else {
        _searchController.submit();
      }
    },
  );

  Widget _tvQueryButton() => OutlinedButton.icon(
    autofocus: true,
    focusNode: _searchController.searchFocusNode,
    onPressed: _editTvQuery,
    icon: const Icon(Icons.edit_outlined, size: 18),
    label: Align(
      alignment: AlignmentDirectional.centerStart,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _searchController.controller,
        builder: (_, value, _) => Text(
          value.text.isEmpty
              ? _searchController.hintText ?? '输入关键词'
              : value.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );

  Future<void> _editTvQuery() async {
    final submit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('搜索'),
        content: _queryField(dialogContext: dialogContext),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('完成输入'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
    if (mounted && submit == true) await _searchController.submit();
  }

  Widget _buildSearchSuggest() {
    return Obx(() {
      final list = _searchController.searchSuggestList;
      return list.isNotEmpty &&
              list.first.term != null &&
              _searchController.controller.text != ''
          ? SliverList.list(
              children: list
                  .map(
                    (item) => InkWell(
                      borderRadius: const .all(.circular(4)),
                      onTap: () => _searchController.onClickKeyword(
                        item.term!,
                        clearSuggest: false,
                      ),
                      child: Padding(
                        padding: const .only(left: 20, top: 9, bottom: 9),
                        child: Text.rich(
                          TextSpan(
                            children: Em.regTitle(item.textRich)
                                .map(
                                  (e) => TextSpan(
                                    text: e.text,
                                    style: e.isEm
                                        ? TextStyle(
                                            fontWeight: .bold,
                                            color: theme.colorScheme.primary,
                                          )
                                        : null,
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            )
          : const SliverToBoxAdapter();
    });
  }

  Widget _buildHotSearch({
    bool isTrending = true,
  }) {
    final text = Text(
      isTrending ? '大家都在搜' : '搜索发现',
      strutStyle: const StrutStyle(leading: 0, height: 1),
      style: theme.textTheme.titleMedium!.copyWith(
        height: 1,
        fontWeight: .bold,
      ),
    );
    final outline = theme.colorScheme.outline;
    final secondary = theme.colorScheme.secondary;
    final style = TextStyle(
      height: 1,
      fontSize: 13,
      color: outline,
    );
    return SliverPadding(
      padding: .fromLTRB(
        10,
        !isTrending && (isPortrait || _searchController.enableTrending)
            ? 4
            : 25,
        4,
        25,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverPadding(
            padding: const .fromLTRB(6, 0, 6, 6),
            sliver: SliverToBoxAdapter(
              child: Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  isTrending
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            text,
                            const SizedBox(width: 14),
                            TextButton(
                              style: const ButtonStyle(
                                visualDensity: .compact,
                                tapTargetSize: .shrinkWrap,
                                padding: WidgetStatePropertyAll(
                                  .symmetric(horizontal: 10),
                                ),
                              ),
                              onPressed: () => Get.toNamed('/searchTrending'),
                              child: Row(
                                children: [
                                  Text(
                                    '完整榜单',
                                    strutStyle: const StrutStyle(
                                      leading: 0,
                                      height: 1,
                                    ),
                                    style: style,
                                  ),
                                  Icon(
                                    size: 18,
                                    Icons.keyboard_arrow_right,
                                    color: outline,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : text,
                  TextButton.icon(
                    style: const ButtonStyle(
                      visualDensity: .compact,
                      tapTargetSize: .shrinkWrap,
                      padding: WidgetStatePropertyAll(
                        .symmetric(horizontal: 10),
                      ),
                    ),
                    onPressed: isTrending
                        ? _searchController.queryTrendingList
                        : _searchController.queryRecommendList,
                    icon: Icon(
                      Icons.refresh_outlined,
                      size: 18,
                      color: secondary,
                    ),
                    label: Text(
                      '刷新',
                      strutStyle: const StrutStyle(leading: 0, height: 1),
                      style: TextStyle(height: 1, color: secondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Obx(
            () => _buildHotKey(
              isTrending
                  ? _searchController.trendingState.value
                  : _searchController.recommendData.value,
              isTrending,
            ),
          ),
        ],
      ),
    );
  }

  late final mainAxisExtent = 16 + MediaQuery.textScalerOf(context).scale(14);
  Widget get _buildHistory {
    return Obx(
      () {
        final list = _searchController.historyList;
        if (list.isEmpty) {
          return const SliverToBoxAdapter();
        }
        final secondary = theme.colorScheme.secondary;
        return SliverPadding(
          padding: .fromLTRB(
            10,
            !isPortrait
                ? 25
                : _searchController.enableTrending
                ? 0
                : 6,
            6,
            25,
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverPadding(
                padding: const .fromLTRB(6, 0, 6, 6),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Text(
                        '搜索历史',
                        strutStyle: const StrutStyle(leading: 0, height: 1),
                        style: theme.textTheme.titleMedium!.copyWith(
                          height: 1,
                          fontWeight: .bold,
                        ),
                      ),
                      const SizedBox(width: 12),
                      _recordBtn,
                      _exportBtn,
                      const Spacer(),
                      TextButton.icon(
                        style: const ButtonStyle(
                          visualDensity: .compact,
                          tapTargetSize: .shrinkWrap,
                          padding: WidgetStatePropertyAll(
                            .symmetric(horizontal: 10),
                          ),
                        ),
                        onPressed: _searchController.onClearHistory,
                        icon: Icon(
                          Icons.clear_all_outlined,
                          size: 18,
                          color: secondary,
                        ),
                        label: Text(
                          '清空',
                          style: TextStyle(height: 1, color: secondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverFixedWrap(
                mainAxisExtent: mainAxisExtent,
                spacing: 8,
                runSpacing: 8,
                delegate: SliverChildBuilderDelegate(
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: false,
                  childCount: list.length,
                  (context, index) => SearchText(
                    text: list[index],
                    onTap: _searchController.onClickKeyword,
                    onLongPress: _searchController.onLongSelect,
                    height: 1,
                    maxLines: 1,
                    fontSize: 14,
                    overflow: .ellipsis,
                    padding: const .fromLTRB(11, 8, 11, 0),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget get _recordBtn => Obx(
    () {
      bool enable = _searchController.recordSearchHistory.value;
      return IconButton(
        iconSize: 22,
        tooltip: enable ? '记录搜索' : '无痕搜索',
        icon: DisabledIcon(
          disable: !enable,
          child: Icon(
            Icons.history,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        style: const ButtonStyle(
          visualDensity: .comfortable,
          tapTargetSize: .shrinkWrap,
          padding: WidgetStatePropertyAll(.zero),
        ),
        onPressed: () {
          enable = !enable;
          _searchController.recordSearchHistory.value = enable;
          GStorage.setting.put(
            SettingBoxKey.recordSearchHistory,
            enable,
          );
        },
      );
    },
  );

  Widget get _exportBtn => IconButton(
    iconSize: 22,
    tooltip: '导入/导出历史记录',
    icon: Icon(
      Icons.import_export_outlined,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
    ),
    style: const ButtonStyle(
      visualDensity: .comfortable,
      tapTargetSize: .shrinkWrap,
      padding: WidgetStatePropertyAll(.zero),
    ),
    onPressed: () => showImportExportDialog<List>(
      context,
      title: '历史记录',
      localFileName: () => 'search',
      onExport: () => jsonEncode(_searchController.historyList),
      onImport: (json) {
        final list = List<String>.from(json);
        _searchController.historyList.value = list;
        GStorage.historyWord.put('cacheList', list);
      },
    ),
  );

  Widget _buildHotKey(
    LoadingState<SearchRcmdData> loadingState,
    bool isTrending,
  ) {
    return switch (loadingState) {
      Success(:final response) when (response.list?.isNotEmpty ?? false) =>
        SliverHotKeyword(
          hotSearchList: response.list!,
          onClick: _searchController.onClickKeyword,
        ),
      Error(:final errMsg) => HttpError(
        safeArea: false,
        errMsg: errMsg,
        onReload: isTrending
            ? _searchController.queryTrendingList
            : _searchController.queryRecommendList,
      ),
      _ => const SliverToBoxAdapter(),
    };
  }
}
