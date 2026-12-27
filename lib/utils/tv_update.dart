import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart' show tvBuild;
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:socks5_proxy/socks_client.dart';

enum TvUpdateSource {
  direct('GitHub 直连'),
  fast('ghfast.top'),
  proxy('gh-proxy.com'),
  mirror('gh-proxy.org'),
  net('ghproxy.net'),
  custom('自定义');

  const TvUpdateSource(this._label);
  final String _label;
  String get label => switch (this) {
    direct => trUi(_label, 'GitHub direct'),
    custom => trUi(_label, 'Custom'),
    _ => _label,
  };

  static TvUpdateSource get selected {
    final saved = GStorage.setting.get(SettingBoxKey.tvUpdateSource);
    return values.firstWhere(
      (source) => source.name == saved,
      orElse: () => direct,
    );
  }

  static String get mirrorAddress =>
      GStorage.setting.get(SettingBoxKey.tvUpdateMirror, defaultValue: '');

  static bool get fallback =>
      GStorage.setting.get(SettingBoxKey.tvUpdateFallback, defaultValue: true);

  List<String> urls(
    String url, {
    required bool automatic,
    required String address,
  }) {
    if (!automatic) return [downloadUrl(url, address: address)];
    return {
      if (validAddress(address)) custom.downloadUrl(url, address: address),
      url,
      if (this != custom) downloadUrl(url),
      for (final source in values)
        if (source != custom && source != direct) source.downloadUrl(url),
    }.toList();
  }

  static bool validAddress(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        !address.contains(RegExp(r'[\s\\]'));
  }

  String downloadUrl(String url, {String? address}) {
    if (this == direct) return url;
    final prefix = this == custom ? address ?? mirrorAddress : 'https://$label';
    if (!validAddress(prefix)) throw const FormatException('Invalid mirror');
    return '${prefix.replaceFirst(RegExp(r'/+$'), '')}/$url';
  }
}

class TvUpdateProxy {
  static bool official(String url) {
    const releases = '${Constants.sourceCodeUrl}/releases';
    if (url == releases) return true;
    const assets = '$releases/expanded_assets/';
    if (url.startsWith(assets)) {
      return TvUpdate._stableTag.hasMatch(url.substring(assets.length));
    }
    const pages = '$releases?page=';
    if (url.startsWith(pages)) {
      return RegExp(r'^[1-9][0-9]*$').hasMatch(url.substring(pages.length));
    }
    const pagePrefix = '${Api.latestApp}?per_page=100&page=';
    if (url.startsWith(pagePrefix) &&
        RegExp(r'^[1-9][0-9]*$').hasMatch(url.substring(pagePrefix.length))) {
      return true;
    }
    if (url == '$releases/latest' || url == '${Api.latestApp}/latest') {
      return true;
    }
    const prefix = '$releases/download/';
    if (!url.startsWith(prefix)) return false;
    final parts = url.substring(prefix.length).split('/');
    return parts.length == 2 &&
        TvUpdate._stableTag.hasMatch(parts.first) &&
        (parts.last == 'SHA256SUMS' ||
            parts.last == TvUpdate.assetName(parts.first, Abi.androidArm) ||
            parts.last == TvUpdate.assetName(parts.first, Abi.androidArm64));
  }

  static String get saved =>
      GStorage.setting.get(SettingBoxKey.tvUpdateProxy, defaultValue: '');

