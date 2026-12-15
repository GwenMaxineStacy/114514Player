import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/dial_prefix.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/extension/widget_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:url_launcher/url_launcher.dart';

part 'tv_login.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _firstFields = List.generate(4, (_) => FocusNode());
  late final _methods = List.generate(4, (_) => FocusNode());

  @override
  void dispose() {
    for (final node in _firstFields) {
      node.dispose();
    }
    if (isTelevision) {
      for (final node in _methods) {
        node.dispose();
      }
    }
    super.dispose();
  }

  final LoginPageController _loginPageCtr = Get.put(LoginPageController());
  bool showPassword = false;
  GlobalKey globalKey = GlobalKey();
  late bool isPortrait;
  late ThemeData theme;
  late EdgeInsets padding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loginPageCtr.didChangeDependencies(context);
    if (isTelevision) _loginPageCtr.loginRoute = ModalRoute.of(context);
    theme = Theme.of(context);
    isPortrait = MediaQuery.isPortraitOf(context);
    padding =
        MediaQuery.viewPaddingOf(context).copyWith(top: 0) +
        const EdgeInsets.only(bottom: 25);
  }

  Future<void> _saveQRCode(String authCode) async {
    final boundary = globalKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    SmartDialog.showLoading(msg: trUi('正在生成截图', 'Creating screenshot…'));
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final byteData = await image.toByteData(format: .png);
        if (byteData == null) return;
        ImageUtils.saveByteImg(
          bytes: byteData.buffer.asUint8List(),
          fileName:
              '${Constants.appName}_loginQRCode_${authCode.hashCode.toUnsigned(32).toRadixString(16)}',
        );
      } finally {
        image.dispose();
      }
    } finally {
      SmartDialog.dismiss();
    }
  }

  void _openQRCode(String url) => PageUtils.launchURL(
    'bilibili://browser?url=${Uri.encodeComponent(url)}',
    mode: LaunchMode.externalNonBrowserApplication,
  );

  Widget loginByQRCode() {
    return Column(
      children: [
        const SizedBox(height: 20),
        Text(
          trUi(
            '使用 bilibili 官方 App 扫码登录',
            'Scan with the official Bilibili app to sign in',
          ),
        ),
        const SizedBox(height: 20),
        Obx(
          () => Text(
            trUi(
              '剩余有效时间: ${_loginPageCtr.qrCodeLeftTime} 秒',
              'Expires in ${_loginPageCtr.qrCodeLeftTime}s',
            ),
            style: TextStyle(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: theme.colorScheme.primaryFixedDim,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Obx(() {
          final qr = _loginPageCtr.codeInfo.value.dataOrNull;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                onPressed: _loginPageCtr.refreshQRCode,
                icon: const Icon(Icons.refresh),
                label: Text(trUi('刷新二维码', 'Refresh QR code')),
              ),
              TextButton.icon(
                onPressed: qr == null ? null : () => _saveQRCode(qr.authCode),
                icon: const Icon(Icons.save),
                label: Text(trUi('保存至相册', 'Save to gallery')),
              ),
              if (kDebugMode || PlatformUtils.isMobile)
                TextButton.icon(
                  onPressed: qr == null ? null : () => _openQRCode(qr.url),
                  icon: const Icon(Icons.open_in_browser_outlined),
                  label: Text(trUi('其他应用打开', 'Open in another app')),
                ),
            ],
          );
        }),
        RepaintBoundary(
          key: globalKey,
          child: Obx(
            () => switch (_loginPageCtr.codeInfo.value) {
              Loading() => const SizedBox(
                height: 200,
                width: 200,
                child: m3eLoading,
              ),
              Success(:final response) => Container(
                width: 200,
                height: 200,
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: PrettyQrView.data(
                  data: response.url,
                  decoration: const PrettyQrDecoration(
                    shape: PrettyQrSquaresSymbol(
                      color: Colors.black87,
                    ),
                  ),
                ),
              ),
              Error(:final errMsg) => HttpError(
                isSliver: false,
                errMsg: errMsg,
                onReload: _loginPageCtr.refreshQRCode,
              ),
            },
          ),
        ),
        const SizedBox(height: 10),
        Obx(
          () => Text(
            _loginPageCtr.statusQRCode.value,
            style: TextStyle(color: theme.colorScheme.secondaryFixedDim),
          ),
        ),
        Obx(() {
          final url = _loginPageCtr.codeInfo.value.dataOrNull?.url ?? '';
          void copyUrl() => Utils.copyText(
            url,
            toastText: trUi(
              '已复制到剪贴板，可粘贴至已登录的app私信处发送，然后点击已发送的链接打开',
              'Link copied. Send it in a private message in the app where you are signed in, then tap the sent link.',
            ),
          );
          final label = Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Text(
              url,
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          );
          return GestureDetector(onTap: copyUrl, child: label);
        }),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            trUi(
              '请务必在 ${Constants.appName} 开源仓库等可信渠道下载安装。',
              'Only install from trusted sources such as the ${Constants.appName} repository.',
            ),
            style: theme.textTheme.labelSmall!.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
            ),
          ),
        ),
      ],
    );
  }

  Widget loginByCookie() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 20),
        if (!isTelevision) Text(trUi('使用Cookie登录', 'Sign in with a cookie')),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            isTelevision
                ? trUi(
                    '部分依赖 App 接口的功能将不可用',
                    'Some features that use the app API will be unavailable',
                  )
                : trUi(
                    '使用App端Api实现的功能将不可用',
                    'Features that use the app API will be unavailable',
                  ),
            style: isTelevision
                ? theme.textTheme.bodyLarge
                : theme.textTheme.labelMedium!.copyWith(
                    color: theme.colorScheme.primary,
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: TextField(
            minLines: 1,
            maxLines: isTelevision ? 1 : 10,
            obscureText: isTelevision,
            enableSuggestions: !isTelevision,
            autocorrect: !isTelevision,
            focusNode: _firstFields[3],
            controller: _loginPageCtr.cookieTextController,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r"\s"))],
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.cookie_outlined),
              border: const UnderlineInputBorder(),
              labelText: 'Cookie',
              suffixIcon: IconButton(
                onPressed: _loginPageCtr.cookieTextController.clear,
                icon: const Icon(Icons.clear),
              ),
            ),
          ),
        ),
        OutlinedButton.icon(
          onPressed: _loginPageCtr.loginByCookie,
          icon: const Icon(Icons.login),
          label: Text(trUi('登录', 'Sign in')),
        ),
      ],
    );
  }

  Widget loginByPassword() {
    return Column(
      children: [
        const SizedBox(height: 20),
        if (!isTelevision) Text(trUi('使用账号密码登录', 'Sign in with a password')),
        const SizedBox(height: 20),
        Padding(
          padding: const .symmetric(horizontal: 20),
          child: AutofillGroup(
            child: Column(
              spacing: 10,
              children: [
                TextField(
                  focusNode: _firstFields[0],
                  controller: _loginPageCtr.usernameTextController,
                  autofillHints: const [
                    AutofillHints.telephoneNumber,
                    AutofillHints.email,
                  ],
                  inputFormatters: [
                    FilteringTextInputFormatter.deny(RegExp(r"\s")),
                  ],
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.account_box),
                    border: const UnderlineInputBorder(),
                    labelText: trUi('账号', 'Account'),
                    hintText: trUi('邮箱/手机号', 'Email or phone number'),
                    suffixIcon: IconButton(
                      onPressed: _loginPageCtr.usernameTextController.clear,
                      icon: const Icon(Icons.clear),
                    ),
                  ),
                ),
                TextField(
                  obscureText: !showPassword,
                  keyboardType: TextInputType.visiblePassword,
                  inputFormatters: [
                    FilteringTextInputFormatter.deny(RegExp(r"\s")),
                  ],
                  controller: _loginPageCtr.passwordTextController,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.password),
                    border: const UnderlineInputBorder(),
                    labelText: trUi('密码', 'Password'),
                    suffixIcon: IconButton(
                      onPressed: _loginPageCtr.passwordTextController.clear,
                      icon: const Icon(Icons.clear),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            const SizedBox(width: 10),
            Checkbox(
              value: showPassword,
              onChanged: (value) => setState(() => showPassword = value!),
            ),
            Text(trUi('显示密码', 'Show password')),
            const Spacer(),
            TextButton(
              onPressed: () {
                //https://passport.bilibili.com/h5-app/passport/login/findPassword
                //https://passport.bilibili.com/passport/findPassword
                showDialog(
                  context: context,
                  builder: (context) => SimpleDialog(
                    clipBehavior: Clip.hardEdge,
                    title: Text(trUi('忘记密码？', 'Forgot your password?')),
                    contentPadding: const .only(top: 2, bottom: 16),
                    children: [
                      Padding(
                        padding: const .fromLTRB(25, 0, 25, 10),
                        child: Text(
                          trUi(
                            "试试扫码、手机号登录，或选择",
                            "Try signing in with a QR code or phone number, or choose",
                          ),
                        ),
                      ),
                      ListTile(
                        title: Text(
                          trUi('找回密码（手机版）', 'Reset password (mobile)'),
                        ),
                        leading: const Icon(Icons.smartphone_outlined),
                        subtitle: const Text(
                          'https://passport.bilibili.com/h5-app/passport/login/findPassword',
                        ),
                        dense: false,
                        onTap: () => Get
                          ..back()
                          ..toNamed(
                            '/webview',
                            parameters: {
                              'url': 'https://passport.bilibili.com/h5-app/passport/login/findPassword',
                              'type': 'url',
                              'pageTitle': trUi('忘记密码', 'Forgot password'),
                            },
                          ),
                      ),
                      ListTile(
                        title: Text(
                          trUi('找回密码（电脑版）', 'Reset password (desktop)'),
                        ),
                        leading: const Icon(Icons.desktop_windows_outlined),
                        subtitle: const Text(
                          'https://passport.bilibili.com/pc/passport/findPassword',
                        ),
                        dense: false,
                        onTap: () => Get
                          ..back()
                          ..toNamed(
                            '/webview',
                            parameters: {
                              'url': 'https://passport.bilibili.com/pc/passport/findPassword',
                              'type': 'url',
                              'pageTitle': trUi('忘记密码', 'Forgot password'),
                              'uaType': 'pc',
                            },
                          ),
                      ),
                    ],
                  ),
                );
              },
              child: Text(trUi('忘记密码', 'Forgot password')),
            ),
            const SizedBox(width: 20),
          ],
        ),
        OutlinedButton.icon(
          onPressed: _loginPageCtr.loginByPassword,
          icon: const Icon(Icons.login),
          label: Text(trUi('登录', 'Sign in')),
        ),
        if (!isTelevision) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              trUi(
                '根据 bilibili 官方登录接口规范，密码将在本地加盐、加密后传输。\n'
                    '盐与公钥均由官方提供；以 RSA/ECB/PKCS1Padding 方式加密。\n'
                    '账号密码仅用于该登录接口，不予保存；本地仅存储登录凭证。\n'
                    '请务必在 ${Constants.appName} 开源仓库等可信渠道下载安装。',
                'Your password is salted and encrypted locally before being sent to Bilibili.\nBilibili provides the salt and public key for RSA/ECB/PKCS1Padding encryption.\nYour username and password are used only to sign in. Only session credentials are stored locally.\nOnly install from trusted sources such as the ${Constants.appName} repository.',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget loginBySmS() {
    return Column(
      children: [
        const SizedBox(height: 20),
        if (!isTelevision) Text(trUi('使用手机短信验证码登录', 'Sign in with SMS')),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: DecoratedBox(
            decoration: UnderlineTabIndicator(
              borderSide: BorderSide(
                color: theme.colorScheme.outline.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Builder(
                  builder: (context) {
                    return PopupMenuButton(
                      padding: EdgeInsets.zero,
                      tooltip: trUi(
                        '选择国际冠码，'
                            '当前为${_loginPageCtr.selectedCountryCodeId.cname}，'
                            '+${_loginPageCtr.selectedCountryCodeId.countryId}',
                        'Select country code. Current: ${_loginPageCtr.selectedCountryCodeId.cname} +${_loginPageCtr.selectedCountryCodeId.countryId}',
                      ),
                      onSelected: (item) {
                        _loginPageCtr.selectedCountryCodeId = item;
                        (context as Element).markNeedsBuild();
                      },
                      initialValue: _loginPageCtr.selectedCountryCodeId,
                      itemBuilder: (_) => Login.dialPrefix.map((item) {
                        return PopupMenuItem(
                          value: item,
                          child: Row(
                            children: [
                              Text(item.cname),
                              const Spacer(),
                              Text("+${item.countryId}"),
                            ],
                          ),
                        );
                      }).toList(),
                      child: Row(
                        children: [
                          Icon(
                            Icons.phone,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            "+${_loginPageCtr.selectedCountryCodeId.countryId}",
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                SizedBox(
                  height: 24,
                  child: VerticalDivider(
                    color: theme.colorScheme.outline.withValues(alpha: 0.5),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    focusNode: _firstFields[1],
                    controller: _loginPageCtr.telTextController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      labelText: trUi('手机号', 'Phone number'),
                      suffixIcon: IconButton(
                        onPressed: _loginPageCtr.telTextController.clear,
                        icon: const Icon(Icons.clear),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: DecoratedBox(
            decoration: UnderlineTabIndicator(
              borderSide: BorderSide(
                color: theme.colorScheme.outline.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _loginPageCtr.smsCodeTextController,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.sms_outlined),
                      border: InputBorder.none,
                      labelText: trUi('验证码', 'Verification code'),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                  ),
                ),
                Obx(
                  () => TextButton.icon(
                    onPressed: _loginPageCtr.smsSendCooldown > 0
                        ? null
                        : _loginPageCtr.sendSmsCode,
                    icon: const Icon(Icons.send),
                    label: Text(
                      _loginPageCtr.smsSendCooldown > 0
                          ? trUi(
                              '等待${_loginPageCtr.smsSendCooldown}秒',
                              'Wait ${_loginPageCtr.smsSendCooldown}s',
                            )
                          : trUi('获取验证码', 'Get code'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: _loginPageCtr.loginBySmsCode,
          icon: const Icon(Icons.login),
          label: Text(trUi('登录', 'Sign in')),
        ),
        if (!isTelevision) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              trUi(
                '手机号仅用于 bilibili 官方发送验证码与登录接口，不予保存；\n'
                    '本地仅存储登录凭证。\n'
                    '请务必在 ${Constants.appName} 开源仓库等可信渠道下载安装。',
                'Your phone number is used only for SMS verification and sign-in with Bilibili.\nOnly session credentials are stored locally.\nOnly install from trusted sources such as the ${Constants.appName} repository.',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isTelevision) return _tvLogin();
    return SimpleScaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: trUi('关闭', 'Close'),
          icon: const Icon(Icons.close_outlined),
          onPressed: Get.back,
        ),
        title: Row(
          children: [
            Text(trUi('登录', 'Sign in')),
            if (!isPortrait)
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TabBar(
                    isScrollable: true,
                    dividerHeight: 0,
                    tabs: [
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.password),
                            Text(trUi(' 密码', ' Password')),
                          ],
                        ),
                      ),
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.sms_outlined),
                            Text(trUi(' 短信', ' SMS')),
                          ],
                        ),
                      ),
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.qr_code),
                            Text(trUi(' 扫码', ' QR code')),
                          ],
                        ),
                      ),
                      const Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.cookie_outlined),
                            Text(' Cookie'),
                          ],
                        ),
                      ),
                    ],
                    controller: _loginPageCtr.tabController,
                  ),
                ),
              ),
          ],
        ),
      ),
      body: PageTabs(
        children: [
          if (isPortrait)
            TabBar(
              tabs: [
                Tab(
                  icon: const Icon(Icons.password),
                  text: trUi('密码', 'Password'),
                ),
                Tab(
                  icon: const Icon(Icons.sms_outlined),
                  text: trUi('短信', 'SMS'),
                ),
                Tab(
                  icon: const Icon(Icons.qr_code),
                  text: trUi('扫码', 'QR code'),
                ),
                const Tab(icon: Icon(Icons.cookie_outlined), text: 'Cookie'),
              ],
              controller: _loginPageCtr.tabController,
            ),
          Expanded(
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.horizontal) {
                  FocusScope.of(context).unfocus();
                }
                return false;
              },
              child: ViewInsetsSafeArea(
                child: tabBarView(
                  controller: _loginPageCtr.tabController,
                  children: [
                    tabViewOuter(loginByPassword()),
                    tabViewOuter(loginBySmS()),
                    tabViewOuter(loginByQRCode()),
                    tabViewOuter(loginByCookie()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget tabViewOuter(Widget child) {
    return SingleChildScrollView(
      padding: padding,
      child: child.constraintWidth(),
    );
  }
}
