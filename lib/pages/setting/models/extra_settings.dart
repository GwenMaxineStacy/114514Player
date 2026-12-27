import 'dart:io' show Platform, Directory;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart'
    show RefreshIndicator, displacement, refreshDragExtent;
import 'package:PiliPlus/common/widgets/radio_widget.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop, touchSlopH;
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart'
    show ImageGridView, ImageModel;
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/setting_labels.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_update.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, PlatformException;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get extraSettings => [
  if (PlatformUtils.isDesktop) ...[
    SwitchModel(
      title: trUi('退出时最小化', 'Minimize on exit'),
      leading: const Icon(Icons.exit_to_app),
      setKey: SettingBoxKey.minimizeOnExit,
      defaultVal: true,
      onChanged: (value) => WindowController.instance.minimizeOnExit = value,
    ),
    NormalModel(
      title: trUi('缓存路径', 'Cache folder'),
      getSubtitle: () => downloadPath,
      leading: const Icon(Icons.storage),
      onTap: _showDownPathDialog,
    ),
  ] else if (Platform.isAndroid && Pref.showMobileFeatures)
    SwitchModel(
      title: trUi(
        '允许三方APP访问私有存储',
        'Allow other apps to access private storage',
      ),
      subtitle: trUi(
        '允许三方APP（例如MT管理器）通过访问外部存储的方式访问私有存储下的文件',
        'Allow apps such as MT Manager to access private files through external storage',
      ),
      leading: const Icon(Icons.storage),
      setKey: SettingBoxKey.enableDocProvider,
      defaultVal: Pref.enableDocProvider,
      onChanged: AndroidHelper.updateDocProvider,
    ),
  if (!isTelevision) ...skipSettings,
  if (Pref.showMobileFeatures) ...[
  SwitchModel(
    title: trUi('禁用 SSL 证书验证', 'Disable SSL certificate verification'),
    subtitle: trUi(
      '谨慎开启，禁用容易受到中间人攻击',
      'Disabling verification makes connections vulnerable to interception',
    ),
    leading: const Icon(Icons.security),
    needReboot: true,
    setKey: SettingBoxKey.badCertificateCallback,
  ),
  SwitchModel(
    title: trUi('使用外部浏览器打开链接', 'Open links in an external browser'),
    leading: const Icon(Icons.open_in_browser),
    setKey: SettingBoxKey.openInBrowser,
    defaultVal: false,
  ),
  ],
  if (Pref.showMobileFeatures) ...[
    NormalModel(
      title: trUi('横向滑动阈值', 'Horizontal swipe threshold'),
      getSubtitle: () => trUi(
        '当前:「${Pref.touchSlopH}」，系统默认值: $deviceTouchSlop',
        'Current: ${Pref.touchSlopH}. System default: $deviceTouchSlop',
      ),
      onTap: _showTouchSlopDialog,
      leading: const Icon(Icons.pan_tool_alt_outlined),
    ),
    NormalModel(
      title: trUi('刷新指示器高度', 'Refresh indicator height'),
      leading: const Icon(Icons.height),
      getSubtitle: () => trUi(
        '当前指示器高度: ${Pref.refreshDisplacement}, 刷新滑动距离: $refreshDragExtent',
        'Indicator height: ${Pref.refreshDisplacement}. Pull distance: $refreshDragExtent',
      ),
      onTap: _showRefreshDialog,
    ),
  ],
  SwitchModel(
    title: trUi('显示热门推荐', 'Show featured lists'),
    subtitle: trUi(
      '热门页面显示每周必看等推荐内容入口',
      'Show links such as Weekly Picks on the Popular page',
    ),
    leading: const Icon(Icons.local_fire_department_outlined),
    setKey: SettingBoxKey.showHotRcmd,
    defaultVal: false,
    needReboot: true,
  ),
  SwitchModel(
    title: trUi('搜索建议', 'Search suggestions'),
    leading: const Icon(Icons.search),
    setKey: SettingBoxKey.searchSuggestion,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('记录搜索历史', 'Save search history'),
    leading: const Icon(Icons.history),
    setKey: SettingBoxKey.recordSearchHistory,
    defaultVal: true,
  ),
  if (Pref.showMobileFeatures) ...[
  SwitchModel(
    title: trUi('预览 Live Photo', 'Preview Live Photos'),
    subtitle: trUi(
      '开启则以视频形式预览 Live Photo，否则预览静态图片',
      'Play Live Photos as videos when enabled. Otherwise show still images.',
    ),
    leading: const Icon(Icons.image_outlined),
    setKey: SettingBoxKey.enableLivePhoto,
    defaultVal: true,
    onChanged: (value) => ImageModel.enableLivePhoto = value,
  ),
  ],
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: trUi('侧滑关闭二级页面', 'Swipe back from subpages'),
      leading: const Icon(CustomIcons.touch_app_rotate_270),
      setKey: SettingBoxKey.slideDismissReplyPage,
      defaultVal: Platform.isIOS,
      onChanged: (value) => CommonSlideMixin.slideDismissReplyPage = value,
    ),
  SwitchModel(
    title: trUi('展示追番时间表', 'Show the release calendar for followed shows'),
    leading: const Icon(MdiIcons.chartTimelineVariantShimmer),
    setKey: SettingBoxKey.showPgcTimeline,
    defaultVal: true,
    needReboot: true,
  ),
  if (Pref.showMobileFeatures) ...[
  SwitchModel(
    title: trUi('静默下载图片', 'Download images silently'),
    subtitle: trUi('不显示下载 Loading 弹窗', 'Hide the download progress dialog'),
    leading: const Icon(Icons.download_for_offline_outlined),
    setKey: SettingBoxKey.silentDownImg,
    defaultVal: false,
    onChanged: (value) => ImageUtils.silentDownImg = value,
  ),
  ],
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: trUi('长按/右键显示图片菜单', 'Long-press or right-click for image options'),
      leading: const Icon(Icons.menu),
      setKey: SettingBoxKey.enableImgMenu,
      defaultVal: false,
      onChanged: (value) => ImageGridView.enableImgMenu = value,
    ),
    SwitchModel(
      setKey: SettingBoxKey.feedBackEnable,
      onChanged: (value) {
        enableFeedback = value;
        feedBack();
      },
      leading: const Icon(Icons.vibration_outlined),
      title: trUi('震动反馈', 'Haptic feedback'),
      subtitle: trUi(
        '请确定手机设置中已开启震动反馈',
        'Enable haptic feedback in your device settings',
      ),
    ),
  ],
  SwitchModel(
    title: trUi('大家都在搜', 'Trending searches'),
    subtitle: trUi('是否展示「大家都在搜」', 'Show what others are searching for'),
    leading: const Icon(Icons.data_thresholding_outlined),
    setKey: SettingBoxKey.enableHotKey,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('搜索发现', 'Search discovery'),
    subtitle: trUi('是否展示「搜索发现」', 'Show suggested topics on the search page'),
    leading: const Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableSearchRcmd,
    defaultVal: true,
  ),
  SwitchModel(
    title: trUi('搜索默认词', 'Default search term'),
    subtitle: trUi('是否展示搜索框默认词', 'Show a suggested term in the search box'),
    leading: const Icon(Icons.whatshot_outlined),
    setKey: SettingBoxKey.enableSearchWord,
    defaultVal: false,
    onChanged: (val) {
      try {
        final controller = Get.find<HomeController>()..enableSearchWord = val;
        if (val) {
          controller.querySearchDefault();
        } else {
          controller.defaultSearch.value = '';
        }
      } catch (_) {}
    },
  ),
  SwitchModel(
    title: trUi('快速收藏', 'Quick favorites'),
    subtitle: trUi(
      '点击设置默认收藏夹\n点按收藏至默认，长按选择文件夹',
      'Tap to choose a default folder.\nTap Favorite to save there or hold to choose a folder.',
    ),
    leading: const Icon(Icons.bookmark_add_outlined),
    setKey: SettingBoxKey.enableQuickFav,
    onTap: _showFavDialog,
    defaultVal: false,
  ),
  SwitchModel(
    title: trUi('启用AI总结', 'AI summaries'),
    subtitle: trUi('视频详情页开启AI总结', 'Show AI summaries on video details pages'),
    leading: const Icon(Icons.engineering_outlined),
    setKey: SettingBoxKey.enableAi,
    defaultVal: false,
  ),
  SwitchModel(
    title: trUi('消息页禁用"收到的赞"功能', 'Disable Likes received in Messages'),
    subtitle: trUi(
      '禁止打开入口，降低网络社交依赖',
      'Block access to likes to reduce social media use',
    ),
    leading: const Icon(Icons.beach_access_outlined),
    setKey: SettingBoxKey.disableLikeMsg,
    defaultVal: false,
  ),
  if (!isTelevision) ...connectionSettings,
  if (!isTelevision) ...updateSettings,
];