  static Uri? parse(String text) {
    final value = text.trim();
    if (value.isEmpty || value.contains(RegExp(r'[\s\\]'))) return null;
    final uri = Uri.tryParse(value.contains('://') ? value : 'http://$value');
    if (uri == null ||
        !const {'http', 'https', 'socks5'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        !RegExp(r':\d+/?$').hasMatch(value) ||
        uri.port < 1 ||
        uri.port > 65535) {
      return null;
    }
    return uri;
  }

  @visibleForTesting
  static String route(Uri proxy, Uri uri) {
    final asset =
        uri.scheme == 'https' &&
        uri.port == 443 &&
        uri.userInfo.isEmpty &&
        const {
          'release-assets.githubusercontent.com',
          'objects.githubusercontent.com',
        }.contains(uri.host);
    if (!asset && !official(uri.toString())) {
      throw const HttpException('Unexpected update redirect');
    }
    return proxy.scheme == 'socks5'
        ? 'DIRECT'
        : 'PROXY ${proxy.host}:${proxy.port}';
  }

  static Future<HttpClient> connect(Uri proxy) async {
    final client = HttpClient();
    if (proxy.scheme == 'socks5') {
      final address =
          InternetAddress.tryParse(proxy.host) ??
          (await InternetAddress.lookup(proxy.host)
                  .timeout(const Duration(seconds: 15)))
              .first;
      SocksTCPClient.assignToHttpClient(client, [
        ProxySettings(address, proxy.port),
      ]);
    } else if (proxy.scheme == 'https') {
      client.connectionFactory = (_, _, _) =>
          SecureSocket.startConnect(proxy.host, proxy.port);
    }
    // HttpClient invokes this for each redirect, including SOCKS connections.
    client.findProxy = (uri) => route(proxy, uri);
    return client;
  }
}

class TvUpdate {
  static final instance = TvUpdate();
  static const _channel = MethodChannel('piliplus/tv');
  final progress = ValueNotifier<int?>(null);
  CancelToken? _request;
  bool _installing = false;
  AppLifecycleListener? _pendingInstall;

  static Future<void> saveToken(String value) =>
      _channel.invokeMethod<void>('updateToken', value);

  String? _expected;
  bool _rollback = false;
  Map<String, Object?> get _verification => {
    'version': _expected,
    'rollback': _rollback,
  };

  static List<String> compatibleTags(
    List<dynamic> entries,
    Abi abi,
    String current, {
    required bool history,
    bool? mobile,
  }) {
    final tags = <String>{};
    for (final entry in entries) {
      if (entry case {
        'tag_name': final String tag,
        'draft': false,
        'prerelease': false,
        'assets': final List assets,
      }) {
        if (!(history ? newer(current, tag) : newer(tag, current))) continue;
        final name = assetName(tag, abi, mobile: mobile);
        final names = assets
            .whereType<Map>()
            .map((asset) => asset['name'])
            .toSet();
        if (name != null &&
            names.contains(name) &&
            names.contains('SHA256SUMS')) {
          tags.add(tag);
        }
      }
    }
    return tags.toList()..sort(
      (a, b) => newer(a, b)
          ? -1
          : newer(b, a)
          ? 1
          : 0,
    );
  }

  static Future<List<String>> _versions(
    Dio client,
    CancelToken token,
    Abi abi,
    bool history,
  ) async {
    String? secret;
    try {
      secret = await _channel.invokeMethod<String>('updateToken');
    } on PlatformException {
      SmartDialog.showToast(
        trUi(
          '无法读取令牌，已改用公开发布页',
          'Token unavailable. Using the public releases page.',
        ),
      );
    }
    final releases = <dynamic>[];
    for (var page = 1; ; page++) {
      final url = '${Api.latestApp}?per_page=100&page=$page';
      try {
        final response = await client.get<List<dynamic>>(
          url,
          options: Options(
            headers: {
              if (secret != null && secret.isNotEmpty)
                'Authorization': 'Bearer $secret',
            },
            followRedirects: false,
          ),
          cancelToken: token,
        );
        final items = response.data;
        if (items == null) throw const FormatException('Invalid releases');
        releases.addAll(items);
        if (items.length < 100) break;
      } on DioException catch (error) {
        if (error.response?.statusCode != 401 || secret == null) rethrow;
        secret = null;
        page--;
        SmartDialog.showToast(
          trUi(
            'GitHub 令牌无效，已改用公开发布页',
            'Invalid GitHub token. Using the public releases page.',
          ),
        );
      }
    }
    return compatibleTags(
      releases,
      abi,
      BuildConfig.versionName,
      history: history,
    );
  }

