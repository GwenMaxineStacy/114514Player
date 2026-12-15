import 'dart:io' show Platform, Directory;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart'
    show RefreshIndicator, displacement, refreshDragExtent;
import 'package:PiliPlus/common/widgets/radio_widget.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop, touchSlopH;
import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart'
    show ImageGridView, ImageModel;
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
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
      title: '退出时最小化',
      leading: const Icon(Icons.exit_to_app),
      setKey: SettingBoxKey.minimizeOnExit,
      defaultVal: true,
      onChanged: (value) => WindowController.instance.minimizeOnExit = value,
    ),
    NormalModel(
      title: '缓存路径',
      getSubtitle: () => downloadPath,
      leading: const Icon(Icons.storage),
      onTap: _showDownPathDialog,
    ),
  ] else if (Platform.isAndroid)
    SwitchModel(
      title: '允许三方APP访问私有存储',
      subtitle: '允许三方APP（例如MT管理器）通过访问外部存储的方式访问私有存储下的文件',
      leading: const Icon(Icons.storage),
      setKey: SettingBoxKey.enableDocProvider,
      defaultVal: Pref.enableDocProvider,
      onChanged: AndroidHelper.updateDocProvider,
    ),
  SplitModel(
    normalModel: const NormalModel.split(
      title: '空降助手',
      subtitle: '点击配置',
      leading: Icon(CustomIcons.shield_play_arrow),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSponsorBlock,
      onTap: (context) => Get.toNamed('/sponsorBlock'),
    ),
  ),
  PopupModel<SkipType>(
    title: '番剧片头/片尾跳过类型',
    leading: const Icon(MdiIcons.debugStepOver),
    value: () => Pref.pgcSkipType,
    items: SkipType.values,
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.pgcSkipType, value.index)
        .whenComplete(setState),
  ),
  const SwitchModel(
    title: '禁用 SSL 证书验证',
    subtitle: '谨慎开启，禁用容易受到中间人攻击',
    leading: Icon(Icons.security),
    needReboot: true,
    setKey: SettingBoxKey.badCertificateCallback,
  ),
  const SwitchModel(
    title: '使用外部浏览器打开链接',
    leading: Icon(Icons.open_in_browser),
    setKey: SettingBoxKey.openInBrowser,
    defaultVal: false,
  ),
  if (Pref.showMobileFeatures) ...[
    NormalModel(
      title: '横向滑动阈值',
      getSubtitle: () => '当前:「${Pref.touchSlopH}」，系统默认值: $deviceTouchSlop',
      onTap: _showTouchSlopDialog,
      leading: const Icon(Icons.pan_tool_alt_outlined),
    ),
    NormalModel(
      title: '刷新指示器高度',
      leading: const Icon(Icons.height),
      getSubtitle: () =>
          '当前指示器高度: ${Pref.refreshDisplacement}, 刷新滑动距离: $refreshDragExtent',
      onTap: _showRefreshDialog,
    ),
  ],
  const SwitchModel(
    title: '显示热门推荐',
    subtitle: '热门页面显示每周必看等推荐内容入口',
    leading: Icon(Icons.local_fire_department_outlined),
    setKey: SettingBoxKey.showHotRcmd,
    defaultVal: false,
    needReboot: true,
  ),
  const SwitchModel(
    title: '搜索建议',
    leading: Icon(Icons.search),
    setKey: SettingBoxKey.searchSuggestion,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '记录搜索历史',
    leading: Icon(Icons.history),
    setKey: SettingBoxKey.recordSearchHistory,
    defaultVal: true,
  ),
  SwitchModel(
    title: '预览 Live Photo',
    subtitle: '开启则以视频形式预览 Live Photo，否则预览静态图片',
    leading: const Icon(Icons.image_outlined),
    setKey: SettingBoxKey.enableLivePhoto,
    defaultVal: true,
    onChanged: (value) => ImageModel.enableLivePhoto = value,
  ),
  if (Pref.showMobileFeatures)
    SwitchModel(
      title: '侧滑关闭二级页面',
      leading: const Icon(CustomIcons.touch_app_rotate_270),
      setKey: SettingBoxKey.slideDismissReplyPage,
      defaultVal: Platform.isIOS,
      onChanged: (value) => CommonSlideMixin.slideDismissReplyPage = value,
    ),
  const SwitchModel(
    title: '展示追番时间表',
    leading: Icon(MdiIcons.chartTimelineVariantShimmer),
    setKey: SettingBoxKey.showPgcTimeline,
    defaultVal: true,
    needReboot: true,
  ),
  SwitchModel(
    title: '静默下载图片',
    subtitle: '不显示下载 Loading 弹窗',
    leading: const Icon(Icons.download_for_offline_outlined),
    setKey: SettingBoxKey.silentDownImg,
    defaultVal: false,
    onChanged: (value) => ImageUtils.silentDownImg = value,
  ),
  if (Pref.showMobileFeatures) ...[
    SwitchModel(
      title: '长按/右键显示图片菜单',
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
      title: '震动反馈',
      subtitle: '请确定手机设置中已开启震动反馈',
    ),
  ],
  const SwitchModel(
    title: '大家都在搜',
    subtitle: '是否展示「大家都在搜」',
    leading: Icon(Icons.data_thresholding_outlined),
    setKey: SettingBoxKey.enableHotKey,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '搜索发现',
    subtitle: '是否展示「搜索发现」',
    leading: Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableSearchRcmd,
    defaultVal: true,
  ),
  SwitchModel(
    title: '搜索默认词',
    subtitle: '是否展示搜索框默认词',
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
  const SwitchModel(
    title: '快速收藏',
    subtitle: '点击设置默认收藏夹\n点按收藏至默认，长按选择文件夹',
    leading: Icon(Icons.bookmark_add_outlined),
    setKey: SettingBoxKey.enableQuickFav,
    onTap: _showFavDialog,
    defaultVal: false,
  ),
  const SwitchModel(
    title: '启用AI总结',
    subtitle: '视频详情页开启AI总结',
    leading: Icon(Icons.engineering_outlined),
    setKey: SettingBoxKey.enableAi,
    defaultVal: false,
  ),
  const SwitchModel(
    title: '消息页禁用"收到的赞"功能',
    subtitle: '禁止打开入口，降低网络社交依赖',
    leading: Icon(Icons.beach_access_outlined),
    setKey: SettingBoxKey.disableLikeMsg,
    defaultVal: false,
  ),
  const SwitchModel(
    title: '启用HTTP/2',
    leading: Icon(Icons.swap_horizontal_circle_outlined),
    setKey: SettingBoxKey.enableHttp2,
    defaultVal: false,
    needReboot: true,
  ),
  const NormalModel(
    title: '连接重试次数',
    subtitle: '为0时禁用',
    leading: Icon(Icons.repeat),
    onTap: _showReplyCountDialog,
  ),
  const NormalModel(
    title: '连接重试间隔',
    subtitle: '实际间隔 = 间隔 * 第x次重试',
    leading: Icon(Icons.more_time_outlined),
    onTap: _showReplyDelayDialog,
  ),
  const SplitModel(
    normalModel: NormalModel.split(
      title: '设置代理',
      subtitle: '设置代理 host:port',
      leading: Icon(Icons.airplane_ticket_outlined),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSystemProxy,
      onTap: _showProxyDialog,
    ),
  ),
  NormalModel(
    title: '最大缓存大小',
    getSubtitle: () => '当前最大缓存大小: 「${Pref.maxCacheSize.formatSize}」',
    leading: const Icon(Icons.delete_outlined),
    onTap: _showCacheDialog,
  ),
  SwitchModel(
    title: '检查更新',
    subtitle: isTelevision
        ? '识别到应用商店安装时默认关闭，侧载或来源未知时默认开启。系统记录可能缺失或随更新改变，手动选择优先。开启后启动时自动检查并下载新版，首页左下角显示进度。下载完成可按确定安装，或下次启动时打开安装界面。关闭后停止下载和安装提示。'
        : '每次启动时检查是否需要更新',
    leading: const Icon(Icons.system_update_alt),
    setKey: SettingBoxKey.autoUpdate,
    defaultVal: autoUpdateDefault,
    onChanged: (val) {
      if (val) {
        Update.checkUpdate(false);
      } else if (isTelevision) {
        TvUpdate.instance.disable();
      }
    },
  ),
  if (isTelevision && Platform.isAndroid && DeviceUtils.sdkInt >= 28)
    NormalModel(
      title: '历史版本',
      subtitle: '开启检查更新后，可选择相同包名、构建号和架构的旧版。回滚前请备份设置。',
      leading: const Icon(Icons.history),
      onTap: (context, refresh) async {
        await TvUpdate.instance.check(startup: false, historyContext: context);
        if (context.mounted) refresh();
      },
    ),
  if (isTelevision)
    NormalModel(
      title: '更新包下载源',
      leading: const Icon(Icons.cloud_download_outlined),
      getSubtitle: () =>
          '${TvUpdateSource.selected.label} · 只下载当前应用架构的安装包。下载后校验 SHA-256 和签名，校验失败禁止安装。连续失败 3 次会提示切换下载源。',
      onTap: _selectUpdateSource,
    ),
  if (isTelevision)
    SwitchModel(
      title: '下载源自动回退',
      subtitle:
          '开启后，代理查询失败会直连 GitHub。下载失败或哈希不符时，按自定义源（如有）、GitHub 官方、所选镜像、其余镜像的顺序换源。关闭后只用所选下载源。无论开关状态，版本接口受限时都会尝试 GitHub 公开发布页。',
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
  if (isTelevision)
    NormalModel(
      title: '更新网络代理',
      leading: const Icon(Icons.router_outlined),
      getSubtitle: () =>
          '${TvUpdateProxy.saved.isEmpty ? "关闭" : TvUpdateProxy.saved} · 仅 GitHub 官方查询和下载使用代理，镜像及自定义源直连。支持 HTTP、HTTPS、SOCKS5，直接填 IP:端口默认使用 HTTP。',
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
  if (isTelevision)
    const NormalModel(
      title: 'GitHub 令牌',
      subtitle: '可选，仅用于向 GitHub 查询版本。令牌在本机加密保存，镜像下载时不会发送。可在此更换或清除。',
      leading: Icon(Icons.key_outlined),
      onTap: _editUpdateToken,
    ),
];

Future<void> _editUpdateToken(
  BuildContext context,
  VoidCallback refresh,
) async {
  var token = '';
  final value = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('GitHub 令牌'),
      content: TextField(
        autofocus: true,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
        decoration: const InputDecoration(hintText: '输入新令牌'),
        onChanged: (text) => token = text,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, ''),
          child: const Text('清除'),
        ),
        TextButton(
          onPressed: () {
            if (token.isEmpty) {
              SmartDialog.showToast('请输入令牌');
              return;
            }
            Navigator.pop(dialog, token);
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
  if (value == null) return;
  try {
    await TvUpdate.saveToken(value);
    SmartDialog.showToast(value.isEmpty ? '已清除令牌' : '已加密保存令牌');
  } on PlatformException {
    SmartDialog.showToast('无法访问设备密钥库，令牌设置失败');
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
  final source = await showDialog<TvUpdateSource>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('更新包下载源'),
      children: [
        for (final item in TvUpdateSource.values)
          ListTile(
            autofocus: item == current,
            title: Text(item.label),
            trailing: item == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(dialog, item),
          ),
      ],
    ),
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
}) async {
  final form = GlobalKey<FormState>();
  var address = proxy ? TvUpdateProxy.saved : TvUpdateSource.mirrorAddress;
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(proxy ? '更新网络代理' : '自定义下载源'),
      content: Form(
        key: form,
        child: TextFormField(
          initialValue: address,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: proxy ? '192.168.1.2:7890' : 'https://mirror.example.com',
            helperText: proxy
                ? '例如 socks5://192.168.1.2:1080 或 https://proxy.example.com:443。留空关闭。'
                : '填写 HTTP 或 HTTPS 镜像前缀，自动拼接完整 GitHub 下载链接。留空清除并恢复官方源。',
            helperMaxLines: 3,
          ),
          onChanged: (value) => address = value.trim(),
          validator: (_) => proxy
              ? (address.isEmpty || TvUpdateProxy.parse(address) != null
                    ? null
                    : '请检查代理协议、地址和端口')
              : address.isEmpty || TvUpdateSource.validAddress(address)
              ? null
              : '请输入有效的 HTTP 或 HTTPS 地址，去掉账号、参数和片段',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(dialog, true);
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
  return saved == true ? address : null;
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
          child: const Text('打开'),
        ),
        DialogOption(
          onPressed: () {
            Get.back();
            Utils.copyText(downloadPath);
          },
          child: const Text('复制', style: TextStyle(fontSize: 14)),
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
          child: const Text('重置', style: TextStyle(fontSize: 14)),
        ),
        DialogOption(
          onPressed: () async {
            Get.back();
            final path = await FilePicker.getDirectoryPath(
              initialDirectory: Directory(downloadPath).existsSync()
                  ? downloadPath
                  : null,
            );
            if (path == null || path == downloadPath) return;
            downloadPath = path;
            setState();
            Get.find<DownloadService>().initDownloadList();
            GStorage.setting.put(SettingBoxKey.downloadPath, path);
          },
          child: const Text('设置新路径', style: TextStyle(fontSize: 14)),
        ),
      ],
    ),
  );
}