List<SettingsModel> get skipSettings => [
  SplitModel(
    normalModel: NormalModel.split(
      title: trUi('空降助手', 'SponsorBlock'),
      subtitle: trUi('点击配置', 'Tap to configure'),
      leading: const Icon(CustomIcons.shield_play_arrow),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSponsorBlock,
      onTap: (context) => Get.toNamed('/sponsorBlock'),
    ),
  ),
  PopupModel<SkipType>(
    title: trUi('番剧片头/片尾跳过类型', 'Anime intro and outro skipping'),
    leading: const Icon(MdiIcons.debugStepOver),
    value: () => Pref.pgcSkipType,
    items: SkipType.values,
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.pgcSkipType, value.index)
        .whenComplete(setState),
  ),
];

List<SettingsModel> get connectionSettings => [
  SwitchModel(
    title: trUi('启用HTTP/2', 'Enable HTTP/2'),
    leading: const Icon(Icons.swap_horizontal_circle_outlined),
    setKey: SettingBoxKey.enableHttp2,
    defaultVal: false,
    needReboot: true,
  ),
  NormalModel(
    title: trUi('连接重试次数', 'Connection retries'),
    subtitle: trUi('为0时禁用', 'Set to 0 to disable'),
    leading: const Icon(Icons.repeat),
    onTap: _showReplyCountDialog,
  ),
  NormalModel(
    title: trUi('连接重试间隔', 'Retry interval'),
    subtitle: trUi(
      '实际间隔 = 间隔 * 第x次重试',
      'Delay equals the interval multiplied by the retry number',
    ),
    leading: const Icon(Icons.more_time_outlined),
    onTap: _showReplyDelayDialog,
  ),
  SplitModel(
    normalModel: NormalModel.split(
      title: trUi('设置代理', 'Set proxy'),
      subtitle: trUi('设置代理 host:port', 'Enter the proxy as host:port'),
      leading: const Icon(Icons.airplane_ticket_outlined),
    ),
    switchModel: const SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSystemProxy,
      onTap: _showProxyDialog,
    ),
  ),
  NormalModel(
    title: trUi('最大缓存大小', 'Maximum cache size'),
    getSubtitle: () => trUi(
      '当前最大缓存大小: 「${Pref.maxCacheSize.formatSize}」',
      'Current limit: ${Pref.maxCacheSize.formatSize}',
    ),
    leading: const Icon(Icons.delete_outlined),
    onTap: _showCacheDialog,
  ),
];