  // The public release pages remain accessible when the REST quota runs out.
  // Construct every URL locally and never forward API credentials to HTML.
  static Future<List<String>> _publicVersions(
    Dio client,
    CancelToken token,
    Abi abi,
    bool history,
  ) async {
    const releases = '${Constants.sourceCodeUrl}/releases';
    const path = '/${Constants.repository}/releases';
    const current = BuildConfig.versionName;
    final entries = <Map<String, Object>>[];
    final seen = <String>{};
    Future<String> read(String url) async {
      for (var attempt = 0; ; attempt++) {
        try {
          final response = await client.get<String>(
            url,
            options: Options(
              responseType: ResponseType.plain,
              followRedirects: false,
            ),
            cancelToken: token,
          );
          return response.data ?? '';
        } on DioException catch (error) {
          if (attempt > 0 ||
              token.isCancelled ||
              error.error is! HandshakeException) {
            rethrow;
          }
        }
      }
    }

    for (var page = 1; ; page++) {
      final document = html.parse(
        await read(page == 1 ? releases : '$releases?page=$page'),
      );
      final sections = document.querySelectorAll(
        'section[data-release-anchor]',
      );
      if (sections.isEmpty) throw const FormatException('Missing releases');
      var found = false;
      for (final section in sections) {
        final anchor = section.attributes['data-release-anchor']!;
        if (!seen.add(anchor)) continue;
        found = true;
        if (!anchor.startsWith('release-')) continue;
        final tag = anchor.substring('release-'.length);
        if (!(history ? newer(current, tag) : newer(tag, current))) continue;
        if (section
            .querySelectorAll('.Label')
            .any(
              (label) => const {
                'pre-release',
                'draft',
              }.contains(label.text.trim().toLowerCase()),
            )) {
          continue;
        }
        final url = '$releases/expanded_assets/$tag';
        if (section.querySelector('include-fragment[src="$url"]') == null) {
          throw const FormatException('Missing release assets');
        }
        final assets = html.parseFragment(await read(url));
        final prefix = '$path/download/$tag/';
        final links = assets.querySelectorAll('a[href]');
        if (links.isEmpty) throw const FormatException('Missing asset links');
        entries.add({
          'tag_name': tag,
          'draft': false,
          'prerelease': false,
          'assets': [
            for (final link in links)
              if (link.attributes['href']!.startsWith(prefix))
                {'name': link.attributes['href']!.substring(prefix.length)},
          ],
        });
      }
      if (!found) throw const FormatException('Repeated release page');
      if (document.querySelector(
            'a[rel="next"], a.next_page, a[href="$path?page=${page + 1}"]',
          ) ==
          null) {
        break;
      }
    }
    return compatibleTags(entries, abi, current, history: history);
  }

  @visibleForTesting
  static Future<String> latestTag(
    Dio client,
    CancelToken token,
    bool startup,
  ) async {
    try {
      final secret = await _channel.invokeMethod<String>('updateToken');
      if (secret != null && secret.isNotEmpty) {
        final response = await client.get<dynamic>(
          '${Api.latestApp}/latest',
          options: Options(
            headers: {'Authorization': 'Bearer $secret'},
            followRedirects: false,
          ),
          cancelToken: token,
        );
        if (response.data case {'tag_name': final String tag}
            when _stableTag.hasMatch(tag)) {
          return tag;
        }
      }
    } on DioException catch (error) {
      if (token.isCancelled) rethrow;
      if (!startup && error.response?.statusCode == 401) {
        SmartDialog.showToast(
          trUi(
            'GitHub 令牌无效，已改用公开发布页',
            'Invalid GitHub token. Using the public releases page.',
          ),
        );
      }
    } on PlatformException {
      if (!startup)
        SmartDialog.showToast(
          trUi(
            '无法读取令牌，已改用公开发布页',
            'Token unavailable. Using the public releases page.',
          ),
        );
    }
    const releases = '${Constants.sourceCodeUrl}/releases';
    final response = await client.head<void>(
      '$releases/latest',
      options: Options(
        followRedirects: false,
        validateStatus: (status) => status == 302,
      ),
      cancelToken: token,
    );
    final location = response.headers.value(HttpHeaders.locationHeader);
    const prefix = '$releases/tag/';
    if (location == null || !location.startsWith(prefix)) {
      throw const FormatException('Invalid release redirect');
    }
    final tag = location.substring(prefix.length);
    if (!_stableTag.hasMatch(tag)) {
      throw const FormatException('Invalid release tag');
    }
    return tag;
  }

  static Future<void> _downloadFailed(String reason) async {
    final count = GStorage.setting.get(
      SettingBoxKey.tvUpdateFailures,
      defaultValue: 0,
    ) as int;
    await GStorage.setting.put(SettingBoxKey.tvUpdateFailures, count + 1);
    SmartDialog.showToast(
      count >= 2
          ? trUi(
              '$reason，已连续失败 ${count + 1} 次，请在「其它设置」切换更新包下载源',
              '$reason. ${count + 1} attempts failed. Change the download source in Other settings.',
            )
          : trUi('$reason，请在「关于」中重试', '$reason. Retry from About.'),
    );
  }

