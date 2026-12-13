part of 'view.dart';

const _tvMethods = [
  (2, Icons.qr_code_scanner, '扫码'),
  (0, Icons.lock_outline, '密码'),
  (1, Icons.sms_outlined, '短信'),
  (3, Icons.cookie_outlined, 'Cookie'),
];

const _tvPolicies = [
  (
    Icons.description_outlined,
    '用户协议',
    'https://www.bilibili.com/blackboard/protocal/licence.html',
  ),
  (
    Icons.privacy_tip_outlined,
    '隐私政策',
    'https://www.bilibili.com/blackboard/privacy-h5.html',
  ),
];

const _tvShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(10)),
);

extension _TvLogin on _LoginPageState {
  void _focusMethod() {
    final node = _methods[_loginPageCtr.tabController.index];
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(node);
  }

  void _enterMethod(int index) {
    _loginPageCtr.tabController.index = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ModalRoute.isCurrentOf(context) != true ||
          _loginPageCtr.tabController.index != index) {
        return;
      }
      _firstFields[index].requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  KeyEventResult _contentKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != .arrowLeft) return .ignored;
    final editor = primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (editor != null) {
      final value = editor.widget.controller.value;
      if (!value.composing.isCollapsed ||
          !value.selection.isCollapsed ||
          value.selection.start > 0) {
        return .ignored;
      }
    }
    if (event is KeyDownEvent) {
      if (_loginPageCtr.tabController.index == 2 ||
          primaryFocus?.focusInDirection(.left) != true) {
        _focusMethod();
      }
    }
    return .handled;
  }

  Widget _tvLogin() {
    return Material(
      child: SafeArea(
        child: TvContextMenu(
          openMenu: _focusMethod,
          child: ListenableBuilder(
            listenable: _loginPageCtr.tabController,
            builder: (context, _) {
              final index = _loginPageCtr.tabController.index;
              return Row(
                crossAxisAlignment: .stretch,
                children: [
                  _tvRail(index),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: FocusScope(
                      onKeyEvent: _contentKey,
                      child: TvRailColumn(
                        child: index == 2 ? _tvQRCode() : _tvForm(index),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tvRail(int current) {
    final colors = theme.colorScheme;
    final style = TextButton.styleFrom(
      foregroundColor: colors.onSurface,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      minimumSize: const Size(0, 50),
      textStyle: theme.textTheme.titleMedium,
      shape: _tvShape,
    );
    return SizedBox(
      width: 168,
      child: TvRailColumn(
        tabs: true,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.close_outlined),
                  ),
                  Text('登录', style: theme.textTheme.headlineSmall),
                ],
              ),
              for (final (index, icon, label) in _tvMethods)
                Semantics(
                  selected: current == index,
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: (_, event) {
                      if (event.logicalKey != .arrowRight) return .ignored;
                      if (event is KeyDownEvent) _enterMethod(index);
                      return .handled;
                    },
                    child: TextButton.icon(
                      focusNode: _methods[index],
                      style: current == index
                          ? style.copyWith(
                              backgroundColor: WidgetStatePropertyAll(
                                colors.secondaryContainer,
                              ),
                              foregroundColor: WidgetStatePropertyAll(
                                colors.onSecondaryContainer,
                              ),
                            )
                          : style,
                      onPressed: () => _enterMethod(index),
                      icon: Icon(icon),
                      label: Text(label),
                    ),
                  ),
                ),
              const Divider(height: 26, indent: 12, endIndent: 12),
              for (final (icon, label, url) in _tvPolicies)
                TextButton.icon(
                  style: style,
                  onPressed: () => Get.toNamed(
                    '/webview',
                    parameters: {'url': url, 'pageTitle': label, 'type': 'url'},
                    arguments: const {'inApp': true},
                  ),
                  icon: Icon(icon),
                  label: Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tvForm(int index) {
    return ViewInsetsSafeArea(
      child: Center(
        child: SingleChildScrollView(
          key: ValueKey(index),
          primary: false,
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Theme(
              data: theme.copyWith(
                outlinedButtonTheme: OutlinedButtonThemeData(
                  style: OutlinedButton.styleFrom(
                    shape: _tvShape,
                    minimumSize: const Size(170, 50),
                    textStyle: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              child: switch (index) {
                0 => loginByPassword(),
                1 => loginBySmS(),
                _ => loginByCookie(),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tvQRCode() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panelWidth = (constraints.maxWidth * .30).clamp(200.0, 320.0);
          final size = (constraints.maxWidth - panelWidth - 24).clamp(
            0.0,
            constraints.maxHeight,
          );
          return Row(
            mainAxisAlignment: .center,
            children: [
              SizedBox.square(dimension: size, child: _tvCodeImage()),
              const SizedBox(width: 24),
              SizedBox(
                width: panelWidth,
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      Text('用哔哩哔哩 App 扫码', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      _tvCodeStatus(),
                      const SizedBox(height: 28),
                      FilledButton.icon(
                        focusNode: _firstFields[2],
                        autofocus: true,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          textStyle: theme.textTheme.titleMedium,
                          shape: _tvShape,
                        ),
                        onPressed: _loginPageCtr.refreshQRCode,
                        icon: const Icon(Icons.refresh),
                        label: const Text('刷新二维码'),
                      ),
                      const SizedBox(height: 8),
                      _tvCodeActions(),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tvCodeImage() {
    return Obx(() {
      final state = _loginPageCtr.codeInfo.value;
      final qr = state.dataOrNull;
      if (qr == null || _loginPageCtr.qrCodeLeftTime.value <= 0) {
        return DecoratedBox(
          decoration: ShapeDecoration(
            shape: _tvShape,
            color: theme.colorScheme.surfaceContainerHigh,
          ),
          child: Icon(
            switch (state) {
              Loading() => Icons.qr_code_2,
              Error() => Icons.cloud_off_outlined,
              Success() => Icons.timer_off_outlined,
            },
            size: 80,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      }
      return RepaintBoundary(
        key: globalKey,
        child: DecoratedBox(
          decoration: const ShapeDecoration(
            shape: _tvShape,
            color: Colors.white,
          ),
          child: PrettyQrView.data(
            data: qr.url,
            decoration: const PrettyQrDecoration(
              quietZone: PrettyQrQuietZone.standard,
              shape: PrettyQrSquaresSymbol(color: Colors.black),
            ),
          ),
        ),
      );
    });
  }

  Widget _tvCodeStatus() {
    return Obx(() {
      final left = _loginPageCtr.qrCodeLeftTime.value;
      final status = _loginPageCtr.statusQRCode.value.trim();
      final state = _loginPageCtr.codeInfo.value;
      final message = switch (state) {
        Loading() => '正在获取二维码',
        Error() => '二维码加载失败',
        Success() when left <= 0 => '二维码已过期',
        Success() => status.isEmpty ? '在手机上确认登录' : status,
      };
      return Column(
        crossAxisAlignment: .start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: theme.textTheme.bodyLarge!.copyWith(
                color: state is Error || (state.isSuccess && left <= 0)
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            state.isSuccess && left > 0 ? '$left 秒后过期' : '',
            style: theme.textTheme.titleMedium!.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      );
    });
  }

  Widget _tvCodeActions() {
    return Obx(() {
      final qr = _loginPageCtr.codeInfo.value.dataOrNull;
      if (qr == null || _loginPageCtr.qrCodeLeftTime.value <= 0) {
        final refresh = _firstFields[2];
        if (refresh.nearestScope?.hasFocus == true && !refresh.hasFocus) {
          refresh.requestFocus();
        }
        return const SizedBox(height: 52);
      }
      return PopupMenuButton<VoidCallback>(
        requestFocus: true,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        shape: _tvShape,
        borderRadius: BorderRadius.circular(10),
        onSelected: (action) {
          if (_loginPageCtr.codeInfo.value.dataOrNull == qr &&
              _loginPageCtr.qrCodeLeftTime.value > 0) {
            action();
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () => _saveQRCode(qr.authCode),
            child: tvMenuAutofocus(const Text('保存至相册')),
          ),
          PopupMenuItem(
            value: () => Utils.copyText(qr.url),
            child: const Text('复制扫码链接'),
          ),
          if (kDebugMode || PlatformUtils.isMobile)
            PopupMenuItem(
              value: () => _openQRCode(qr.url),
              child: const Text('其他应用打开'),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            '更多操作',
            textAlign: .center,
            style: theme.textTheme.titleMedium!.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      );
    });
  }
}