List<SettingsModel> get updateSettings => [
  SwitchModel(
    title: trUi('检查更新', 'Check for updates'),
    subtitle: isTelevision
        ? trUi(
            '识别到应用商店安装时默认关闭，侧载或来源未知时默认开启。系统记录可能缺失或随更新改变，手动选择优先。开启后启动时自动检查并下载新版，首页左下角显示进度。下载完成可按确定安装，或下次启动时打开安装界面。关闭后停止下载和安装提示。',
            'Off by default for detected store installs and on for sideloaded or unknown installs. Install records may be missing or change after updates. Your choice takes priority. When enabled, the app checks and downloads updates at startup. Progress appears at the bottom left of Home. Press OK to install when ready or open the installer on next launch. Turning this off stops downloads and install prompts.',
          )
        : Platform.isAndroid
        ? trUi(
            '启动时自动检查并下载匹配的手机版。在「关于」查看进度并安装，或下次启动时确认安装。',
            'Check and download phone updates on startup. View progress and install in About, or confirm at the next launch.',
          )
        : trUi('每次启动时检查是否需要更新', 'Check for updates on every launch'),
    leading: const Icon(Icons.system_update_alt),
    setKey: SettingBoxKey.autoUpdate,
    defaultVal: autoUpdateDefault,
    onChanged: (val) {
      if (val) {
        Update.checkUpdate(false);
      } else if (isTelevision || Platform.isAndroid) {
        TvUpdate.instance.disable();
      }
    },
  ),
  if (Platform.isAndroid && DeviceUtils.sdkInt >= 28)
    NormalModel(
      title: trUi('历史版本', 'Previous versions'),
      subtitle: trUi(
        '开启检查更新后，可选择相同包名、构建号和架构的旧版。回滚前请备份设置。',
        'Enable update checks to select older versions with the same package name, build number and architecture. Back up settings before rolling back.',
      ),
      leading: const Icon(Icons.history),
      onTap: (context, refresh) async {
        await TvUpdate.instance.check(startup: false, historyContext: context);
        if (context.mounted) refresh();
      },
    ),
  if (isTelevision || Platform.isAndroid)
    NormalModel(
      title: trUi('更新包下载源', 'Update download source'),
      leading: const Icon(Icons.cloud_download_outlined),
      getSubtitle: () => trUi(
        '${TvUpdateSource.selected.label} · 只下载当前应用架构的安装包。下载后校验 SHA-256 和签名，校验失败禁止安装。连续失败 3 次会提示切换下载源。',
        '${settingLabel(TvUpdateSource.selected.label)} · Downloads only packages for this app architecture. Installation requires SHA-256 and signature verification. After three consecutive failures, you will be prompted to switch sources.',
      ),
      onTap: _selectUpdateSource,
    ),
  if (isTelevision || Platform.isAndroid)
    SwitchModel(
      title: trUi('下载源自动回退', 'Automatic source fallback'),
      subtitle: trUi(
        '开启后，代理查询失败会直连 GitHub。下载失败或哈希不符时，按自定义源（如有）、GitHub 官方、所选镜像、其余镜像的顺序换源。关闭后只用所选下载源。无论开关状态，版本接口受限时都会尝试 GitHub 公开发布页。',
        'If a proxy lookup fails, try GitHub directly. If a download fails or its hash differs, try the custom source (if set), GitHub, the selected mirror and then other mirrors. When off, use only the selected source. In either mode, try the public GitHub releases page if API requests are limited.',
      ),
      leading: const Icon(Icons.alt_route),
      setKey: SettingBoxKey.tvUpdateFallback,
      defaultVal: true,
      onChanged: (_) {
        if (Pref.autoUpdate && TvUpdate.instance.progress.value != 100) {
          TvUpdate.instance.disable();
          Update.checkUpdate(false);
        }
      },
    ),
  if (isTelevision || Platform.isAndroid)
    NormalModel(
      title: trUi('更新网络代理', 'Update proxy'),
      leading: const Icon(Icons.router_outlined),
      getSubtitle: () => trUi(
        '${TvUpdateProxy.saved.isEmpty ? "关闭" : TvUpdateProxy.saved} · 仅 GitHub 官方查询和下载使用代理，镜像及自定义源直连。支持 HTTP、HTTPS、SOCKS5，直接填 IP:端口默认使用 HTTP。',
        '${TvUpdateProxy.saved.isEmpty ? "Off" : TvUpdateProxy.saved} · Only GitHub requests and downloads use the proxy. Mirrors and custom sources connect directly. Supports HTTP, HTTPS and SOCKS5. IP:port defaults to HTTP.',
      ),
      onTap: (context, refresh) async {
        final address = await _editUpdateAddress(context, proxy: true);
        if (!context.mounted ||
            address == null ||
            address == TvUpdateProxy.saved) {
          return;
        }
        await _saveUpdateSettings(context, refresh, {
          SettingBoxKey.tvUpdateProxy: address,
        });
      },
    ),
  if (isTelevision || Platform.isAndroid)
    NormalModel(
      title: trUi('GitHub 令牌', 'GitHub token'),
      subtitle: trUi(
        '可选，仅用于向 GitHub 查询版本。令牌在本机加密保存，镜像下载时不会发送。可在此更换或清除。',
        'Optional. Used only for GitHub version checks. The token is encrypted on this device and excluded from mirror downloads. Replace or clear it here.',
      ),
      leading: const Icon(Icons.key_outlined),
      onTap: _editUpdateToken,
    ),
];