  static final _stableTag = RegExp(r'^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})$');

  static bool newer(String tag, String current) {
    final latest = _stableTag.firstMatch(tag);
    final installed = _stableTag.firstMatch(current);
    if (latest == null || installed == null) return false;
    for (var i = 1; i <= 3; i++) {
      final result = int.parse(latest[i]!).compareTo(int.parse(installed[i]!));
      if (result != 0) return result > 0;
    }
    return false;
  }

  // APK identity follows the build, even when remote mode is enabled on a phone.
  static bool get _mobile => Platform.isAndroid && !tvBuild;

  static String? assetName(String tag, Abi abi, {bool? mobile}) {
    if (!_stableTag.hasMatch(tag)) return null;
    final arch = switch (abi) {
      Abi.androidArm => 'arm32',
      Abi.androidArm64 => 'arm64',
      _ => null,
    };
    if (arch == null) return null;
    final target = (mobile ?? _mobile) ? 'mobile' : 'tv';
    return 'io.github.gwenmaxinestacy.player114514.$target-114514-${tag.replaceFirst(RegExp('^v'), '')}-$arch.apk';
  }

  static String? digestFor(String sums, String name) {
    for (final line in sums.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length == 2 &&
          parts.last == name &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(parts.first)) {
        return parts.first;
      }
    }
    return null;
  }

  void disable() {
    _request?.cancel();
    _pendingInstall?.dispose();
    _pendingInstall = null;
    progress.value = null;
  }

  @visibleForTesting
  Future<bool> recoverDownload(File partial, File apk) async {
    if (partial.existsSync()) await partial.delete();
    return _verified(apk);
  }

  Future<bool> _verified(File apk) async {
    if (!apk.existsSync()) return false;
    if (await _channel.invokeMethod<bool>('verifyUpdate', _verification) ==
        true) {
      await GStorage.setting.delete(SettingBoxKey.tvUpdateFailures);
      return true;
    }
    await apk.delete();
    return false;
  }

  static Future<T> trySources<T>(
    List<String> urls,
    CancelToken token,
    Future<T> Function(String url) attempt,
  ) async {
    for (final url in urls) {
      if (token.isCancelled) throw token.cancelError!;
      try {
        return await attempt(url);
      } on DioException catch (error) {
        if (token.isCancelled ||
            CancelToken.isCancel(error) ||
            url == urls.last ||
            error.error is FileSystemException) {
          rethrow;
        }
      } on FormatException {
        if (url == urls.last) rethrow;
      }
    }
    throw StateError('No update source');
  }