void _showTouchSlopDialog(BuildContext context, VoidCallback setState) {
  String initialValue = Pref.touchSlopH.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('横向滑动阈值'),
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
            '取消',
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
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<void> _showRefreshDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('刷新指示器高度'),
      min: 10.0,
      max: 100.0,
      divisions: 9,
      value: Pref.refreshDisplacement,
    ),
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
          title: const Text('选择默认收藏夹'),
          contentPadding: const EdgeInsets.only(top: 5, bottom: 18),
          content: SingleChildScrollView(
            child: AppRadioGroup(
              onChanged: (value) {
                Get.back();
                GStorage.setting.put(SettingBoxKey.quickFavId, value);
                SmartDialog.showToast('设置成功');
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
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('连接重试次数'),
      min: 0,
      max: 8,
      divisions: 8,
      precise: 0,
      value: Pref.retryCount.toDouble(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryCount, res.toInt());
    setState();
    SmartDialog.showToast('重启生效');
  }
}

Future<void> _showReplyDelayDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('连接重试间隔'),
      min: 0,
      max: 1000,
      divisions: 10,
      precise: 0,
      value: Pref.retryDelay.toDouble(),
      suffix: 'ms',
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryDelay, res.toInt());
    setState();
    SmartDialog.showToast('重启生效');
  }
}

void _showProxyDialog(BuildContext context) {
  String systemProxyHost = Pref.systemProxyHost;
  String systemProxyPort = Pref.systemProxyPort;

  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('设置代理'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          TextFormField(
            initialValue: systemProxyHost,
            decoration: const InputDecoration(
              isDense: true,
              labelText: '请输入Host，使用 . 分割',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(6)),
              ),
            ),
            onChanged: (e) => systemProxyHost = e,
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: systemProxyPort,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              isDense: true,
              labelText: '请输入Port',
              border: OutlineInputBorder(borderRadius: .all(.circular(6))),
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
            '取消',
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
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

void _showCacheDialog(BuildContext context, VoidCallback setState) {
  String valueStr = '';
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('最大缓存大小'),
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
            '取消',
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
          child: const Text('确定'),
        ),
      ],
    ),
  );
}