Future<void> _editUpdateToken(
  BuildContext context,
  VoidCallback refresh,
) async {
  var token = '';
  final value = await TvSettingPage.edit<String>(
    context,
    title: trUi('GitHub 令牌', 'GitHub token'),
    readValue: () => token,
    clearValue: '',
    fields: TextFormField(
      autofocus: true,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
      decoration: InputDecoration(
        hintText: trUi('输入新令牌', 'Enter a new token'),
      ),
      onChanged: (text) => token = text,
      validator: (text) => text == null || text.isEmpty
          ? trUi('请输入令牌', 'Enter a token')
          : null,
    ),
  );
  if (value == null) return;
  try {
    await TvUpdate.saveToken(value);
    SmartDialog.showToast(
      value.isEmpty
          ? trUi('已清除令牌', 'Token cleared')
          : trUi('已加密保存令牌', 'Token encrypted and saved'),
    );
  } on PlatformException {
    SmartDialog.showToast(
      trUi(
        '无法访问设备密钥库，令牌设置失败',
        'Cannot access the device keystore. Token was not saved.',
      ),
    );
    return;
  }
  if (Pref.autoUpdate && TvUpdate.instance.progress.value == null) {
    await Update.checkUpdate(false);
  }
}

Future<void> _selectUpdateSource(
  BuildContext context,
  VoidCallback refresh,
) async {
  final current = TvUpdateSource.selected;
  final source = await TvSettingPage.choose<TvUpdateSource>(
    context,
    title: trUi('更新包下载源', 'Update download source'),
    current: current,
    options: [
      for (final item in TvUpdateSource.values) (item, settingLabel(item.label)),
    ],
  );
  if (source == null || !context.mounted) return;
  final changes = <String, dynamic>{
    SettingBoxKey.tvUpdateSource: source.name,
  };
  if (source == TvUpdateSource.custom) {
    final address = await _editUpdateAddress(context, proxy: false);
    if (address == null) return;
    if (source == current && address == TvUpdateSource.mirrorAddress) return;
    changes[SettingBoxKey.tvUpdateMirror] = address;
    if (address.isEmpty) {
      changes[SettingBoxKey.tvUpdateSource] = TvUpdateSource.direct.name;
    }
  } else if (source == current) {
    return;
  }
  if (context.mounted) await _saveUpdateSettings(context, refresh, changes);
}

