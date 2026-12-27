import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/stateful_builder.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/api_type.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide StatefulBuilder;

List<SettingsModel> get privacySettings => [
  NormalModel(
    onTap: (context, setState) => Get.toNamed('/blackListPage'),
    title: trUi('黑名单管理', 'Manage blocklist'),
    subtitle: trUi('已拉黑用户', 'Blocked users'),
    leading: const Icon(Icons.block),
  ),
  NormalModel(
    title: trUi('buvid设置', 'BUVID settings'),
    leading: const Icon(CustomIcons.identifier_circle),
    onTap: _showBuvidDialog,
  ),
  NormalModel(
    onTap: (context, setState) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(trUi('账号模式详情', 'Account mode details')),
          content: SelectionArea(
            child: SingleChildScrollView(
              child: _getAccountDetail(context),
            ),
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(trUi('确认', 'Confirm')),
            ),
          ],
        ),
      );
    },
    leading: const Icon(Icons.flag_outlined),
    title: trUi('了解账号模式', 'About account modes'),
    subtitle: trUi(
      '查看各个账号模式作用的API列表',
      'View the APIs used by each account mode',
    ),
  ),
];

Widget _getAccountDetail(BuildContext context) {
  final children = <Widget>[];
  final theme = TextTheme.of(context);
  for (final i in AccountType.values) {
    final url = ApiType.apiTypeSet[i];
    if (url == null) continue;

    children
      ..add(
        Center(child: Text(settingLabel(i.title), style: theme.titleMedium)),
      )
      ..add(Text(url.join('\n')));
  }
  return Column(
    spacing: 8,
    mainAxisSize: .min,
    crossAxisAlignment: .start,
    children: children,
  );
}

void _showBuvidDialog(BuildContext context, VoidCallback setState) {
  final filter = [
    FilteringTextInputFormatter.allow(
      RegExp(r"[a-z\d\-_]+", caseSensitive: false),
    ),
  ];
  final controllers = [
    (
      AnonymousAccount(),
      TextEditingController(text: AnonymousAccount().buvid),
    ),
    ...Accounts.account.values.map(
      (i) => (i, TextEditingController(text: i.buvid)),
    ),
  ];
  Widget fields() => Column(
    spacing: 8,
    mainAxisSize: .min,
    children: controllers
        .map(
          (i) => TextField(
            controller: i.$2,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'mid: ${i.$1.mid}',
              labelStyle: Theme.of(context).textTheme.titleMedium,
              suffixIcon: IconButton(
                onPressed: () => i.$2.text = LoginUtils.generateBuvid(),
                iconSize: 24,
                tooltip: trUi('随机', 'Randomize'),
                icon: const Icon(Icons.casino_outlined),
              ),
            ),
            inputFormatters: filter,
          ),
        )
        .toList(),
  );
  void save() {
    for (final (account, controller) in controllers) {
      if (controller.text.isNotEmpty) account.buvid = controller.text;
    }
  }

  void disposeFields() {
    for (final (_, controller) in controllers) {
      controller.dispose();
    }
  }

  if (isTelevision) {
    TvSettingPage.edit<bool>(
      context,
      title: trUi('buvid设置', 'BUVID settings'),
      fields: StatefulBuilder(
        onDispose: disposeFields,
        builder: (_, _) => fields(),
      ),
      readValue: () {
        save();
        return true;
      },
    );
    return;
  }
  showDialog<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      return StatefulBuilder(
        onDispose: disposeFields,
        builder: (context, _) => AlertDialog(
          title: const Text('buvid'),
          content: SingleChildScrollView(
            child: fields(),
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                trUi('取消', 'Cancel'),
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Get.back();
                save();
              },
              child: Text(trUi('确定', 'OK')),
            ),
          ],
        ),
      );
    },
  );
}
