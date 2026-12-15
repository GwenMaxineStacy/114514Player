import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart'
    show routeObserver;
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/main.dart' show webViewEnvironment;
import 'package:PiliPlus/models/common/webview_menu_type.dart';
import 'package:PiliPlus/pages/member/widget/tv_page_columns.dart';
import 'package:PiliPlus/pages/webview/tv_webview_controls.dart';
import 'package:PiliPlus/plugin/linux_webview.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/linux_cookie_manager.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart'
    hide WebResourceResponse;

final _prefixRegex = RegExp(r'^(?!(https?://))\S+://', caseSensitive: false);

class WebviewPage extends StatefulWidget {
  const WebviewPage({
    super.key,
    this.url,
    this.oid,
    this.title,
  });

  // note
  final int? oid;
  final String? title;
  final String? url;

  @override
  State<WebviewPage> createState() => _WebviewPageState();
}

class _WebviewPageState extends State<WebviewPage> with RouteAware {
  late String _currentUrl;
  late final String userAgent;
  late final RxString _title;
  final RxDouble _progress = 1.0.obs;
  bool _inApp = false;
  bool _off = false;

  InAppWebViewController? _webViewController;
  bool get _useLinuxWebView => !isTelevision && Platform.isLinux;
  LinuxWebViewController? _linuxController;

