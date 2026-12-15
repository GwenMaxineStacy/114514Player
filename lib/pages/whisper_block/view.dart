import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart'
    show KeywordBlockingItem;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/pages/whisper_block/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class WhisperBlockPage extends StatefulWidget {
  const WhisperBlockPage({
    super.key,
  });

  @override
  State<WhisperBlockPage> createState() => _WhisperBlockPageState();
}

class _WhisperBlockPageState extends State<WhisperBlockPage> {
  final _controller = Get.put(WhisperBlockController());

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (isTelevision) {
      return Obx(() {
        final state = _controller.loadingState.value;
        final words = state.dataOrNull;
        return TvMessageColumns(
          title: trUi('消息屏蔽词', 'Blocked words'),
          hasItems: state is Loading ? null : words?.isNotEmpty == true,
          actions: [
            if (words != null) ...[
              TextButton.icon(
                onPressed: _onAdd,
                icon: const Icon(Icons.add),
                label: Text(trUi('添加屏蔽词', 'Add blocked word')),
              ),
              if (_controller.listLimit != null)
                Text(
                  '${_controller.count.value}/${_controller.listLimit}',
                  textAlign: .center,
                ),
            ],
          ],
          body: words == null
              ? _buildBody(theme, state)
              : words.isEmpty
              ? Center(child: Text(trUi('还未添加屏蔽词', 'No blocked words yet')))
              : ListView.builder(
                  itemCount: words.length,
                  itemBuilder: (context, index) {
                    final word = words[index];
                    return ListTile(
                      title: Text(word.keyword),
                      trailing: const Icon(Icons.delete_outline),
                      onTap: () => _confirmRemove(word),
                    );
                  },
                ),
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(title: Text(trUi('消息屏蔽词', 'Blocked words'))),
      body: Obx(() => _buildBody(theme, _controller.loadingState.value)),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<KeywordBlockingItem>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => m3eLoading,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          trUi('点击屏蔽词即可删除', 'Select a word to remove it'),
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        if (_controller.listLimit != null)
                          Obx(
                            () => Text(
                              '${_controller.count.value}/${_controller.listLimit}',
                              style: TextStyle(
                                fontSize: 13,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: response
                            .map(
                              (e) => SearchText(
                                text: e.keyword,
                                onTap: (keyword) => _confirmRemove(e),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      left: 25,
                      right: 25,
                      bottom: MediaQuery.viewPaddingOf(context).bottom + 10,
                    ),
                    child: FilledButton.tonal(
                      onPressed: _onAdd,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.add, size: 22),
                          Text(trUi('添加消息屏蔽词', 'Add blocked word')),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Align(
                alignment: const Alignment(0, -0.5),
                child: Column(
                  spacing: 6,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgPicture.asset(Assets.error, height: 156),
                    Text(
                      trUi('还未添加屏蔽词', 'No blocked words yet'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      trUi(
                        '添加后，将不再接受包含屏蔽词的消息',
                        'Messages containing these words will be blocked.',
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: _onAdd,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add, size: 22),
                          Text(trUi('添加', 'Add')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      Error(:final errMsg) => scrollErrorWidget(
        errMsg: errMsg,
        onReload: _controller.onReload,
      ),
    };
  }

  void _confirmRemove(KeywordBlockingItem word) {
    showConfirmDialog(
      context: context,
      title: Text(trUi('删除屏蔽词？', 'Remove blocked word?')),
      content: Text(trUi('该屏蔽词将不再生效', 'This word will no longer be blocked.')),
      onConfirm: () => _controller.onRemove(word),
    );
  }

  void _onAdd() {
    String keyword = '';
    if (isTelevision) {
      void add() {
        if (keyword.isNotEmpty) _controller.onAdd(keyword);
      }

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(trUi('添加消息屏蔽词', 'Add blocked word')),
          content: TextField(
            autofocus: true,
            maxLength: _controller.charLimit,
            inputFormatters: [LengthLimitingTextInputFormatter(20)],
            onChanged: (value) => keyword = value,
            onSubmitted: (_) => add(),
          ),
          actions: [
            TextButton(onPressed: Get.back, child: Text(trUi('取消', 'Cancel'))),
            FilledButton(onPressed: add, child: Text(trUi('添加', 'Add'))),
          ],
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      enableDrag: false,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        return Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12) +
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          child: ViewInsetsSafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      trUi('添加消息屏蔽词', 'Add blocked word'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    GestureDetector(
                      onTap: Get.back,
                      behavior: HitTestBehavior.opaque,
                      child: Icon(
                        Icons.clear,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ).withRemoteFocus(),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  autofocus: true,
                  maxLength: _controller.charLimit,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: trUi('请输入', 'Enter a word'),
                    visualDensity: .standard,
                    hintStyle: const TextStyle(fontSize: 14),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    border: const OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.all(Radius.circular(25)),
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.onInverseSurface,
                  ),
                  onChanged: (value) => keyword = value,
                  inputFormatters: [LengthLimitingTextInputFormatter(20)],
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () {
                    if (keyword.isNotEmpty) {
                      _controller.onAdd(keyword);
                    }
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add, size: 22),
                      Text(trUi('添加消息屏蔽词', 'Add blocked word')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
