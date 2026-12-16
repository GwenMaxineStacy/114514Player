import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/pages/search/controller.dart' show DebounceStreamState;
import 'package:PiliPlus/pages/setting/models/dm_settings.dart';
import 'package:PiliPlus/pages/setting/models/dyn_settings.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/privacy_settings.dart';
import 'package:PiliPlus/pages/setting/models/recommend_settings.dart';
import 'package:PiliPlus/pages/setting/models/reply_settings.dart';
import 'package:PiliPlus/pages/setting/models/style_settings.dart';
import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/pages/setting/pages/tv_settings_controls.dart';
import 'package:PiliPlus/pages/setting/tv_catalog.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/waterfall.dart';
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent;
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

final _separators = RegExp(r'[\s_\-./·，、（）()]+');

String _normalize(String text) =>
    text.toLowerCase().replaceAll(_separators, '');

// Match groups against titles only. A mention in a help text shouldn't
// turn an unrelated switch into a language or update shortcut.
const _aliases = {
  '语言|language':
      '语言 language 中文 简体中文 英文 英语 中英文 语种 english chinese lang en zh yuyan',
  '诊断|日志|diagnostic|logs':
      '诊断 设备诊断 日志 排障 diagnostics devicediagnostics logs debug',
  '更新|update': '更新 升级 update upgrade',
  '音量|volume': '音量 声音 volume sound',
  '画质|videoquality|livequality': '画质 清晰度 分辨率 quality resolution 4k',
  '解码|硬解|codec|decoder': '解码 硬解 编码 codec decoder av1 hevc h265 h264',
  '倍速|playbackspeed': '倍速 播放速度 speed',
  '弹幕|danmaku': '弹幕 danmu danmaku',
  '字幕|subtitle': '字幕 subtitle captions cc',
  '遥控|remote': '遥控器 remote',
  '缓存|cache': '缓存 cache',
  '缓冲|buffer': '缓冲 buffer',
  '自动播放|autoplay': '自动播放 autoplay',
  '空降助手|sponsorblock': '空降助手 跳广告 sponsorblock',
};

const _commonTitles = [
  {'语言', 'language', '应用语言', 'applanguage'},
  {'整体音量', 'mastervolume'},
  {'默认画质', 'defaultvideoquality'},
  {'首选解码格式', 'preferredvideocodecs'},
  {'倍速设置', 'playbackspeed'},
  {'自动启用字幕', 'enablesubtitlesautomatically'},
  {'智能防挡弹幕', 'keepdanmakuclearofsubjects'},
  {'诊断', 'diagnostics', '设备诊断', 'devicediagnostics', '日志', 'logs'},
  {'检查更新', 'checkforupdates'},
];

bool _inOrder(String text, String query) {
  var start = 0;
  for (final unit in query.split('')) {
    final index = text.indexOf(unit, start);
    if (index < 0) return false;
    start = index + 1;
  }
  return true;
}

List<SettingsModel> _tvMatches(List<SettingsModel> catalog, String input) {
  final query = _normalize(input);
  if (query.isEmpty) {
    final byTitle = {
      for (final item in catalog) _normalize(item.effectiveTitle): item,
    };
    final common = [
      for (final titles in _commonTitles)
        for (final title in titles) ?byTitle[title],
    ];
    return common.isEmpty ? catalog.take(6).toList() : common;
  }

  final matchingTitles = [
    for (final group in _aliases.entries)
      if (group.value
          .split(' ')
          .any(
            (alias) =>
                alias == query ||
                (query.length >= 3 && alias.startsWith(query)),
          ))
        ...group.key.split('|'),
  ];
  final exact = <SettingsModel>[];
  final titles = <SettingsModel>[];
  final related = <SettingsModel>[];
  final fuzzy = <SettingsModel>[];
  for (final item in catalog) {
    final title = _normalize(item.effectiveTitle);
    if (title == query) {
      exact.add(item);
    } else if (title.contains(query)) {
      titles.add(item);
    } else if (matchingTitles.any(title.contains)) {
      related.add(item);
    } else if (_normalize(item.effectiveSubtitle ?? '').contains(query) ||
        (query.length >= 2 && _inOrder(title, query))) {
      fuzzy.add(item);
    }
  }
  return [...exact, ...titles, ...related, ...fuzzy];
}

class SettingsSearchPage extends StatefulWidget {
  const SettingsSearchPage({super.key});

  @override
  State<SettingsSearchPage> createState() => _SettingsSearchPageState();
}

