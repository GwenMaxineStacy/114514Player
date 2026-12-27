import 'package:PiliPlus/pages/dynamics_create/tv_form_focus.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/time_picker.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/pages/dynamics_create_reserve/controller.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart'
    show TextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide showTimePicker;

class CreateReservePage extends StatefulWidget {
  const CreateReservePage({super.key, this.sid});

  final int? sid;

  @override
  State<CreateReservePage> createState() => _CreateReservePageState();
}

class _CreateReservePageState extends State<CreateReservePage> {
  late final CreateReserveController _controller;
  late TextStyle _leadingStyle;

  @override
  void initState() {
    super.initState();
    _controller = Get.put(
      CreateReserveController(widget.sid),
      tag: Utils.generateRandomString(6),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _leadingStyle = TextStyle(
      fontSize: 15,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.9),
    );
    final divider = [
      const SizedBox(height: 10),
      Divider(
        height: 1,
        color: theme.colorScheme.outline.withValues(alpha: 0.1),
      ),
      const SizedBox(height: 10),
    ];
    return SimpleScaffold(
      appBar: AppBar(title: Text(trUi('添加直播预约', 'Schedule a live stream'))),
      body: CustomScrollView(
        slivers: [
          ViewSliverSafeArea.all(
            minTop: 16,
            minLeft: 16,
            minRight: 16,
            sliver: SliverList.list(
              children: [
                Row(
                  spacing: 12,
                  children: [
                    SizedBox(
                      width: 65,
                      child: Text(trUi('类型', 'Type'), style: _leadingStyle),
                    ),
                    Obx(
                      () => PopupMenuButton<int>(
                        requestFocus: isTelevision,
                        initialValue: _controller.subType.value,
                        onSelected: _controller.subType.call,
                        itemBuilder: (context) {
                          return [
                            formMenuItem(
                              selected: _controller.subType.value,
                              value: 0,
                              child: Text(trUi('公开直播', 'Public stream')),
                            ),
                            formMenuItem(
                              selected: _controller.subType.value,
                              value: 1,
                              child: Text(trUi('大航海直播', 'Members-only stream')),
                            ),
                          ];
                        },
                        child: Text(
                          _controller.subType.value == 0
                              ? trUi('公开直播', 'Public stream')
                              : trUi('大航海直播', 'Members-only stream'),
                        ),
                      ),
                    ),
                  ],
                ),
                ...divider,
                Row(
                  spacing: 12,
                  children: [
                    SizedBox(
                      width: 65,
                      child: Text(trUi('时间', 'Time'), style: _leadingStyle),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () async {
                          FocusManager.instance.primaryFocus?.unfocus();
                          DateTime? newDate = await showDatePicker(
                            context: context,
                            initialDate: _controller.date.value,
                            firstDate: _controller.now,
                            lastDate: _controller.end,
                          );
                          if (newDate != null && context.mounted) {
                            TimeOfDay? newTime = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                _controller.date.value,
                              ),
                            );
                            if (newTime != null) {
                              final newEndtime = DateTime(
                                newDate.year,
                                newDate.month,
                                newDate.day,
                                newTime.hour,
                                newTime.minute,
                              );
                              if (newEndtime.difference(DateTime.now()) >=
                                  const Duration(minutes: 5)) {
                                _controller.date.value = newEndtime;
                              } else {
                                SmartDialog.showToast(
                                  trUi(
                                    '至少选择5分钟之后',
                                    'Choose a time at least 5 minutes from now',
                                  ),
                                );
                              }
                            }
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Obx(
                            () => Text(
                              DateFormatUtils.longFormatD.format(
                                _controller.date.value,
                              ),
                            ),
                          ),
                        ),
                      ).withRemoteFocus(),
                    ),
                  ],
                ),
                ...divider,
                Obx(
                  () => _buildInput(
                    theme,
                    key: ValueKey(_controller.key),
                    initialValue: _controller.title.value,
                    onChanged: (value) => _controller
                      ..title.value = value
                      ..updateCanCreate(),
                    desc: trUi('标题', 'Title'),
                    hintText: trUi(
                      '请填写标题，最多14字',
                      'Title (up to 14 characters)',
                    ),
                    inputFormatters: [LengthLimitingTextInputFormatter(14)],
                  ),
                ),
                ...divider,
                const SizedBox(height: 25),
                Obx(() {
                  return FilledButton.tonal(
                    onPressed: _controller.canCreate.value
                        ? _controller.onCreate
                        : null,
                    child: Text(trUi('添加预约', 'Add reminder')),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInput(
    ThemeData theme, {
    Key? key,
    String? initialValue,
    required ValueChanged<String> onChanged,
    required String desc,
    String? hintText,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Row(
      spacing: 12,
      children: [
        SizedBox(
          width: 65,
          child: Text(
            desc,
            style: _leadingStyle,
          ),
        ),
        Expanded(
          child: TextFormField(
            key: key,
            initialValue: initialValue,
            onChanged: onChanged,
            onEditingComplete: isTelevision
                ? () => primaryFocus?.focusInDirection(.up)
                : null,
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: hintText ?? desc,
              hintStyle: TextStyle(
                fontSize: 15,
                color: theme.colorScheme.outline.withValues(alpha: 0.7),
              ),
            ),
            inputFormatters: inputFormatters,
          ).withTvFieldTraversal(),
        ),
      ],
    );
  }
}
