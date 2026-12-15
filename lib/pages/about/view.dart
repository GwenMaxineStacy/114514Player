import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_svg/flutter_svg.dart' show SvgPicture;
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  final currentVersion =
      '${BuildConfig.versionName}+${BuildConfig.versionCode}';
  RxString cacheSize = ''.obs;

  late int _pressCount = 0;

  @override
  void initState() {
    super.initState();
    getCacheSize();
  }

  @override
  void dispose() {
    cacheSize.close();
    super.dispose();
  }

  void getCacheSize() {
    CacheManager.loadApplicationCache().then((res) {
      if (mounted) {
        cacheSize.value = res.formatSize;
      }
    });
  }

  void _showDialog() => showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      content: TextField(
        autofocus: true,
        onSubmitted: (value) {
          Get.back();
          if (value.isNotEmpty) {
            PiliScheme.routePushFromUrl(value);
          }
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const style = TextStyle(fontSize: 15);
    final outline = theme.colorScheme.outline;
    final subTitleStyle = TextStyle(fontSize: 13, color: outline);
    final showAppBar = widget.showAppBar;
    final padding = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: Text(trUi('关于', 'About'))) : null,
      body: ListView(
        padding: EdgeInsets.only(
          left: showAppBar ? padding.left : 0,
          right: showAppBar ? padding.right : 0,
          bottom: padding.bottom + 100,
        ),
        children: [
          GestureDetector(
            onTap: () {
              if (++_pressCount == 5) {
                _pressCount = 0;
                _showDialog();
              }
            },
            onSecondaryTap: PlatformUtils.isDesktop ? _showDialog : null,
            child: SvgPicture.asset(
              Assets.logo,
              width: 150,
              height: 150,
              excludeFromSemantics: true,
            ),
          ).withRemoteFocus(),
          ListTile(
            title: Text(
              Constants.appName,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium!.copyWith(height: 2),
            ),
            subtitle: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    trUi(
                      '使用Flutter开发的B站第三方客户端',
                      'A third-party Bilibili client built with Flutter',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: outline),
                    semanticsLabel: trUi(
                      '与你一起，发现不一样的世界',
                      'Discover a different world together',
                    ),
                  ),
                ),
                Icon(
                  Icons.accessibility_new,
                  semanticLabel: trUi("无障碍适配", 'Accessibility support'),
                  size: 18,
                ),
              ],
            ),
          ),
          ListTile(
            onTap: () => Update.checkUpdate(false),
            onLongPress: () => Utils.copyText(currentVersion),
            onSecondaryTap: PlatformUtils.isMobile
                ? null
                : () => Utils.copyText(currentVersion),
            title: Text(trUi('当前版本', 'Current version')),
            leading: const Icon(Icons.commit_outlined),
            trailing: Text(
              currentVersion,
              style: subTitleStyle,
            ),
          ),
          ListTile(
            title: Text(
              '''
Build Time: ${DateFormatUtils.format(BuildConfig.buildTime, format: DateFormatUtils.longFormatDs)}
Commit Hash: ${BuildConfig.commitHash}''',
              style: const TextStyle(fontSize: 14),
            ),
            leading: const Icon(Icons.info_outline),
            onTap: () => PageUtils.launchURL(
              '${Constants.sourceCodeUrl}/commit/${BuildConfig.commitHash}',
            ),
            onLongPress: () => Utils.copyText(BuildConfig.commitHash),
            onSecondaryTap: PlatformUtils.isMobile
                ? null
                : () => Utils.copyText(BuildConfig.commitHash),
          ),
          Divider(
            thickness: 1,
            height: 30,
            color: theme.colorScheme.outlineVariant,
          ),
          ListTile(
            onTap: () => PageUtils.launchURL(Constants.sourceCodeUrl),
            leading: const Icon(Icons.code),
            title: const Text('Source Code'),
            subtitle: Text(Constants.sourceCodeUrl, style: subTitleStyle),
          ),
          ListTile(
            onTap: () => Get.to(() => const OpenSourceLicensesPage()),
            leading: const Icon(Icons.description_outlined),
            title: Text(trUi('开源许可', 'Open-source licenses')),
            trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
          ),
          if (Platform.isAndroid)
            ListTile(
              onTap: AndroidHelper.openLinkVerifySettings,
              leading: const Icon(MdiIcons.linkBoxOutline),
              title: Text(trUi('打开受支持的链接', 'Open supported links')),
              trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
            ),
          ListTile(
            onTap: () =>
                PageUtils.launchURL('${Constants.sourceCodeUrl}/issues'),
            leading: const Icon(Icons.feedback_outlined),
            title: Text(trUi('问题反馈', 'Send feedback')),
            trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
          ),
          ListTile(
            onTap: () => Get.toNamed('/logs'),
            onLongPress: LoggerUtils.clearLogs,
            onSecondaryTap: PlatformUtils.isMobile
                ? null
                : LoggerUtils.clearLogs,
            leading: const Icon(Icons.bug_report_outlined),
            title: Text(trUi('错误日志', 'Error logs')),
            subtitle: Text(
              trUi('长按清除日志', 'Long-press to clear logs'),
              style: subTitleStyle,
            ),
            trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
          ),
          ListTile(
            onTap: () {
              if (cacheSize.value.isNotEmpty) {
                showConfirmDialog(
                  context: context,
                  title: Text(trUi('提示', 'Clear cache?')),
                  content: Text(
                    trUi(
                      '该操作将清除图片及网络请求缓存数据，确认清除？',
                      'Clear cached images and network requests?',
                    ),
                  ),
                  onConfirm: () async {
                    SmartDialog.showLoading(msg: trUi('正在清除...', 'Clearing…'));
                    try {
                      await CacheManager.clearLibraryCache();
                      SmartDialog.showToast(trUi('清除成功', 'Cache cleared'));
                    } catch (err) {
                      SmartDialog.showToast(err.toString());
                    } finally {
                      SmartDialog.dismiss();
                    }
                    getCacheSize();
                  },
                );
              }
            },
            leading: const Icon(Icons.delete_outline),
            title: Text(trUi('清除缓存', 'Clear cache')),
            subtitle: Obx(
              () => Text(
                trUi(
                  '图片及网络缓存 ${cacheSize.value}',
                  'Image and network cache: ${cacheSize.value}',
                ),
                style: subTitleStyle,
              ),
            ),
          ),
          ListTile(
            title: Text(trUi('导入/导出登录信息', 'Import/export sign-in data')),
            leading: const Icon(Icons.import_export_outlined),
            onTap: () => showImportExportDialog<Map<String, dynamic>>(
              context,
              title: trUi('登录信息', 'Sign-in data'),
              localFileName: () => 'account',
              onExport: () =>
                  Utils.jsonEncoder.convert(Accounts.account.toMap()),
              onImport: Accounts.importJsonAccount,
            ),
          ),
          ListTile(
            title: Text(trUi('导入/导出设置', 'Import/export settings')),
            dense: false,
            leading: const Icon(Icons.import_export_outlined),
            onTap: () => showImportExportDialog<Map<String, dynamic>>(
              context,
              title: trUi('设置', 'Settings'),
              localFileName: () => 'setting_${DeviceUtils.platformName}',
              onExport: GStorage.exportAllSettings,
              onImport: GStorage.importAllJsonSettings,
            ),
          ),
          ListTile(
            title: Text(trUi('导入/导出所有数据', 'Import/export all data')),
            dense: false,
            leading: const Icon(Icons.archive_outlined),
            onTap: () => showDataImportExportDialog(context),
          ),
          ListTile(
            title: Text(trUi('重置所有设置', 'Reset all settings')),
            leading: const Icon(Icons.settings_backup_restore_outlined),
            onTap: () => showDialog(
              context: context,
              builder: (context) {
                return SimpleDialog(
                  clipBehavior: Clip.hardEdge,
                  title: Text(trUi('是否重置所有设置？', 'Reset all settings?')),
                  children: [
                    DialogOption(
                      onPressed: () async {
                        Get.back();
                        await Future.wait([
                          GStorage.setting.clear(),
                          GStorage.video.clear(),
                        ]);
                        SmartDialog.showToast(trUi('重置成功', 'Reset complete'));
                      },
                      child: Text(
                        trUi('重置可导出的设置', 'Reset exportable settings'),
                        style: style,
                      ),
                    ),
                    DialogOption(
                      onPressed: () async {
                        Get.back();
                        await GStorage.clear();
                        SmartDialog.showToast(trUi('重置成功', 'Reset complete'));
                      },
                      child: Text(
                        trUi(
                          '重置所有数据（含登录信息）',
                          'Reset all data, including sign-in information',
                        ),
                        style: style,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class OpenSourceLicensesPage extends StatefulWidget {
  const OpenSourceLicensesPage({super.key});

  @override
  State<OpenSourceLicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<OpenSourceLicensesPage> {
  late final _licenses = _loadLicenses();

  Future<List<MapEntry<String, List<LicenseEntry>>>> _loadLicenses() async {
    final byPackage = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final name in entry.packages) {
        (byPackage[name] ??= []).add(entry);
      }
    }
    return byPackage.entries.toList()..sort((a, b) {
      final aFont = a.key.startsWith('114514Player / ');
      final bFont = b.key.startsWith('114514Player / ');
      if (aFont != bFont) return aFont ? -1 : 1;
      return a.key.toLowerCase().compareTo(b.key.toLowerCase());
    });
  }

  @override
  Widget build(BuildContext context) => SimpleScaffold(
    appBar: AppBar(title: Text(trUi('开源许可', 'Open-source licenses'))),
    body: FutureBuilder(
      future: _licenses,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              trUi(
                '许可加载失败，请返回后重试',
                'Could not load licenses. Go back and try again.',
              ),
            ),
          );
        }
        final packages = snapshot.data;
        if (packages == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView.builder(
          itemCount: packages.length,
          itemBuilder: (context, index) {
            final package = packages[index];
            return ListTile(
              autofocus: index == 0,
              title: Text(package.key),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Get.to(() => _LicenseReader(package)),
            );
          },
        );
      },
    ),
  );
}

class _LicenseReader extends StatefulWidget {
  const _LicenseReader(this.package);

  final MapEntry<String, List<LicenseEntry>> package;

  @override
  State<_LicenseReader> createState() => _LicenseReaderState();
}

class _LicenseReaderState extends State<_LicenseReader> {
  final _scroll = ScrollController();
  late final _text = widget.package.value
      .map((entry) {
        if (entry is LicenseEntryWithLineBreaks) return entry.text;
        return entry.paragraphs.map((p) => p.text).join('\n\n');
      })
      .join('\n\n');

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SimpleScaffold(
    appBar: AppBar(title: Text(widget.package.key)),
    body: Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        final key = event.logicalKey;
        if (key != .arrowDown && key != .arrowUp) return .ignored;
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          final position = _scroll.position;
          final step =
              position.viewportDimension * (key == .arrowDown ? .75 : -.75);
          position.jumpTo(
            (position.pixels + step).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
        }
        return .handled;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.all(24),
        child: Text(_text),
      ),
    ),
  );
}