class _SettingsSearchPageState
    extends DebounceStreamState<SettingsSearchPage, String> {
  final _textEditingController = TextEditingController();
  final _clearButton = FocusNode();
  final RxList<SettingsModel> _list = <SettingsModel>[].obs;
  late final _settings = [
    ...extraSettings,
    ...dmSettings,
    ...replySettings,
    ...dynSettings,
    ...privacySettings,
    ...recommendSettings,
    ...videoSettings,
    ...playSettings,
    ...styleSettings,
  ];

  @override
  void onValueChanged(String value) {
    if (value != _textEditingController.text) return;
    if (value.isEmpty) {
      _list.clear();
    } else {
      value = value.toLowerCase();
      _list.value = _settings
          .where(
            (item) =>
                item.effectiveTitle.toLowerCase().contains(value) ||
                item.effectiveSubtitle?.toLowerCase().contains(value) == true,
          )
          .toList();
    }
  }

  @override
  void dispose() {
    _clearButton.dispose();
    _textEditingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision) {
      // Recreate localized models while keeping the editor and its query.
      Localizations.localeOf(context);
      return TvSettingsSearch(catalog: tvSearchSettings);
    }
    return SimpleScaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            focusNode: _clearButton,
            onPressed: () {
              if (_textEditingController.text.isNotEmpty) {
                _textEditingController.clear();
                _list.clear();
              } else {
                Get.back();
              }
            },
            icon: const Icon(Icons.clear),
          ),
          const SizedBox(width: 10),
        ],
        title: TextField(
          autofocus: true,
          controller: _textEditingController,
          textAlignVertical: TextAlignVertical.center,
          onChanged: ctr!.add,
          decoration: const InputDecoration(
            isDense: true,
            hintText: '搜索',
            visualDensity: .standard,
            border: InputBorder.none,
          ),
        ),
      ),
      body: ViewInsetsSafeArea(
        child: CustomScrollView(
          slivers: [
            ViewSliverSafeArea(
              sliver: Obx(
                () => _list.isEmpty
                    ? const HttpError()
                    : SliverMasonryGrid(
                        gridDelegate: gridDelegate,
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _list[index].widget,
                          childCount: _list.length,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  late final gridDelegate = SliverSimpleGridDelegateWithMaxCrossAxisExtent_(
    maxCrossAxisExtent: Grid.smallCardWidth * 2,
  );
}

class TvSettingsSearch extends StatefulWidget {
  const TvSettingsSearch({super.key, required this.catalog});

  final List<SettingsModel> catalog;

  @override
  State<TvSettingsSearch> createState() => _TvSettingsSearchState();
}

class _TvSettingsSearchState extends State<TvSettingsSearch> {
  final _textEditingController = TextEditingController();
  final _clearButton = FocusNode();
  final _field = FocusNode();
  final _resultFocus = FocusNode();
  final _results = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _field.dispose();
    _resultFocus.dispose();
    _results.dispose();
    _clearButton.dispose();
    _textEditingController.dispose();
    super.dispose();
  }

  void _enterResults() {
    final query = _textEditingController.text;
    if (_results.hasClients) _results.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_field.hasFocus ||
          query != _textEditingController.text ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final nodes = _resultFocus.traversalDescendants.toList()
        ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      (nodes.firstOrNull ?? _clearButton).requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final query = _textEditingController.text;
    final matches = _tvMatches(widget.catalog, query);
    final empty = _normalize(query).isEmpty;
    return SimpleScaffold(
      body: SafeArea(
        child: ViewInsetsSafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Focus(
                      canRequestFocus: false,
                      onKeyEvent: (_, event) {
                        if (event.logicalKey != .arrowDown ||
                            !_textEditingController
                                .value
                                .composing
                                .isCollapsed) {
                          return .ignored;
                        }
                        if (event is KeyDownEvent) _enterResults();
                        return event is KeyDownEvent || event is KeyRepeatEvent
                            ? .handled
                            : .ignored;
                      },
                      child: TextField(
                        autofocus: true,
                        focusNode: _field,
                        controller: _textEditingController,
                        textInputAction: .search,
                        onChanged: (_) => setState(() {}),
                        onEditingComplete: _enterResults,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: trUi('搜索设置', 'Search settings'),
                          border: InputBorder.none,
                        ),
                      ),
                    ).withTvEditing(clearButton: _clearButton),
                  ),
                  IconButton(
                    focusNode: _clearButton,
                    tooltip: query.isEmpty
                        ? trUi('返回', 'Back')
                        : trUi('清空', 'Clear'),
                    icon: Icon(query.isEmpty ? Icons.arrow_back : Icons.clear),
                    onPressed: () {
                      if (query.isEmpty) {
                        Navigator.of(context).maybePop();
                        return;
                      }
                      setState(_textEditingController.clear);
                      _field.requestFocus();
                    },
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: Focus(
                  focusNode: _resultFocus,
                  canRequestFocus: false,
                  child: matches.isEmpty
                      ? Center(
                          child: Text(trUi('未找到匹配的设置', 'No matching settings')),
                        )
                      : ListView.builder(
                          key: ValueKey((AppLanguage.current, query)),
                          controller: _results,
                          itemCount: matches.length + (empty ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (empty && index == 0) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  4,
                                ),
                                child: Text(
                                  trUi('常用设置', 'Common settings'),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              );
                            }
                            final item = matches[empty ? index - 1 : index];
                            return KeyedSubtree(
                              key: ObjectKey(item),
                              child: item.widget,
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
