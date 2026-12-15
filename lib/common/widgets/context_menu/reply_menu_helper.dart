part of 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';

void showReplyCopyDialog(
  BuildContext context,
  String message,
  Map<String, Emote> emotes,
) {
  if (isTelevision && message.isNotEmpty) {
    showDialog<void>(
      context: context,
      builder: (_) => _TvReplyCopyDialog(message),
    );
    return;
  }
  bool showEmote = false;
  showDialog(
    context: context,
    builder: (context) => Dialog(
      constraints: const BoxConstraints.tightFor(width: 380),
      child: Padding(
        padding: const .symmetric(horizontal: 20, vertical: 16),
        child: SelectionArea(
          contextMenuBuilder: (_, state) {
            final buttonItems = state.contextMenuButtonItems;
            if (emotes.isNotEmpty) {
              buttonItems.insertOrAdd(
                3,
                ContextMenuButtonItem(
                  label: showEmote ? trUi('文本', 'Text') : trUi('表情', 'Emoji'),
                  onPressed: () {
                    state.hideAndClear();
                    showEmote = !showEmote;
                    (context as Element).markNeedsBuild();
                  },
                ),
              );
            }
            state.addLaunchMenuIfNeeded(buttonItems, index: 4);
            if (state.isUncollapsed) {
              buttonItems.add(
                ContextMenuButtonItem(
                  onPressed: () {
                    String text = RegExp.escape(state.selectedText!);
                    if (ReplyGrpc.enableFilter) text = '|$text';

                    showConfirmDialog(
                      context: context,
                      title: Text(
                        trUi(
                          '是否确认评论过滤的变更：',
                          'Apply these changes to the comment filter?',
                        ),
                      ),
                      content: Text.rich(
                        TextSpan(
                          text: ReplyGrpc.replyRegExp.pattern,
                          children: [
                            TextSpan(
                              text: text,
                              style: const TextStyle(
                                color: Colors.green,
                                fontWeight: .bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      onConfirm: () {
                        final filter = ReplyGrpc.replyRegExp.pattern + text;
                        ReplyGrpc.replyRegExp = RegExp(
                          filter,
                          caseSensitive: true,
                        );
                        ReplyGrpc.enableFilter = true;
                        GStorage.setting.put(
                          SettingBoxKey.banWordForReply,
                          filter,
                        );
                        SmartDialog.showToast(trUi('已保存', 'Saved'));
                      },
                    );
                  },
                  label: trUi('加入过滤', 'Add to filter'),
                ),
              );
            }
            return AdaptiveTextSelectionToolbar.buttonItems(
              buttonItems: buttonItems,
              anchors: state.contextMenuAnchors,
            );
          },
          child: SingleChildScrollView(
            child: Text.rich(
              showEmote
                  ? TextSpan(
                      children: emotes.entries.mapIndexed(
                        (i, e) {
                          final emote = e.value;
                          final size = emote.size.toInt() * 25.0;
                          return TextSpan(
                            children: [
                              if (i != 0) const TextSpan(text: '\n\n'),
                              WidgetSpan(
                                child: NetworkImgLayer(
                                  src: emote.url,
                                  type: .emote,
                                  width: size,
                                  height: size,
                                ),
                              ),
                              TextSpan(text: '\n${e.key}\n${emote.url}'),
                            ],
                          );
                        },
                      ).toList(),
                    )
                  : TextSpan(text: message),
              style: const TextStyle(fontSize: 15, height: 1.7),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TvReplyCopyDialog extends StatefulWidget {
  const _TvReplyCopyDialog(this.message);

  final String message;

  @override
  State<_TvReplyCopyDialog> createState() => _TvReplyCopyDialogState();
}

class _TvReplyCopyDialogState extends State<_TvReplyCopyDialog> {
  final _scroll = ScrollController();
  final _text = GlobalKey();
  // TextSelection uses UTF-16 offsets. Move by whole grapheme clusters.
  late final _offsets = widget.message.characters.fold<List<int>>(
    [0],
    (offsets, character) => offsets..add(offsets.last + character.length),
  );
  int _cursor = 0;
  int? _anchor;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealCursor() {
    if (!mounted || !_scroll.hasClients) return;
    final paragraph =
        _text.currentContext!.findRenderObject() as RenderParagraph;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(
        baseOffset: _offsets[_cursor],
        extentOffset: _offsets[_cursor + 1],
      ),
    );
    if (boxes.isEmpty) return;
    final position = _scroll.position;
    final box = boxes.first;
    final bottom = box.bottom - position.viewportDimension;
    final target = min(box.top, max(position.pixels, bottom));
    _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final start = _offsets[min(_anchor ?? _cursor, _cursor)];
    final end = _offsets[max(_anchor ?? _cursor, _cursor) + 1];
    final message = widget.message;
    final colors = ColorScheme.of(context);
    return AlertDialog(
      title: Text(
        _anchor == null
            ? trUi('确定选择起点', 'Press OK to set the start')
            : trUi('确定复制选中内容', 'Press OK to copy selection'),
      ),
      content: SizedBox(
        width: 520,
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            final key = event.logicalKey;
            if (key == .select || key == .enter || key == .numpadEnter) {
              if (event is KeyDownEvent) {
                if (_anchor == null) {
                  setState(() => _anchor = _cursor);
                } else {
                  Utils.copyText(message.substring(start, end));
                  Navigator.of(context).pop();
                }
              }
              return .handled;
            }
            final step = switch (key) {
              .arrowLeft => -1,
              .arrowRight => 1,
              .arrowUp => -10,
              .arrowDown => 10,
              _ => 0,
            };
            if (step == 0) return .ignored;
            if (event is! KeyUpEvent) {
              setState(
                () => _cursor = (_cursor + step).clamp(0, _offsets.length - 2),
              );
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _revealCursor(),
              );
            }
            return .handled;
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                trUi(
                  '左右移动一字，上下移动十字',
                  'Left and right move one character, up and down move ten',
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Text.rich(
                    key: _text,
                    TextSpan(
                      children: [
                        TextSpan(text: message.substring(0, start)),
                        TextSpan(
                          text: message.substring(start, end),
                          style: TextStyle(
                            backgroundColor: colors.primary,
                            color: colors.onPrimary,
                          ),
                        ),
                        TextSpan(text: message.substring(end)),
                      ],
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
}