Future<String?> _editUpdateAddress(
  BuildContext context, {
  required bool proxy,
}) {
  var address = proxy ? TvUpdateProxy.saved : TvUpdateSource.mirrorAddress;
  return TvSettingPage.edit<String>(
    context,
    title: proxy
        ? trUi('更新网络代理', 'Update proxy')
        : trUi('自定义下载源', 'Custom download source'),
    readValue: () => address,
    fields: TextFormField(
      initialValue: address,
      autofocus: true,
      keyboardType: TextInputType.url,
      decoration: InputDecoration(
        hintText: proxy ? '192.168.1.2:7890' : 'https://mirror.example.com',
        helperText: proxy
            ? trUi(
                '例如 socks5://192.168.1.2:1080 或 https://proxy.example.com:443。留空关闭。',
                'Example: socks5://192.168.1.2:1080 or https://proxy.example.com:443. Leave blank to disable.',
              )
            : trUi(
                '填写 HTTP 或 HTTPS 镜像前缀，自动拼接完整 GitHub 下载链接。留空清除并恢复官方源。',
                'Enter an HTTP or HTTPS mirror prefix. The full GitHub download URL is appended automatically. Leave blank to restore GitHub as the source.',
              ),
        helperMaxLines: 5,
        errorMaxLines: 4,
      ),
      onChanged: (value) => address = value.trim(),
      validator: (_) {
        if (address.isEmpty) return null;
        if (proxy) {
          return TvUpdateProxy.parse(address) != null
              ? null
              : trUi(
                  '请检查代理协议、地址和端口',
                  'Check the proxy protocol, address and port',
                );
        }
        return TvUpdateSource.validAddress(address)
            ? null
            : trUi(
                '请输入有效的 HTTP 或 HTTPS 地址，去掉账号、参数和片段',
                'Enter a valid HTTP or HTTPS URL without credentials, query parameters or fragments',
              );
      },
    ),
  );
}

