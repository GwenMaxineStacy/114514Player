import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/about/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/tv_catalog.dart';
import 'package:PiliPlus/pages/setting/language_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/webdav/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class _SettingsModel {
  final SettingType type;
  final (String, String)? subtitle;
  final Icon icon;

  const _SettingsModel({
    required this.type,
    this.subtitle,
    required this.icon,
  });
}

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});

  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  late SettingType _type = isTelevision ? .playSetting : .privacySetting;
  final RxBool _noAccount = Accounts.account.isEmpty.obs;
  late bool _isPortrait;
  late ThemeData theme;

  static List<_SettingsModel> get _items => [
    if (isTelevision)
      const _SettingsModel(
        type: .updateSetting,
        icon: Icon(Icons.system_update_alt),
      ),
    for (final item in _sharedItems)
      if (!isTelevision || item.type != SettingType.webdavSetting) item,
  ];

  static const _sharedItems = [
    _SettingsModel(
      type: .privacySetting,
      subtitle: ('账号、黑名单', 'Accounts and blocklist'),
      icon: Icon(Icons.privacy_tip_outlined),
    ),
    _SettingsModel(
      type: .recommendSetting,
      subtitle: (
        '推荐来源（web/app）、刷新保留内容、过滤器',
        'Web or app recommendations, items kept on refresh, filters',
      ),
      icon: Icon(Icons.explore_outlined),
    ),
    _SettingsModel(
      type: .videoSetting,
      subtitle: (
        '画质、音质、解码、缓冲、音频输出等',
        'Video and audio quality, decoding, buffering, audio output',
      ),
      icon: Icon(Icons.video_settings_outlined),
    ),
    _SettingsModel(
      type: .playSetting,
      subtitle: (
        '整体音量、响度均衡、全屏、后台播放、弹幕、字幕等',
        'Volume, loudness normalization, full screen, background playback, danmaku, subtitles',
      ),
      icon: Icon(Icons.touch_app_outlined),
    ),
    _SettingsModel(
      type: .dmSetting,
      subtitle: (
        '点击弹幕、弹幕行高、彩色弹幕、合并弹幕',
        'Tap actions, line height, colors, duplicate merging',
      ),
      icon: Icon(CustomIcons.dm_settings),
    ),
    _SettingsModel(
      type: .replySetting,
      subtitle: (
        '过滤、屏蔽、记录、默认展示等',
        'Filters, blocking, history, default display',
      ),
      icon: Icon(Icons.comment_outlined),
    ),
    _SettingsModel(
      type: .dynSetting,
      subtitle: ('过滤、屏蔽、默认展示等', 'Filters, blocking, default display'),
      icon: Icon(CustomIcons.motion_photos_on_outlined),
    ),
    _SettingsModel(
      type: .styleSetting,
      subtitle: (
        '横屏适配（平板）、侧栏、列宽、首页、动态红点、主题、字号、图片、帧率等',
        'Tablet layout, sidebar, column width, home screen, feed badges, theme, font size, images, frame rate',
      ),
      icon: Icon(Icons.style_outlined),
    ),
    _SettingsModel(
      type: .extraSetting,
      subtitle: (
        '震动、搜索、收藏、ai、评论、动态、代理、更新检查等',
        'Vibration, search, favorites, AI, comments, feed, proxy, updates',
      ),
      icon: Icon(Icons.extension_outlined),
    ),
    _SettingsModel(
      type: .webdavSetting,
      icon: Icon(MdiIcons.databaseCogOutline),
    ),
    _SettingsModel(
      type: .about,
      icon: Icon(Icons.info_outline),
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
    _isPortrait = MediaQuery.isPortraitOf(context);
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision && !_isPortrait) {
      return SimpleScaffold(
        body: ViewSafeArea(
          child: Row(
            children: [
              SizedBox(
                width: (MediaQuery.sizeOf(context).width * .24).clamp(
                  174.0,
                  260.0,
                ),
                child: _buildTvRail(),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: TvRailColumn(grid: true, child: _buildContent())),
            ],
          ),
        ),
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: _isPortrait ? Text(trUi('设置', 'Settings')) : Text(_type.title),
      ),
      body: ViewSafeArea(
        child: _isPortrait
            ? _buildList(theme)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: _buildList(theme),
                  ),
                  VerticalDivider(
                    width: 1,
                    color: theme.colorScheme.outline.withValues(alpha: 0.1),
                  ),
                  Expanded(flex: 6, child: _buildContent()),
                ],
              ),
      ),
    );
  }

  Widget _buildContent() => switch (_type) {
    .webdavSetting => const WebDavSettingPage(showAppBar: false),
    .about => const AboutPage(showAppBar: false),
    _ => CommonSetting(
      settingType: _type,
      key: ValueKey(Pref.showMobileFeatures),
      showAppBar: false,
    ),
  };

  Future<void> _showMobileFeatures(bool value) async {
    await GStorage.setting.put(SettingBoxKey.showMobileFeatures, value);
    if (mounted) setState(() {});
  }

  Widget _buildTvRail() {
    final colors = theme.colorScheme;
    const playback = [
      SettingType.playSetting,
      SettingType.videoSetting,
      SettingType.dmSetting,
      SettingType.updateSetting,
    ];
    Widget category(_SettingsModel item) {
      final selected = _type == item.type;
      final player = item.type == .playSetting;
      return Semantics(
        selected: selected,
        child: ListTile(
          autofocus: player,
          selected: selected,
          selectedTileColor: colors.secondaryContainer,
          selectedColor: colors.onSecondaryContainer,
          leading: player ? const Icon(Icons.play_circle_outline) : item.icon,
          title: Text(tvCategoryTitle(item.type)),
          onTap: () => _toPage(item.type),
        ),
      );
    }

    return TvRailColumn(
      tabs: true,
      child: Material(
        color: colors.surfaceContainerLow,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(8),
          child: ListTileTheme(
            data: ListTileThemeData(
              dense: true,
              minLeadingWidth: 24,
              horizontalTitleGap: 12,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              titleTextStyle: theme.textTheme.titleMedium,
            ),
            child: Column(
              children: [
                const LanguageTile(),
                ListTile(
                  leading: const Icon(Icons.search),
                  title: Text(trUi('搜索设置', 'Search settings')),
                  onTap: () => Get.toNamed('/settingsSearch'),
                ),
                const Divider(),
                for (final type in playback)
                  category(_items.firstWhere((item) => item.type == type)),
                diagnosticsSetting.widget,
                const Divider(),
                for (final item in _items)
                  if (!playback.contains(item.type)) category(item),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.mouse_outlined),
                  title: Text(trUi('遥控器指针', 'Remote pointer')),
                  onTap: enableTvPointer,
                ),
                ListTile(
                  leading: Icon(
                    Pref.showMobileFeatures
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  title: Text(trUi('显示手机专用设置', 'Show mobile settings')),
                  trailing: Text(
                    Pref.showMobileFeatures
                        ? trUi('开', 'On')
                        : trUi('关', 'Off'),
                  ),
                  onTap: () => _showMobileFeatures(!Pref.showMobileFeatures),
                ),
                if (Platform.isAndroid && !isSystemTelevision)
                  _televisionOverrideTile(),
                ListTile(
                  leading: const Icon(Icons.switch_account_outlined),
                  title: Text(trUi('切换账号', 'Switch account')),
                  onTap: () => LoginPageController.switchAccountDialog(context),
                ),
                _logoutTile(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _televisionOverrideTile() => SwitchListTile(
    value: televisionOverride,
    title: Text(
      trUi('电视遥控模式', 'TV remote mode'),
      style: theme.textTheme.titleMedium,
    ),
    subtitle: Text(
      trUi(
        '适用于未自动识别的安卓盒子，重启应用后生效',
        'For Android TV boxes that were not detected automatically. Restart the app to apply.',
      ),
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.outline,
      ),
    ),
    onChanged: (value) async {
      await setTelevisionOverride(value);
      if (mounted) setState(() {});
    },
  );

  Widget _logoutTile() => Obx(
    () => _noAccount.value
        ? const SizedBox.shrink()
        : ListTile(
            leading: const Icon(Icons.logout_outlined),
            onTap: () => _logoutDialog(context),
            title: Text(
              trUi('退出登录', 'Sign out'),
              style: theme.textTheme.titleMedium,
            ),
          ),
  );

  @override
  void dispose() {
    _noAccount.close();
    super.dispose();
  }

  void _toPage(SettingType type) {
    if (_isPortrait) {
      Get.to(
        () => switch (type) {
          .webdavSetting => const WebDavSettingPage(),
          .about => const AboutPage(),
          _ => CommonSetting(settingType: type),
        },
      );
    } else {
      _type = type;
      setState(() {});
    }
  }

  Color? _getTileColor(ThemeData theme, SettingType type) {
    if (_isPortrait) {
      return null;
    } else {
      return type == _type ? theme.colorScheme.onInverseSurface : null;
    }
  }

  Widget _buildList(ThemeData theme) {
    final padding = MediaQuery.viewPaddingOf(context);
    TextStyle titleStyle = theme.textTheme.titleMedium!;
    TextStyle subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.outline,
    );
    return ListView(
      padding: EdgeInsets.only(bottom: padding.bottom + 100),
      children: [
        _buildSearchItem(theme),
        if (isTelevision)
          SwitchListTile(
            value: Pref.showMobileFeatures,
            title: Text(
              trUi('显示隐藏功能', 'Show hidden features'),
              style: titleStyle,
            ),
            subtitle: Text(
              trUi(
                '画中画、后台播放、触屏手势等',
                'Picture-in-picture, background playback, touch gestures',
              ),
              style: subTitleStyle,
            ),
            onChanged: _showMobileFeatures,
          ),
        if (Platform.isAndroid && !isSystemTelevision)
          _televisionOverrideTile(),
        if (isTelevision)
          ListTile(
            onTap: enableTvPointer,
            leading: const Icon(Icons.mouse_outlined),
            title: Text(trUi('遥控器指针', 'Remote pointer'), style: titleStyle),
            subtitle: Text(
              trUi('支持点击、长按和拖动', 'Click, press and hold, or drag'),
              style: subTitleStyle,
            ),
          ),
        ..._items
            .take(_items.length - 1)
            .map(
              (item) => ListTile(
                tileColor: _getTileColor(theme, item.type),
                onTap: () => _toPage(item.type),
                leading: item.icon,
                title: Text(item.type.title, style: titleStyle),
                subtitle: item.subtitle == null
                    ? null
                    : Text(
                        trUi(item.subtitle!.$1, item.subtitle!.$2),
                        style: subTitleStyle,
                      ),
              ),
            ),
        ListTile(
          onTap: () => LoginPageController.switchAccountDialog(context),
          leading: const Icon(Icons.switch_account_outlined),
          title: Text(trUi('切换账号', 'Switch account'), style: titleStyle),
        ),
        _logoutTile(),
        ListTile(
          tileColor: _getTileColor(theme, _items.last.type),
          onTap: () => _toPage(_items.last.type),
          leading: _items.last.icon,
          title: Text(_items.last.type.title, style: titleStyle),
        ),
        const LanguageTile(),
      ],
    );
  }

  Future<void> _removeAccounts(Set<LoginAccount> accounts) async {
    await Accounts.deleteAll(accounts);
    if (mounted) _noAccount.value = Accounts.account.isEmpty;
  }

  static Future<LoginAccount?> _logoutWrapper(LoginAccount account) async {
    try {
      final res = await LoginHttp.logout(account);
      return res.isSuccess ? account : null;
    } catch (e, s) {
      Utils.reportError(e, s);
      return null;
    }
  }

  Future<void> _logoutDialog(BuildContext context) async {
    final result = await showDialog<Set<LoginAccount>>(
      context: context,
      builder: (context) => MultiSelectDialog<LoginAccount>(
        title: trUi('选择要登出的账号uid', 'Select account IDs to sign out'),
        initValues: const Iterable.empty(),
        values: {
          for (final i in Accounts.account.values) i: i.mid.toString(),
        },
      ),
    );
    if (!context.mounted || result == null || result.isEmpty) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(trUi('提示', 'Sign out')),
          content: Text(
            "${trUi('确认要退出以下账号登录吗', 'Sign out of these accounts?')}\n\n${result.map((i) => i.mid).join('\n')}",
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                trUi('点错了', 'Cancel'),
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Get.back();
                _removeAccounts(result);
              },
              child: Text(
                trUi('仅登出', 'Sign out locally'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: () async {
                SmartDialog.showLoading();
                final res = await Future.wait(result.map(_logoutWrapper));
                SmartDialog.dismiss();
                final logoutAccounts = res.nonNulls.toSet();
                if (logoutAccounts.isEmpty) {
                  SmartDialog.showToast(
                    trUi(
                      '所选账号均退出登录失败',
                      'Could not sign out of any selected account',
                    ),
                  );
                } else {
                  Get.back();
                  _removeAccounts(logoutAccounts);
                  if (logoutAccounts.length != result.length) {
                    result.removeWhere(logoutAccounts.contains);
                    SmartDialog.showToast(
                      isEnglish
                          ? 'Could not sign out of accounts ${result.map((i) => i.mid).join(", ")}'
                          : '账号 ${result.map((i) => i.mid).join(",")} 退出登录失败',
                    );
                  }
                }
              },
              child: Text(trUi('确认', 'Confirm')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchItem(ThemeData theme) => Padding(
    padding: const EdgeInsets.only(
      left: 16,
      right: 16,
      bottom: 8,
    ),
    child: Material(
      color: theme.colorScheme.onInverseSurface,
      borderRadius: const BorderRadius.all(Radius.circular(50)),
      child: InkWell(
        autofocus: isTelevision,
        onTap: () => Get.toNamed('/settingsSearch'),
        borderRadius: const BorderRadius.all(Radius.circular(50)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  size: 18,
                  applyTextScaling: true,
                  Icons.search,
                ),
                Text(
                  trUi(' 搜索', ' Search'),
                  style: const TextStyle(height: 1),
                  strutStyle: const StrutStyle(height: 1, leading: 0),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