  @override
  void initState() {
    super.initState();
    final parameters = Get.parameters;
    _currentUrl = (widget.url ?? parameters['url']!).http2https;
    _title = _currentUrl.obs;
    userAgent = switch (parameters['uaType']) {
      'pc' => BrowserUa.pc,
      'mob' => BrowserUa.mob,
      _ => BrowserUa.platform,
    };
    if (Get.arguments case final Map map) {
      _inApp = map['inApp'] ?? false;
      _off = map['off'] ?? false;
    }

    final route = Get.routing.route;
    if (Platform.isAndroid && route is GetPageRoute) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) routeObserver.unsubscribe(this);
    _linuxController = null;
    _webViewController = null;
    super.dispose();
  }

  bool _isPop = false;
  @override
  void didPop() {
    setState(() {
      _webViewController = null;
      _isPop = true;
    });
    super.didPop();
  }

  List<PopupMenuEntry<WebviewMenuItem>> _menuItems(BuildContext context) => [
    ...WebviewMenuItem.values
        .take(WebviewMenuItem.values.length - 1)
        .map(
          (item) => PopupMenuItem(
            value: item,
            child: item == WebviewMenuItem.refresh
                ? tvMenuAutofocus(Text(item.title))
                : Text(item.title),
          ),
        ),
    const PopupMenuDivider(),
    PopupMenuItem(
      value: WebviewMenuItem.goBack,
      child: Text(
        WebviewMenuItem.goBack.title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    ),
  ];

  Future<void> _openMenu() async {
    final item = await showTvPageMenu(context, _menuItems(context));
    if (mounted && !_isPop && item != null) await _handleMenuItem(item);
  }

  List<Widget> get _linuxActions => [
    _LinuxContextMenuButton(onSelected: _handleMenuItem),
  ];

  Future<void> _handleMenuItem(WebviewMenuItem item) async {
    switch (item) {
      case WebviewMenuItem.refresh:
        if (_useLinuxWebView) {
          _linuxController?.reload();
        } else {
          _webViewController?.reload();
        }
        break;
      case WebviewMenuItem.copy:
        if (_useLinuxWebView) {
          Utils.copyText(_currentUrl);
        } else {
          WebUri? uri = await _webViewController?.getUrl();
          if (uri != null) {
            Utils.copyText(uri.toString());
          }
        }
        break;
      case WebviewMenuItem.openInBrowser:
        if (_useLinuxWebView) {
          PageUtils.launchURL(_currentUrl);
        } else {
          WebUri? uri = await _webViewController?.getUrl();
          if (uri != null) {
            PageUtils.launchURL(uri.toString());
          }
        }
        break;
      case WebviewMenuItem.clearCache:
        try {
          if (_useLinuxWebView) {
            await LinuxCookieManager.clearAllWebsiteData();
            _linuxController?.reload();
            SmartDialog.showToast(
              trUi('已清理缓存并刷新', 'Cache cleared. Page reloaded.'),
              alignment: Alignment.topCenter,
            );
          } else {
            await InAppWebViewController.clearAllCache();
            await _webViewController?.clearHistory();
            SmartDialog.showToast(trUi('已清理', 'Cleared'));
          }
        } catch (e) {
          SmartDialog.showToast(e.toString());
        }
        break;
      case WebviewMenuItem.goBack:
        if (_useLinuxWebView) {
          _linuxController?.goBack();
        } else {
          if (await _webViewController?.canGoBack() == true) {
            _webViewController?.goBack();
          } else {
            Get.back();
          }
        }
        break;
      case WebviewMenuItem.resetCookie:
        if (_useLinuxWebView) {
          final currentUrl = _currentUrl;
          if (LinuxCookieManager.isBiliDomain(currentUrl)) {
            final js = LinuxCookieManager.generateCookieInjectionJs();
            if (js.isNotEmpty) {
              await _linuxController?.runJavaScript(js);
            }
          }
          _linuxController?.reload();
          SmartDialog.showToast(
            trUi('设置成功，正在刷新网页', 'Saved. Reloading page…'),
            alignment: Alignment.topCenter,
          );
        } else {
          await LoginUtils.setWebCookie();
          SmartDialog.showToast(
            trUi('设置成功，刷新或重新打开网页', 'Saved. Refresh or reopen the page.'),
          );
        }
        break;
    }
  }

  List<WebViewUserScript> _getLinuxUserScripts() {
    final shouldInjectCookie = LinuxCookieManager.isBiliDomain(_currentUrl);
    final cookieJs = shouldInjectCookie
        ? LinuxCookieManager.generateCookieInjectionJs()
        : '';

    return [
      if (cookieJs.isNotEmpty)
        WebViewUserScript(source: cookieJs, forMainFrameOnly: false),
      if (_currentUrl.startsWith('https://www.bilibili.com/h5/note-app'))
        const WebViewUserScript(
          source: """
document.addEventListener('click', function(e) {
  var finishBtn = e.target && e.target.closest ? e.target.closest('.finish-btn') : null;
  if (finishBtn) {
    window.PiliPlus.postMessage('finishButtonClicked');
    return;
  }
  var infoBar = e.target && e.target.closest ? e.target.closest('.info-bar') : null;
  if (infoBar) {
    window.PiliPlus.postMessage('infoBarClicked');
    return;
  }
}, true);
""",
          forMainFrameOnly: false,
        ),
      if (_currentUrl.startsWith('https://live.bilibili.com'))
        const WebViewUserScript(
          source: """
(function() {
  function injectStyle() {
    if (document.getElementById('pili-live-style')) return;
    var s = document.createElement('style');
    s.id = 'pili-live-style';
    s.textContent = 'div.open-app-btn.bili-btn-warp {display:none !important;} #app__display-area > div.control-panel {display:none !important;}';
    (document.head || document.documentElement).appendChild(s);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', injectStyle);
  } else {
    injectStyle();
  }
})();
""",
          forMainFrameOnly: false,
        ),
    ];
  }

  Widget _buildLinuxView(BuildContext context) {
    return Scaffold(
      appBar: widget.url != null
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  _title.value.isNotEmpty ? _title.value : _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: Size.zero,
                child: Obx(
                  () => _progress.value < 1
                      ? LinearProgressIndicator(value: _progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: _linuxActions,
            ),
      body: LinuxWebview(
        initialUrl: _currentUrl,
        userAgent: userAgent,
        userScripts: _getLinuxUserScripts(),
        onWebViewCreated: (ctr) {
          _linuxController = ctr;
        },
        onUrlChanged: (u) {
          final previousUrl = _currentUrl;
          _currentUrl = u;
          if (_title.value.isEmpty || _title.value == previousUrl) {
            _title.value = u;
          }
        },
        onTitleChanged: (t) {
          _title.value = t;
        },
        onProgress: (p) {
          _progress.value = p;
        },
        onWebMessageReceived: (msg) {
          final msgStr = msg.toString();
          if (msgStr == 'finishButtonClicked') {
            if (mounted) Get.back();
          } else if (msgStr == 'infoBarClicked') {
            final uri = Uri.tryParse(_currentUrl);
            final targetOid =
                uri?.queryParameters['oid'] ?? widget.oid?.toString();
            if (targetOid != null) {
              PiliScheme.videoPush(int.parse(targetOid), null);
            }
          }
        },
        onNavigationRequest: (request) async {
          final url = request.url;
          final uri = Uri.tryParse(url);
          if (!request.isMainFrame ||
              uri == null ||
              const {
                'http',
                'https',
                'about',
                'data',
                'blob',
              }.contains(uri.scheme)) {
            return NavigationDecision.navigate;
          }
          if (!_inApp) {
            final handled = await PiliScheme.routePush(
              uri,
              selfHandle: true,
              off: _off,
            );
            if (handled) return NavigationDecision.prevent;
          }
          if (mounted) PageUtils.launchURL(url);
          return NavigationDecision.prevent;
        },
      ),
    );
  }

  Widget _webviewBody({required Widget child}) {
    if (!isTelevision) return SafeArea(child: child);
    return TvWebviewControls(
      controller: () => _webViewController,
      header: widget.url == null ? _appBar() : null,
      body: ExcludeFocusTraversal(child: child),
    );
  }

  AppBar _appBar() => AppBar(
    primary: !isTelevision,
    title: Obx(
      () => Text(
        _title.value.isNotEmpty ? _title.value : _currentUrl,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    bottom: PreferredSize(
      preferredSize: Size.zero,
      child: Obx(
        () => _progress.value < 1
            ? LinearProgressIndicator(value: _progress.value)
            : const SizedBox.shrink(),
      ),
    ),
    actions: _isPop || isTelevision
        ? null
        : [
            PopupMenuButton<WebviewMenuItem>(
              onSelected: _handleMenuItem,
              itemBuilder: _menuItems,
            ),
          ],
  );

  @override
  Widget build(BuildContext context) {
    if (_useLinuxWebView) {
      return _buildLinuxView(context);
    }
    final page = Scaffold(
      appBar: widget.url != null || isTelevision ? null : _appBar(),
      body: _isPop
          ? null
          : _webviewBody(
              child: InAppWebView(
                webViewEnvironment: webViewEnvironment,
                initialSettings: InAppWebViewSettings(
                  clearCache: true,
                  javaScriptEnabled: true,
                  forceDark: ForceDark.AUTO,
                  useHybridComposition: true,
                  algorithmicDarkeningAllowed: true,
                  useShouldOverrideUrlLoading: true,
                  userAgent: userAgent,
                  mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
                ),
                initialUrlRequest: URLRequest(
                  url: WebUri.uri(Uri.tryParse(_currentUrl) ?? Uri()),
                ),
                onWebViewCreated: (InAppWebViewController controller) {
                  _webViewController = controller
                    ..addJavaScriptHandler(
                      handlerName: 'finishButtonClicked',
                      callback: (args) {
                        Get.back();
                      },
                    )
                    ..addJavaScriptHandler(
                      handlerName: 'infoBarClicked',
                      callback: (args) async {
                        WebUri? uri = await controller.getUrl();
                        if (uri != null) {
                          String? oid = uri.queryParameters['oid'];
                          if (oid != null) {
                            PiliScheme.videoPush(int.parse(oid), null);
                          }
                        }
                      },
                    );
                },
                onProgressChanged: (controller, progress) {
                  _progress.value = progress / 100;
                },
                onTitleChanged: (controller, title) {
                  _title.value = title ?? '';
                },
                onCloseWindow: (controller) => Get.back(),
                onLoadStop: (controller, uri) {
                  final url = uri.toString();
                  if (url.startsWith('https://www.bilibili.com/h5/note-app')) {
                    controller
                      ..evaluateJavascript(
                        source: """
document.querySelector('.finish-btn').addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('finishButtonClicked');
});
""",
                      )
                      ..evaluateJavascript(
                        source: """
document.querySelector('.info-bar').addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('infoBarClicked');
});
""",
                      );
                  } else if (url.startsWith('https://live.bilibili.com')) {
                    controller.evaluateJavascript(
                      source: '''
document.styleSheets[0].insertRule('div.open-app-btn.bili-btn-warp {display:none;}', 0);
document.styleSheets[0].insertRule('#app__display-area > div.control-panel {display:none;}', 0);
                  ''',
                    );
                  }
                  // _webViewController?.evaluateJavascript(
                  //   source: '''
                  //     document.querySelector('#internationalHeader').remove();
                  //     document.querySelector('#message-navbar').remove();
                  //   ''',
                  // );
                },
                onDownloadStartRequest: Platform.isAndroid
                    ? (controller, request) {
                        showDialog(
                          context: context,
                          builder: (context) {
                            String suggestedFilename = request.suggestedFilename
                                .toString();
                            final fileSize = request.contentLength.formatSize;
                            try {
                              suggestedFilename = Uri.decodeComponent(
                                suggestedFilename,
                              );
                            } catch (e) {
                              if (kDebugMode) debugPrint(e.toString());
                            }
                            final url = request.url.toString();
                            return AlertDialog(
                              title: Text(
                                trUi(
                                  '下载文件: $suggestedFilename ?',
                                  'Download $suggestedFilename?',
                                ),
                                style: const TextStyle(fontSize: 18),
                              ),
                              content: SelectionText(url),
                              actions: [
                                TextButton(
                                  onPressed: Get.back,
                                  child: Text(
                                    trUi('取消', 'Cancel'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Get.back();
                                    PageUtils.launchURL(url);
                                  },
                                  child: Text(
                                    trUi(
                                      '确定 ($fileSize)',
                                      'Confirm ($fileSize)',
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                        _progress.value = 1;
                      }
                    : null,
                shouldInterceptAjaxRequest: (controller, ajaxRequest) async {
                  String url = ajaxRequest.url.toString();
                  if (url.startsWith('//api.bilibili.com/x/note/add') &&
                      widget.title != null) {
                    return ajaxRequest
                      ..data = ajaxRequest.data.toString().replaceFirst(
                        '&title=--&',
                        '&title=${widget.title}&',
                      );
                  }
                  return null;
                },
                shouldInterceptRequest: (controller, request) async {
                  String url = request.url.toString();
                  if (url.startsWith(
                    'https://passport.bilibili.com/x/passport-login/web',
                  )) {
                    _progress.value = 1;
                    return WebResourceResponse();
                  }
                  return null;
                },
                shouldOverrideUrlLoading: (controller, navigationAction) async {
                  if (!_inApp) {
                    final hasMatch = await PiliScheme.routePush(
                      navigationAction.request.url?.uriValue ?? Uri(),
                      selfHandle: true,
                      off: _off,
                    );
                    // if (kDebugMode) debugPrint('webview: [$url], [$hasMatch]');
                    if (hasMatch) {
                      _progress.value = 1;
                      return .CANCEL;
                    }
                  }
                  final url = navigationAction.request.url.toString();
                  if (_prefixRegex.hasMatch(url)) {
                    if (context.mounted) {
                      final snackBar = SnackBar(
                        persist: false,
                        showCloseIcon: true,
                        content: Text(
                          trUi('当前网页将要打开外部链接，是否打开', 'Open this external link?'),
                        ),
                        action: SnackBarAction(
                          label: trUi('打开', 'Open'),
                          onPressed: () => PageUtils.launchURL(url),
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(snackBar);
                    }
                    _progress.value = 1;
                    return .CANCEL;
                  }

                  return .ALLOW;
                },
              ),
            ),
    );
    if (!isTelevision || widget.url != null || _isPop) return page;
    return TvContextMenu(openMenu: _openMenu, child: page);
  }
}

/// Opens a GTK menu above the native WebView.
class _LinuxContextMenuButton extends StatefulWidget {
  const _LinuxContextMenuButton({required this.onSelected});

  final ValueChanged<WebviewMenuItem> onSelected;

  @override
  State<_LinuxContextMenuButton> createState() =>
      _LinuxContextMenuButtonState();
}

class _LinuxContextMenuButtonState extends State<_LinuxContextMenuButton> {
  static const _channel = MethodChannel(
    'com.example.piliplus/linux_context_menu',
  );
  static int _nextRequestId = 0;
  int? _requestId;

  Future<void> _show() async {
    if (_requestId != null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    RenderObject? ancestor = box;
    while (ancestor != null && ancestor is! RenderView) {
      ancestor = ancestor.parent;
    }
    if (ancestor is! RenderView || ancestor.child == null) return;

    // Include the app's UI scaling, excluding the display's device pixel ratio.
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ancestor.child),
      Offset.zero & box.size,
    );
    final scale =
        ancestor.configuration.devicePixelRatio /
        ancestor.flutterView.devicePixelRatio;
    final entries = <WebviewMenuItem?>[
      ...WebviewMenuItem.values.take(WebviewMenuItem.values.length - 1),
      null,
      WebviewMenuItem.goBack,
    ];
    final requestId = ++_nextRequestId;
    _requestId = requestId;
    final int? index;
    try {
      index = await _channel.invokeMethod<int>('show', {
        'requestId': requestId,
        'items': entries.map((entry) => entry?.title).toList(),
        'x': rect.left * scale,
        'y': rect.top * scale,
        'width': rect.width * scale,
        'height': rect.height * scale,
      });
    } catch (error) {
      debugPrint('LinuxContextMenu.show failed: $error');
      return;
    } finally {
      _requestId = null;
    }
    if (!mounted) return;
    final value = index != null && index >= 0 && index < entries.length
        ? entries[index]
        : null;
    if (value != null) widget.onSelected(value);
  }

  @override
  void dispose() {
    if (_requestId case final requestId?) {
      unawaited(
        _channel
            .invokeMethod<void>('dismiss', {
              'requestId': requestId,
            })
            .catchError((Object error) {
              debugPrint('LinuxContextMenu dismiss failed: $error');
            }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.more_vert),
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    onPressed: _show,
  );
}