Future<void> _saveUpdateSettings(
  BuildContext context,
  VoidCallback refresh,
  Map<String, dynamic> changes,
) async {
  changes[SettingBoxKey.tvUpdateFailures] = 0;
  await GStorage.setting.putAll(changes);
  if (context.mounted) refresh();
  if (Pref.autoUpdate && TvUpdate.instance.progress.value != 100) {
    TvUpdate.instance.disable();
    await Update.checkUpdate(false);
  }
}

void _showDownPathDialog(BuildContext context, VoidCallback setState) {
  showDialog(
    context: context,
    builder: (context) => SimpleDialog(
      clipBehavior: Clip.hardEdge,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        DialogOption(
          onPressed: () {
            Get.back();
            PathUtils.openDir(downloadPath);
          },
          child: Text(trUi('打开', 'Open')),
        ),
        DialogOption(
          onPressed: () {
            Get.back();
            Utils.copyText(downloadPath);
          },
          child: Text(trUi('复制', 'Copy'), style: const TextStyle(fontSize: 14)),
        ),
        DialogOption(
          onPressed: () {
            Get.back();
            final defPath = defDownloadPath;
            if (downloadPath == defPath) return;
            downloadPath = defPath;
            setState();
            Get.find<DownloadService>().initDownloadList();
            GStorage.setting.delete(SettingBoxKey.downloadPath);
          },
          child: Text(
            trUi('重置', 'Reset'),
            style: const TextStyle(fontSize: 14),
          ),
        ),
        DialogOption(
          onPressed: () async {
            Get.back();
            final uri = await FilePicker.pickDirectory(
              initialDirectory: Directory(downloadPath).existsSync()
                  ? downloadPath
                  : null,
            );
            if (uri == null) return;
            final path = uri.toFilePath();
            if (path == downloadPath) return;
            downloadPath = path;
            setState();
            Get.find<DownloadService>().initDownloadList();
            GStorage.setting.put(SettingBoxKey.downloadPath, path);
          },
          child: Text(
            trUi('设置新路径', 'Set new path'),
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    ),
  );
}

Future<void> _showTouchSlopDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  String initialValue = Pref.touchSlopH.toString();
  if (isTelevision) {
    final value = await TvSettingPage.number<double>(
      context,
      title: trUi('横向滑动阈值', 'Horizontal swipe threshold'),
      initialValue: initialValue,
      decimal: true,
      parse: double.tryParse,
    );
    if (value == null) return;
    try {
      await GStorage.setting.put(SettingBoxKey.touchSlopH, value);
      touchSlopH = value;
      setState();
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
    return;
  }
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(trUi('横向滑动阈值', 'Horizontal swipe threshold')),
      content: TextFormField(
        autofocus: true,
        initialValue: initialValue,
        keyboardType: const .numberWithOptions(decimal: true),
        onChanged: (value) => initialValue = value,
        inputFormatters: FilteringText.decimal,
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = double.parse(initialValue);
              Get.back();
              touchSlopH = val;
              await GStorage.setting.put(SettingBoxKey.touchSlopH, val);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}

Future<double?> _editSlider(
  BuildContext context, {
  required String title,
  required double min,
  required double max,
  required int divisions,
  required double initialValue,
  int precise = 0,
  String suffix = '',
}) {
  if (!isTelevision) {
    return showDialog<double>(
      context: context,
      builder: (_) => SliderDialog(
        title: Text(title),
        min: min,
        max: max,
        divisions: divisions,
        value: initialValue,
        precise: precise,
        suffix: suffix,
      ),
    );
  }
  var value = initialValue;
  return TvSettingPage.edit<double>(
    context,
    title: title,
    readValue: () => value,
    fields: StatefulBuilder(
      builder: (context, rebuild) => Column(
        children: [
          Text('${value.toStringAsFixed(precise)}$suffix'),
          Slider(
            autofocus: true,
            min: min,
            max: max,
            divisions: divisions,
            value: value,
            onChanged: (next) => rebuild(() {
              value = next.toPrecision(precise);
            }),
          ),
        ],
      ),
    ),
  );
}

Future<void> _showRefreshDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await _editSlider(
    context,
    title: trUi('刷新指示器高度', 'Refresh indicator height'),
    min: 10.0,
    max: 100.0,
    divisions: 9,
    initialValue: Pref.refreshDisplacement,
    precise: 1,
  );
  if (res != null) {
    displacement = res;
    await GStorage.setting.put(SettingBoxKey.refreshDisplacement, res);
    if (WidgetsBinding.instance.rootElement case final context?) {
      context.visitChildElements(_visitor);
    }
    setState();
  }
}

void _visitor(Element context) {
  if (!context.mounted) return;
  if (context.widget is RefreshIndicator) {
    context.markNeedsBuild();
  } else {
    context.visitChildren(_visitor);
  }
}

Future<void> _showFavDialog(BuildContext context) async {
  if (Accounts.main.isLogin) {
    final res = await FavHttp.allFavFolders(Accounts.main.mid);
    if (res case Success(:final response)) {
      final list = response.list;
      if (list == null || list.isEmpty) {
        return;
      }
      final quickFavId = Pref.quickFavId;
      if (!context.mounted) return;
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          clipBehavior: Clip.hardEdge,
          title: Text(trUi('选择默认收藏夹', 'Choose default favorites folder')),
          contentPadding: const EdgeInsets.only(top: 5, bottom: 18),
          content: SingleChildScrollView(
            child: AppRadioGroup(
              onChanged: (value) {
                Get.back();
                GStorage.setting.put(SettingBoxKey.quickFavId, value);
                SmartDialog.showToast(trUi('设置成功', 'Settings saved'));
              },
              groupValue: quickFavId,
              child: Column(
                children: list
                    .map(
                      (item) => RadioListTile(
                        toggleable: true,
                        dense: true,
                        title: Text(item.title),
                        value: item.id,
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
      );
    } else {
      res.toast();
    }
  }
}

Future<void> _showReplyCountDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await _editSlider(
    context,
    title: trUi('连接重试次数', 'Connection retries'),
    min: 0,
    max: 8,
    divisions: 8,
    initialValue: Pref.retryCount.toDouble(),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryCount, res.toInt());
    setState();
    SmartDialog.showToast(trUi('重启生效', 'Restart to apply changes'));
  }
}

Future<void> _showReplyDelayDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await _editSlider(
    context,
    title: trUi('连接重试间隔', 'Retry interval'),
    min: 0,
    max: 1000,
    divisions: 10,
    initialValue: Pref.retryDelay.toDouble(),
    suffix: 'ms',
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryDelay, res.toInt());
    setState();
    SmartDialog.showToast(trUi('重启生效', 'Restart to apply changes'));
  }
}

Future<void> _showProxyDialog(BuildContext context) async {
  String systemProxyHost = Pref.systemProxyHost;
  String systemProxyPort = Pref.systemProxyPort;

  if (isTelevision) {
    final saved = await TvSettingPage.edit<bool>(
      context,
      title: trUi('设置代理', 'Set proxy'),
      readValue: () => true,
      fields: Column(
        children: [
          TextFormField(
            autofocus: true,
            initialValue: systemProxyHost,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: trUi(
                '请输入Host，使用 . 分割',
                'Enter a host with dots between segments',
              ),
            ),
            onChanged: (value) => systemProxyHost = value,
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: systemProxyPort,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: trUi('请输入Port', 'Enter port'),
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (value) => systemProxyPort = value,
          ),
        ],
      ),
    );
    if (saved == true) {
      await GStorage.setting.putAll({
        SettingBoxKey.systemProxyHost: systemProxyHost,
        SettingBoxKey.systemProxyPort: systemProxyPort,
      });
    }
    return;
  }

  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(trUi('设置代理', 'Set proxy')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          TextFormField(
            initialValue: systemProxyHost,
            decoration: InputDecoration(
              isDense: true,
              labelText: trUi(
                '请输入Host，使用 . 分割',
                'Enter a host with dots between segments',
              ),
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(6)),
              ),
            ),
            onChanged: (e) => systemProxyHost = e,
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: systemProxyPort,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              isDense: true,
              labelText: trUi('请输入Port', 'Enter port'),
              border: const OutlineInputBorder(
                borderRadius: .all(.circular(6)),
              ),
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (e) => systemProxyPort = e,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(
              SettingBoxKey.systemProxyHost,
              systemProxyHost,
            );
            GStorage.setting.put(
              SettingBoxKey.systemProxyPort,
              systemProxyPort,
            );
          },
          child: Text(trUi('确认', 'Confirm')),
        ),
      ],
    ),
  );
}

Future<void> _showCacheDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  if (isTelevision) {
    final value = await TvSettingPage.number<num>(
      context,
      title: trUi('最大缓存大小', 'Maximum cache size'),
      maxLength: 6,
      decimal: true,
      parse: num.tryParse,
      suffix: 'MB',
    );
    if (value == null) return;
    try {
      await GStorage.setting.put(
        SettingBoxKey.maxCacheSize,
        value * 1024 * 1024,
      );
      setState();
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
    return;
  }
  String valueStr = '';
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(trUi('最大缓存大小', 'Maximum cache size')),
      content: TextField(
        maxLength: 6,
        autofocus: true,
        onChanged: (value) => valueStr = value,
        keyboardType: TextInputType.number,
        inputFormatters: FilteringText.decimal,
        decoration: const InputDecoration(suffixText: 'MB'),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            trUi('取消', 'Cancel'),
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = num.parse(valueStr);
              Get.back();
              await GStorage.setting.put(
                SettingBoxKey.maxCacheSize,
                val * 1024 * 1024,
              );
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: Text(trUi('确定', 'OK')),
        ),
      ],
    ),
  );
}
