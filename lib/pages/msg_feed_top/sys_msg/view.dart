import 'package:PiliPlus/common/skeleton/msg_feed_sys_msg_.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/gesture/tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/msg/msg_sys/data.dart';
import 'package:PiliPlus/pages/msg_feed_top/sys_msg/controller.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class SysMsgPage extends StatefulWidget {
  const SysMsgPage({super.key});

  @override
  State<SysMsgPage> createState() => _SysMsgPageState();
}

class _SysMsgPageState extends State<SysMsgPage> {
  final _sysMsgController = Get.put(SysMsgController());

  static final RegExp _urlRegExp = RegExp(
    r'#\{([^}]*)\}\{([^}]*)\}|https?:\/\/[^\s/\$.?#].[^\s]*|www\.[^\s/\$.?#].[^\s]*|【(.*?)】|（(\d+)）',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(title: Text(trUi('系统通知', 'System notifications'))),
      body: refreshIndicator(
        onRefresh: _sysMsgController.onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: isTelevision
                    ? 8
                    : MediaQuery.viewPaddingOf(context).bottom + 100,
              ),
              sliver: Obx(
                () => _buildBody(theme, _sysMsgController.loadingState.value),
              ),
            ),
          ],
        ),
      ).asMessageColumn(),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<MsgSysItem>?> loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return const SliverSafeArea(
          top: false,
          bottom: false,
          sliver: SliverPrototypeExtentList(
            prototypeItem: MsgFeedSysMsgSkeleton(),
            delegate: SliverSingleChildDelegate(
              count: 12,
              child: MsgFeedSysMsgSkeleton(),
            ),
          ),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          final divider = Divider(
            indent: 72,
            endIndent: 20,
            height: 6,
            color: Colors.grey.withValues(alpha: 0.1),
          );
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, int index) {
              if (index == response.length - 1) {
                _sysMsgController.onLoadMore();
              }
              final item = response[index];
              void onLongPress() => showConfirmDialog(
                context: context,
                title: Text(trUi('确定删除该通知?', 'Delete this notification?')),
                onConfirm: () => _sysMsgController.onRemove(item.id, index),
              );
              final links = <({String label, VoidCallback open})>[];
              final content = _buildContent(theme, item.content ?? '', links);
              Future<void> showActions() async {
                final action = await showDialog<VoidCallback>(
                  context: context,
                  builder: (dialogContext) => SimpleDialog(
                    title: Text(
                      item.title ?? trUi('系统通知', 'System notifications'),
                    ),
                    children: [
                      for (final (index, link) in links.indexed)
                        SimpleDialogOption(
                          onPressed: () =>
                              Navigator.pop(dialogContext, link.open),
                          child: index == 0
                              ? tvMenuAutofocus(Text(link.label))
                              : Text(link.label),
                        ),
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: links.isEmpty
                            ? tvMenuAutofocus(Text(trUi('取消', 'Cancel')))
                            : Text(trUi('取消', 'Cancel')),
                      ),
                      SimpleDialogOption(
                        onPressed: () =>
                            Navigator.pop(dialogContext, onLongPress),
                        child: Text(trUi('删除通知', 'Delete notification')),
                      ),
                    ],
                  ),
                );
                if (context.mounted) action?.call();
              }

              final tile = ListTile(
                autofocus: isTelevision && index == 0,
                safeArea: true,
                onTap: isTelevision ? showActions : null,
                onLongPress: onLongPress,
                onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
                title: Text(
                  "${item.title}",
                  style: theme.textTheme.titleMedium,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text.rich(
                      content,
                      style: TextStyle(
                        fontSize: 14,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        "${item.timeAt}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          fontSize: 13,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                  ],
                ),
              );
              if (!isTelevision) return tile;
              return TvContextMenu(openMenu: showActions, child: tile);
            },
            separatorBuilder: (context, index) => divider,
          );
        }
        return HttpError(onReload: _sysMsgController.onReload);
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _sysMsgController.onReload,
        );
    }
  }

  InlineSpan _buildContent(
    ThemeData theme,
    String content,
    List<({String label, VoidCallback open})> links,
  ) {
    final List<InlineSpan> spanChildren = <InlineSpan>[];
    TextSpan link(String text, String label, VoidCallback open) {
      if (isTelevision) links.add((label: label, open: open));
      return TextSpan(
        text: text,
        style: TextStyle(color: theme.colorScheme.primary),
        recognizer: NoDeadlineTapGestureRecognizer()..onTap = open,
      );
    }

    content.splitMapJoin(
      _urlRegExp,
      onMatch: (Match match) {
        final matchStr = match[0]!;
        if (matchStr.startsWith('#')) {
          try {
            final url = match[2]!.replaceAll('"', '');
            final title = match[1]!;
            spanChildren.add(
              link(title, title.trim().isEmpty ? url : title, () {
                try {
                  PiliScheme.routePushFromUrl(url);
                } catch (err) {
                  SmartDialog.showToast(err.toString());
                }
              }),
            );
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else if (matchStr.startsWith('【')) {
          try {
            final isBV = match[3]!.startsWith('BV');
            final int validAv;
            final String validBv;
            if (isBV) {
              validBv = match[3]!;
              validAv = IdUtils.bv2av(validBv);
            } else {
              validAv = int.parse(match[3]!);
              validBv = IdUtils.av2bv(validAv);
            }
            spanChildren
              ..add(const TextSpan(text: '【'))
              ..add(
                link(
                  match[3]!,
                  trUi('查看视频 ${match[3]}', 'View video ${match[3]}'),
                  () {
                    PiliScheme.videoPush(validAv, validBv);
                  },
                ),
              )
              ..add(const TextSpan(text: '】'));
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else if (matchStr.startsWith('（')) {
          try {
            final dynId = match[4]!; // check dynId
            spanChildren
              ..add(const TextSpan(text: '（'))
              ..add(
                link(
                  trUi('查看动态', 'View post'),
                  trUi('查看动态 $dynId', 'View post $dynId'),
                  () {
                    PageUtils.pushDynFromId(id: dynId).catchError(
                      (err) => SmartDialog.showToast(err.toString()),
                    );
                  },
                ),
              )
              ..add(const TextSpan(text: '）'));
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else {
          spanChildren.add(
            link(trUi('\u{1F517}网页链接', '\u{1F517}Web link'), matchStr, () {
              PiliScheme.routePushFromUrl(matchStr);
            }),
          );
        }
        return '';
      },
      onNonMatch: (String nonMatchStr) {
        spanChildren.add(
          TextSpan(text: nonMatchStr),
        );
        return '';
      },
    );
    return TextSpan(children: spanChildren);
  }
}
