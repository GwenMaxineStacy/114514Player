import 'dart:convert';

import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/sliver_wrap.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/search/search_rcmd/data.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search/widgets/hot_keyword.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/search/widgets/tv_search_controls.dart';
import 'package:PiliPlus/utils/app_language.dart';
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
    if (isTelevision) return TvSearchControls(child: _tvSearch());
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
      width: 212,
      actions: [
        ValueListenableBuilder(
          valueListenable: search.controller,
          builder: (_, value, _) => TvSearchQuery(
            focusNode: search.searchFocusNode,
            onPressed: _editTvQuery,
            text: value.text,
            hint: search.hintText,
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            shape: const RoundedRectangleBorder(
              borderRadius: .all(.circular(10)),
            ),
            textStyle: const TextStyle(fontSize: 16, fontWeight: .w600),
            minimumSize: const Size(0, 42),
          ),
          onPressed: search.submit,
          child: Text(trUi('搜索', 'Search')),
        ),
        Obx(
          () => search.showUidBtn.value
              ? TextButton(
                  onPressed: _openUid,
                  child: Text(trUi('UID搜索用户', 'Find user by UID')),
                )
              : const SizedBox.shrink(),
        ),
        ValueListenableBuilder(
          valueListenable: search.controller,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : TextButton(
                  onPressed: search.onClear,
                  child: Text(trUi('清空输入', 'Clear input')),
                ),
        ),
        if (search.enableTrending || search.enableSearchRcmd) const Divider(),
        if (search.enableTrending) ...[
          TextButton(
            onPressed: () => Get.toNamed('/searchTrending'),
            child: Text(trUi('完整榜单', 'Full list')),
          ),
          TextButton(
            onPressed: search.queryTrendingList,
            child: Text(trUi('刷新热搜', 'Refresh trending searches')),
          ),
        ],
        if (search.enableSearchRcmd)
          TextButton(
            onPressed: search.queryRecommendList,
            child: Text(trUi('刷新搜索发现', 'Refresh suggestions')),
          ),
        const Divider(),
        Obx(
          () => TextButton(
            onPressed: _toggleRecording,
            child: Text(
              search.recordSearchHistory.value
                  ? trUi('记录搜索：开', 'Search history: On')
                  : trUi('记录搜索：关', 'Search history: Off'),
            ),
          ),
        ),
        TextButton(
          onPressed: _importExportHistory,
          child: Text(trUi('导入/导出历史记录', 'Import/export history')),
        ),
        Obx(
          () => TextButton(
            onPressed: search.historyList.isEmpty
                ? null
                : search.onClearHistory,
            child: Text(trUi('清空搜索历史', 'Clear search history')),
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                if (suggestions || history.isNotEmpty)
                  _tvColumn('history', [
                    if (suggestions) ...[
                      _tvHeading(trUi('搜索建议', 'Suggestions')),
                      _buildSearchSuggest(),
                    ],
                    if (history.isNotEmpty) ...[
                      _tvHeading(trUi('搜索历史', 'Search history')),
                      SliverList.builder(
                        itemCount: history.length,
                        itemBuilder: (_, index) =>
                            _tvHistoryItem(history[index]),
                      ),
                    ],
                  ]),
                if (search.enableTrending)
                  _tvColumn('trending', [
                    _tvHeading(trUi('大家都在搜', 'Trending searches')),
                    _buildHotKey(search.trendingState.value, true),
                  ]),
                if (search.enableSearchRcmd)
                  _tvColumn('discovery', [
                    _tvHeading(trUi('搜索发现', 'Discover')),
                    _buildHotKey(search.recommendData.value, false),
                  ]),
              ],
            ),
          ),
        );
      }),
    );
  }

  KeyEventResult _moveBetweenLists(FocusNode lists, KeyEvent event) {
    final key = event.logicalKey;
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    if (event is KeyUpEvent) return .handled;
    final current = primaryFocus?.nearestScope;
    if (current == null) return .ignored;
    final origin = current.rect;
    FocusNode? first;
    var distance = double.infinity;
    for (final column in lists.children.whereType<FocusScopeNode>()) {
      if (column == current) continue;
      final bounds = column.rect;
      final gap = key == .arrowLeft
          ? origin.left - bounds.right
          : bounds.left - origin.right;
      if (gap < 0 || gap >= distance) continue;
      final top = TvRailColumn.firstVisible(column);
      if (top == null) continue;
      first = top;
      distance = gap;
    }
    if (first == null) return .ignored;
    first.requestFocus();
    return .handled;
  }

  Widget _tvHistoryItem(String word) => TvContextMenu(
    openMenu: () async {
      final remove = await showDialog<bool>(
        context: context,
        builder: (context) => SimpleDialog(
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(12)),
          ),
          titleTextStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
          title: Text(word, maxLines: 2, overflow: .ellipsis),
          children: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                trUi('删除这条搜索历史', 'Remove from search history'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
      );
      if (mounted && remove == true) _removeHistory(word);
    },
    child: Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SearchText(
        text: word,
        onTap: _searchController.onClickKeyword,
        onLongPress: _removeHistory,
        fontSize: 16,
        bgColor: theme.colorScheme.surface,
        textColor: theme.colorScheme.onSurface,
        borderRadius: const .all(.circular(8)),
        maxLines: 1,
        overflow: .ellipsis,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      ),
    ),
  );

  void _removeHistory(String word) {
    _searchController.onLongSelect(word);
    _searchController.searchFocusNode.requestFocus();
  }

  Widget _tvHeading(String label) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 17,
          fontWeight: .bold,
          color: theme.colorScheme.primary,
        ),
      ),
    ),
  );

  Widget _tvColumn(String name, List<Widget> slivers) => Expanded(
    key: ValueKey(name),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: const .all(.circular(12)),
        clipBehavior: .antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: FocusScope(
            child: TvRailColumn(
              child: CustomScrollView(primary: false, slivers: slivers),
            ),
          ),
        ),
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
                tooltip: trUi('UID搜索用户', 'Find user by UID'),
                icon: const Icon(Icons.person_outline, size: 22),
                onPressed: _openUid,
              )
            : const SizedBox.shrink(),
      ),
      IconButton(
        tooltip: trUi('清空', 'Clear'),
        icon: const Icon(Icons.clear, size: 22),
        onPressed: _searchController.onClear,
      ),
      IconButton(
        tooltip: trUi('搜索', 'Search'),
        onPressed: _searchController.submit,
        icon: const Icon(Icons.search, size: 22),
      ),
      const SizedBox(width: 10),
    ],
    title: _queryField(),
  );

  Widget _queryField({BuildContext? dialogContext}) => TextField(
    autofocus: true,
    style: dialogContext == null ? null : const TextStyle(fontSize: 17),
    focusNode: dialogContext == null ? _searchController.searchFocusNode : null,
    controller: _searchController.controller,
    textInputAction: TextInputAction.search,
    onChanged: _searchController.onChange,
    decoration: InputDecoration(
      visualDensity: .standard,
      hintText: _searchController.hintText ?? trUi('搜索', 'Search'),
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

  Future<void> _editTvQuery() async {
    final submit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
        titleTextStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
        title: Text(trUi('搜索', 'Search')),
        content: _queryField(dialogContext: dialogContext),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(trUi('完成输入', 'Done')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(trUi('搜索', 'Search')),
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
                      borderRadius: .all(.circular(isTelevision ? 8 : 4)),
                      onTap: () => _searchController.onClickKeyword(
                        item.term!,
                        clearSuggest: false,
                      ),
                      child: Padding(
                        padding: isTelevision
                            ? const .symmetric(horizontal: 12, vertical: 10)
                            : const .only(left: 20, top: 9, bottom: 9),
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
                          maxLines: isTelevision ? 1 : null,
                          overflow: isTelevision ? .ellipsis : null,
                          style: isTelevision
                              ? const TextStyle(fontSize: 16)
                              : null,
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
      isTrending
          ? trUi('大家都在搜', 'Trending searches')
          : trUi('搜索发现', 'Discover'),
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
                                    trUi('完整榜单', 'Full list'),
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
                      trUi('刷新', 'Refresh'),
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
                        trUi('搜索历史', 'Search history'),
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
                          trUi('清空', 'Clear'),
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

  void _toggleRecording() {
    final enabled = !_searchController.recordSearchHistory.value;
    _searchController.recordSearchHistory.value = enabled;
    GStorage.setting.put(SettingBoxKey.recordSearchHistory, enabled);
  }

  Widget get _recordBtn => Obx(
    () {
      final enable = _searchController.recordSearchHistory.value;
      return IconButton(
        iconSize: 22,
        tooltip: enable
            ? trUi('记录搜索', 'Save searches')
            : trUi('无痕搜索', 'Private search'),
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
        onPressed: _toggleRecording,
      );
    },
  );

  Widget get _exportBtn => IconButton(
    iconSize: 22,
    tooltip: trUi('导入/导出历史记录', 'Import/export history'),
    icon: Icon(
      Icons.import_export_outlined,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
    ),
    style: const ButtonStyle(
      visualDensity: .comfortable,
      tapTargetSize: .shrinkWrap,
      padding: WidgetStatePropertyAll(.zero),
    ),
    onPressed: _importExportHistory,
  );

  void _importExportHistory() => showImportExportDialog<List>(
    context,
    title: trUi('历史记录', 'History'),
    localFileName: () => 'search',
    onExport: () => jsonEncode(_searchController.historyList),
    onImport: (json) {
      final list = List<String>.from(json);
      _searchController.historyList.value = list;
      GStorage.historyWord.put('cacheList', list);
    },
  );

  Widget _buildHotKey(
    LoadingState<SearchRcmdData> loadingState,
    bool isTrending,
  ) {
    return switch (loadingState) {
      Success(:final response) when (response.list?.isNotEmpty ?? false) =>
        SliverHotKeyword(
          hotSearchList: response.list!,
          ranked: isTelevision && isTrending,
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