  Future<void> check({
    required bool startup,
    BuildContext? historyContext,
  }) async {
    final history = historyContext != null;
    final abi = Abi.current();
    if (!Pref.autoUpdate) {
      if (!startup)
        SmartDialog.showToast(
          trUi('请在设置中开启「检查更新」', 'Enable Check for updates in Settings.'),
        );
      return;
    }
    if (_request != null || _installing) {
      if (!startup)
        SmartDialog.showToast(
          trUi('正在检查或下载，请稍后重试', 'Update in progress. Try again later.'),
        );
      return;
    }
    final token = _request = CancelToken();
    final direct =
        Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              headers: {
                'User-Agent': '114514Player/${BuildConfig.versionName}',
              },
            ),
          )
          ..httpClientAdapter = IOHttpClientAdapter(
            createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
          );
    Dio? proxied;
    Dio clientFor(String url) =>
        TvUpdateProxy.official(url) ? proxied ?? direct : direct;
    File? partial;
    try {
      final root = await getApplicationSupportDirectory();
      final folder = Directory('${root.path}/tv-update');
      final apk = File('${folder.path}/ready.apk');
      partial = File('${folder.path}/download.part');
      if (!history) {
        _expected = null;
        _rollback = false;
      }
      final recovered = !history && await recoverDownload(partial, apk);
      if (token.isCancelled) return;
      if (recovered) {
        progress.value = 100;
        await install();
        return;
      }
      if (!history) progress.value = null;
      const releases = '${Constants.sourceCodeUrl}/releases';
      final automatic = TvUpdateSource.fallback;
      final proxy = TvUpdateProxy.parse(TvUpdateProxy.saved);
      Future<List<String>> discover() async {
        try {
          return await _versions(proxied ?? direct, token, abi, history);
        } catch (_) {
          if (token.isCancelled) rethrow;
        }
        try {
          return await _publicVersions(proxied ?? direct, token, abi, history);
        } catch (_) {
          if (token.isCancelled || history || _mobile) rethrow;
          final latest = await latestTag(proxied ?? direct, token, startup);
          return newer(latest, BuildConfig.versionName) ? [latest] : [];
        }
      }

      List<String> tags;
      try {
        if (proxy != null) {
          final http = await TvUpdateProxy.connect(proxy);
          proxied = Dio(direct.options.copyWith())
            ..httpClientAdapter = IOHttpClientAdapter(
              createHttpClient: () => http,
            );
        }
        tags = automatic && proxied != null
            ? await _versions(proxied, token, abi, history)
            : await discover();
      } catch (_) {
        if (token.isCancelled || !automatic || proxy == null) rethrow;
        proxied?.close(force: true);
        proxied = null;
        tags = await discover();
      }
      if (token.isCancelled) return;
      if (tags.isEmpty) {
        if (!startup)
          SmartDialog.showToast(
            history
                ? trUi('暂无可回滚版本', 'No compatible older versions')
                : trUi('已是最新版本', 'Up to date'),
          );
        return;
      }
      var tag = tags.first;
      if (historyContext != null) {
        if (!historyContext.mounted) return;
        final choice = await showDialog<String>(
          context: historyContext,
          builder: (dialog) => SimpleDialog(
            title: Text(
              trUi(
                '历史版本 · 当前 ${BuildConfig.versionName}',
                'Previous versions · Current ${BuildConfig.versionName}',
              ),
            ),
            children: [
              for (final option in tags)
                ListTile(
                  autofocus: option == tags.first,
                  title: Text(option),
                  onTap: () => Navigator.pop(dialog, option),
                ),
            ],
          ),
        );
        if (choice == null || !historyContext.mounted || token.isCancelled) {
          return;
        }
        final approved = await showDialog<bool>(
          context: historyContext,
          builder: (dialog) => AlertDialog(
            title: Text(trUi('回滚到 $choice？', 'Roll back to $choice?')),
            content: Text(
              trUi(
                '仅建议在新版出现问题时回滚。旧版可能无法读取现有数据，或缺少安全修复。请先备份设置。校验通过后会关闭自动更新并打开系统安装器，之后可手动重新开启更新。',
                'Only roll back if the new version causes problems. Older versions may lack security fixes or fail to read current data. Back up settings first. After verification, automatic updates will turn off and the system installer will open. You can turn updates back on later.',
              ),
            ),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(trUi('取消', 'Cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(trUi('下载并回滚', 'Download and roll back')),
              ),
            ],
          ),
        );
        if (approved != true || token.isCancelled) return;
        tag = choice;
      }
      final name = assetName(tag, abi);
      if (name == null) throw const FormatException('Unsupported ABI');
      _pendingInstall?.dispose();
      _pendingInstall = null;
      _expected = tag.replaceFirst(RegExp('^v'), '');
      _rollback = history;
      final base = '$releases/download/$tag';
      final source = TvUpdateSource.selected;
      final address = TvUpdateSource.mirrorAddress;
      List<String> urls(String path) =>
          source.urls('$base/$path', automatic: automatic, address: address);
      progress.value = 0;
      final expected = await trySources(urls('SHA256SUMS'), token, (url) async {
        final sums = await clientFor(url).get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
          cancelToken: token,
        );
        final digest = digestFor(sums.data ?? '', name);
        if (digest == null) throw const FormatException('Missing APK checksum');
        return digest;
      });
      if (token.isCancelled) return;
      await folder.create(recursive: true);
      final download = partial;
      await trySources(urls(name), token, (url) async {
        progress.value = 0;
        await clientFor(url).download(
          url,
          download.path,
          // Only this check owns cleanup. Dio's async cancellation can
          // otherwise delete the next check's file at the same path.
          deleteOnError: false,
          cancelToken: token,
          onReceiveProgress: (received, size) {
            if (!token.isCancelled && size > 0) {
              progress.value = (received * 100 ~/ size).clamp(0, 99);
            }
          },
        );
        final hash = await sha256.bind(download.openRead()).first;
        if (hash.toString() != expected) {
          throw const FormatException('Invalid APK digest');
        }
      });
      if (token.isCancelled) return;
      await partial.rename(apk.path);
      if (!await _verified(apk)) throw const FormatException('Invalid APK');
      if (token.isCancelled) return;
      progress.value = 100;
      if (history) {
        await GStorage.setting.put(SettingBoxKey.autoUpdate, false);
        if (!token.isCancelled) await install();
      }
    } catch (error) {
      final downloading = progress.value != null && progress.value != 100;
      if (history && progress.value == 100 && !token.isCancelled) {
        SmartDialog.showToast(
          trUi(
            '获取历史版本失败，请稍后重试',
            'Could not load previous versions. Try again later.',
          ),
        );
        return;
      }
      progress.value = null;
      if (!token.isCancelled && downloading) {
        await _downloadFailed(
          error is FormatException
              ? trUi(
                  '更新包完整性或签名校验失败，已阻止安装',
                  'Installation blocked. Integrity or signature check failed.',
                )
              : trUi('更新包下载失败', 'Update download failed'),
        );
      } else if (!token.isCancelled && !startup) {
        SmartDialog.showToast(
          trUi('检查更新失败，请稍后重试', 'Update check failed. Try again later.'),
        );
      }
    } finally {
      direct.close(force: true);
      proxied?.close(force: true);
      try {
        if (partial != null && partial.existsSync()) await partial.delete();
      } on FileSystemException {
        // A subsequent check removes interrupted downloads before reuse.
      }
      _request = null;
      if (token.isCancelled && Pref.autoUpdate) check(startup: false);
    }
  }

  void _installOnResume({required bool askPermission}) {
    _pendingInstall = AppLifecycleListener(
      onResume: () => install(askPermission: askPermission),
    );
  }

  Future<void> install({bool askPermission = true}) async {
    if (_installing ||
        (!Pref.autoUpdate && !_rollback) ||
        progress.value != 100) {
      return;
    }
    _pendingInstall?.dispose();
    _pendingInstall = null;
    _installing = true;
    AppLifecycleListener? permissionReturn;
    var resumedBeforeReply = false;
    bool? opened;
    try {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        _installOnResume(askPermission: askPermission);
        return;
      }
      // Android can resume the activity before the channel delivers its reply.
      if (askPermission) {
        permissionReturn = AppLifecycleListener(
          onResume: () => resumedBeforeReply = true,
        );
      }
      opened = await _channel.invokeMethod<bool>(
        'installUpdate',
        {..._verification, 'askPermission': askPermission},
      );
    } on PlatformException catch (error) {
      if (error.code == 'invalid_apk') {
        progress.value = null;
        await _downloadFailed(
          trUi(
            '更新包校验失败，已阻止安装',
            'Installation blocked. Update verification failed.',
          ),
        );
        return;
      }
      SmartDialog.showToast(
        trUi(
          '无法启动安装，请检查应用安装权限',
          'Could not open installer. Check app installation permissions.',
        ),
      );
    } finally {
      permissionReturn?.dispose();
      _installing = false;
    }
    if (opened == false &&
        askPermission &&
        progress.value == 100 &&
        (Pref.autoUpdate || _rollback)) {
      if (resumedBeforeReply) {
        await install(askPermission: false);
      } else {
        _installOnResume(askPermission: false);
      }
    }
  }
}

class TvUpdateButton extends StatelessWidget {
  const TvUpdateButton({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TvUpdate.instance.progress,
    builder: (context, percent, _) {
      if (percent == null) return const SizedBox.shrink();
      if (percent == 100) {
        return TextButton(
          onPressed: TvUpdate.instance.install,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.system_update_alt),
              Text(trUi('安装', 'Install')),
            ],
          ),
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(
                  value: percent / 100,
                  strokeWidth: 2,
                ),
              ),
              Icon(
                Icons.arrow_downward_rounded,
                size: 18,
                semanticLabel: trUi('正在下载更新', 'Downloading update'),
              ),
            ],
          ),
          Text('$percent%'),
        ],
      );
    },
  );
}
