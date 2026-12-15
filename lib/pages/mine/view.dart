import 'dart:async';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/widgets/fav_item.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/pages/mine/widgets/later_item.dart';
import 'package:PiliPlus/pages/mine/widgets/sub_item.dart';
import 'package:PiliPlus/pages/mine/widgets/tv_mine_columns.dart';
import 'package:PiliPlus/pages/tv_page_controls.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class MinePage extends StatefulWidget {
  const MinePage({super.key, this.showBackBtn = false});

  final bool showBackBtn;

  @override
  State<MinePage> createState() => _MediaPageState();
}

class _MediaPageState extends CommonPageState<MinePage>
    with AutomaticKeepAliveClientMixin {
  final MineController controller = Get.putOrFind(MineController.new);
  late final MainController _mainController = Get.find<MainController>();
  late ThemeData theme;

  @override
  bool get wantKeepAlive => true;

  bool get checkPage =>
      _mainController.navigationBars[0] != NavigationBarType.mine &&
      _mainController.selectedIndex.value == 0;

  @override
  bool onNotificationType1(UserScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType1(notification);
  }

  @override
  bool onNotificationType2(ScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType2(notification);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final secondary = theme.colorScheme.secondary;
    final categories = [
      for (final tab in controller.mineTabs)
        Obx(switch (tab) {
          .favorite => _buildFav,
          .history => _buildHistory,
          .later => _buildLater,
          .sub => _buildSub,
        }),
    ];
    if (isTelevision) {
      return Material(
        type: .transparency,
        child: Obx(() {
          if (!controller.isLogin) return _tvGuest();
          return TvMineColumns(
            account: ListView(
              primary: false,
              padding: const .symmetric(horizontal: 10, vertical: 12),
              children: [
                if (widget.showBackBtn) const BackButton(),
                _buildUserInfo(theme, secondary),
                const Divider(height: 20),
                for (final action in controller.list)
                  _tvAction(action.title, Icon(action.icon), action.onTap),
                const Divider(height: 20),
                _buildHeaderActions,
                _tvAction(
                  trUi('刷新全部', 'Refresh all'),
                  const Icon(Icons.refresh),
                  controller.onRefresh,
                ),
              ],
            ),
            categories: categories,
          );
        }),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const .symmetric(vertical: 10),
          child: _buildHeaderActions,
        ),
        Expanded(
          child: Material(
            type: .transparency,
            child: refreshIndicator(
              onRefresh: controller.onRefresh,
              child: onBuild(
                ListView(
                  padding: const .only(bottom: 150),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    _buildUserInfo(theme, secondary),
                    _buildActions(secondary),
                    ...categories,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActions(Color primary) {
    return Row(
      mainAxisAlignment: .spaceEvenly,
      children: controller.list
          .map(
            (e) => Flexible(
              child: InkWell(
                onTap: e.onTap,
                borderRadius: Style.mdRadius,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 80),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Column(
                      spacing: 6,
                      mainAxisSize: .min,
                      mainAxisAlignment: .center,
                      children: [
                        Icon(e.icon, color: primary),
                        Text(
                          e.title,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _tvGuest() {
    final colors = theme.colorScheme;
    final offline = controller.offline;
    const shape = RoundedRectangleBorder(borderRadius: Style.mdRadius);

    Widget panel(Color color, List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: Style.mdRadius),
        child: LayoutBuilder(
          builder: (context, bounds) => ListView(
            primary: false,
            padding: EdgeInsets.zero,
            children: [
              Container(
                constraints: BoxConstraints(minHeight: bounds.maxHeight),
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: .center,
                  crossAxisAlignment: .stretch,
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 420),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: TvMineColumns.guest(
            account: panel(colors.primaryContainer.withValues(alpha: 0.45), [
              if (widget.showBackBtn)
                const Align(alignment: .centerLeft, child: BackButton()),
              Text(
                trUi('登录哔哩哔哩', 'Sign in to Bilibili'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: .bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                trUi(
                  '同步收藏、观看记录、稍后再看和订阅',
                  'Sync favorites, history, Watch later and subscriptions',
                ),
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 28),
              TvContextMenu(
                openMenu: controller.onLogin,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    shape: shape,
                    minimumSize: const Size(0, 56),
                    textStyle: theme.textTheme.titleMedium,
                  ),
                  onPressed: controller.onLogin,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 26),
                  label: Text(trUi('扫码登录', 'Sign in with QR code')),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                trUi(
                  '用哔哩哔哩 App 扫描下一页的二维码\n也可选择密码、短信或 Cookie 登录',
                  'Scan the QR code on the next screen with the Bilibili app.\nYou can also use a password, SMS or cookie.',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
            ]),
            localActions: panel(colors.surfaceContainer, [
              Padding(
                padding: const EdgeInsets.only(left: 10, bottom: 12),
                child: Text(
                  trUi('本机功能', 'On this device'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              _tvAction(offline.title, Icon(offline.icon), offline.onTap),
              _buildHeaderActions,
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tvAction(String label, Widget icon, VoidCallback onTap) =>
      TextButton.icon(
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          foregroundColor: theme.colorScheme.onSurface,
          iconColor: theme.colorScheme.primary,
          shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
          textStyle: theme.textTheme.titleSmall,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: .shrinkWrap,
        ),
        onPressed: onTap,
        icon: icon,
        label: Text(label, maxLines: 1, overflow: .ellipsis),
      );

  Widget get _buildHeaderActions {
    Widget action({
      required String tooltip,
      required VoidCallback onPressed,
      required Widget icon,
    }) {
      if (isTelevision) return _tvAction(tooltip, icon, onPressed);
      return IconButton(
        iconSize: 22,
        padding: const EdgeInsets.all(8),
        style: const ButtonStyle(tapTargetSize: .shrinkWrap),
        tooltip: tooltip,
        onPressed: onPressed,
        icon: icon,
      );
    }

    final buttons = [
      if (!_mainController.hasHome) ...[
        action(
          tooltip: trUi('搜索', 'Search'),
          onPressed: () => Get.toNamed('/search'),
          icon: const Icon(Icons.search),
        ),
        msgBadge(_mainController),
      ],
      if (GStorage.reply != null)
        action(
          tooltip: trUi('评论记录', 'Comment history'),
          onPressed: () => Get.toNamed('/myReply'),
          icon: const Icon(Icons.message_outlined),
        ),
      if (!isTelevision || controller.isLogin || Accounts.account.isNotEmpty)
        Obx(
          () {
            final anonymity = MineController.anonymity.value;
            return action(
              tooltip: trUi(
                "${anonymity ? '退出' : '进入'}无痕模式",
                "${anonymity ? 'Exit' : 'Enter'} incognito mode",
              ),
              onPressed: MineController.onChangeAnonymity,
              icon: anonymity
                  ? const Icon(MdiIcons.incognito)
                  : const Icon(MdiIcons.incognitoOff),
            );
          },
        ),
      action(
        tooltip: trUi('切换账号', 'Switch accounts'),
        onPressed: () => LoginPageController.switchAccountDialog(context),
        icon: const Icon(Icons.switch_account_outlined),
      ),
      Obx(
        () => action(
          tooltip: trUi(
            '切换至${controller.nextThemeType.label}主题',
            switch (controller.nextThemeType) {
              ThemeType.light => 'Switch to light mode',
              ThemeType.dark => 'Switch to dark mode',
              ThemeType.system => 'Use system theme',
            },
          ),
          onPressed: controller.onChangeTheme,
          icon: controller.themeType.value.icon,
        ),
      ),
      action(
        tooltip: trUi('设置', 'Settings'),
        onPressed: () => Get.toNamed('/setting', preventDuplicates: false),
        icon: const Icon(Icons.settings_outlined),
      ),
    ];
    if (isTelevision) {
      return Column(crossAxisAlignment: .stretch, children: buttons);
    }
    return PlayerBar(
      left: widget.showBackBtn
          ? const Padding(
              padding: EdgeInsets.only(left: 8),
              child: BackButton(),
            )
          : const SizedBox.shrink(),
      right: Row(
        spacing: 5,
        mainAxisSize: .min,
        children: [...buttons, const SizedBox(width: 16)],
      ),
    );
  }

  Widget _buildUserInfo(ThemeData theme, Color secondary) {
    final style = TextStyle(
      fontSize: theme.textTheme.titleMedium!.fontSize,
      fontWeight: FontWeight.bold,
    );
    final labelStyle = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.outline,
    );
    final coinLabelStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      color: theme.colorScheme.outline,
    );
    final coinValStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      fontWeight: FontWeight.bold,
      color: secondary,
    );
    return Obx(() {
      final userInfo = controller.userInfo.value;
      final levelInfo = userInfo.levelInfo;
      final hasLevel = levelInfo != null;
      final isVip = userInfo.vipStatus != null && userInfo.vipStatus! > 0;
      final userStat = controller.userStat.value;
      final name = Text(
        userInfo.uname ??
            (isTelevision ? trUi('个人主页', 'Profile') : trUi('点击登录', 'Sign in')),
        style: theme.textTheme.titleMedium!.copyWith(
          height: isTelevision ? 1.3 : 1,
          color: isVip && userInfo.vipType == 2
              ? theme.colorScheme.vipColor
              : null,
        ),
        maxLines: isTelevision ? 2 : 1,
        overflow: .ellipsis,
      );
      final level = BiliUtils.levelPicture(
        levelInfo?.currentLevel ?? 0,
        isSeniorMember: userInfo.isSeniorMember == 1,
        height: isTelevision ? 13 : 10,
      );
      final avatarSize = isTelevision ? 44.0 : 55.0;
      final identity = Row(
        mainAxisSize: .min,
        children: [
          if (!isTelevision) const SizedBox(width: 20),
          userInfo.face != null
              ? Stack(
                  clipBehavior: .none,
                  children: [
                    NetworkImgLayer(
                      src: userInfo.face,
                      type: .avatar,
                      width: avatarSize,
                      height: avatarSize,
                    ),
                    if (isVip)
                      Positioned(
                        right: -1,
                        bottom: -2,
                        child: SvgPicture.asset(
                          Assets.vipIcon,
                          height: 19,
                          semanticsLabel: trUi("大会员", "Premium"),
                        ),
                      ),
                  ],
                )
              : ClipOval(
                  child: Image.asset(
                    width: avatarSize,
                    height: avatarSize,
                    cacheHeight: avatarSize.cacheSize(context),
                    Assets.avatarPlaceHolder,
                    semanticLabel: trUi("默认头像", "Default avatar"),
                  ),
                ),
          SizedBox(width: isTelevision ? 8 : 16),
          Expanded(
            child: Column(
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              crossAxisAlignment: .start,
              children: [
                if (isTelevision) ...[
                  name,
                  const SizedBox(height: 4),
                  level,
                ] else ...[
                  Row(
                    spacing: 6,
                    children: [
                      Flexible(child: name),
                      level,
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: trUi('硬币 ', 'Coins '),
                          style: coinLabelStyle,
                        ),
                        TextSpan(
                          text: userInfo.money?.toString() ?? '-',
                          style: coinValStyle,
                        ),
                        TextSpan(
                          text: trUi("      经验 ", "      XP "),
                          style: coinLabelStyle,
                        ),
                        TextSpan(
                          text: levelInfo?.currentExp?.toString() ?? '-',
                          style: coinValStyle,
                        ),
                        TextSpan(
                          text: "/${levelInfo?.nextExp ?? '-'}",
                          style: coinLabelStyle,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 225),
                    child: LinearProgressIndicator(
                      minHeight: 2.25,
                      value: hasLevel
                          ? levelInfo.currentExp! / levelInfo.nextExp!
                          : 0,
                      backgroundColor: theme.colorScheme.outline.withValues(
                        alpha: 0.4,
                      ),
                      valueColor: AlwaysStoppedAnimation<Color>(secondary),
                      stopIndicatorColor: Colors.transparent,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!isTelevision) const SizedBox(width: 20),
        ],
      );
      final profile = GestureDetector(
        behavior: .opaque,
        onTap: controller.onLogin,
        onLongPress: () {
          Feedback.forLongPress(context);
          controller.onLogin(true);
        },
        onSecondaryTap: PlatformUtils.isMobile
            ? null
            : () => controller.onLogin(true),
        child: isTelevision
            ? Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: Style.mdRadius,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 6,
                  children: [
                    identity,
                    if (userInfo.money != null)
                      Text(
                        trUi('硬币 ${userInfo.money}', 'Coins ${userInfo.money}'),
                      ),
                    if (levelInfo?.currentExp case final int current)
                      if (levelInfo?.nextExp case final int next
                          when next > 0) ...[
                        Text(
                          trUi('经验 $current / $next', 'XP $current / $next'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        LinearProgressIndicator(
                          value: (current / next).clamp(0.0, 1.0),
                          stopIndicatorColor: Colors.transparent,
                        ),
                      ],
                  ],
                ),
              )
            : identity,
      ).withRemoteFocus();
      final stats = [
        _btn(
          count: userStat.dynamicCount,
          countStyle: style,
          name: trUi('动态', 'Posts'),
          labelStyle: labelStyle,
          onTap: () => controller.push('memberDynamics'),
        ),
        _btn(
          count: userStat.following,
          countStyle: style,
          name: trUi('关注', 'Following'),
          labelStyle: labelStyle,
          onTap: () => controller.push('follow'),
        ),
        _btn(
          count: userStat.follower,
          countStyle: style,
          name: trUi('粉丝', 'Followers'),
          labelStyle: labelStyle,
          onTap: () => controller.push('fan'),
        ),
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isTelevision ? .stretch : .center,
        children: [
          if (isTelevision)
            TvContextMenu(
              openMenu: () => controller.onLogin(true),
              child: profile,
            )
          else
            profile,
          const SizedBox(height: 10),
          if (isTelevision)
            ...stats
          else
            Row(mainAxisAlignment: .spaceEvenly, children: stats),
        ],
      );
    });
  }

  Widget _btn({
    required int? count,
    required TextStyle countStyle,
    required String name,
    required TextStyle? labelStyle,
    required VoidCallback onTap,
  }) {
    if (isTelevision) {
      return TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 38),
          tapTargetSize: .shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        ),
        child: Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            Text(name, style: theme.textTheme.bodyLarge),
            Flexible(
              child: Text(
                count?.toString() ?? '–',
                style: countStyle,
                maxLines: 1,
                overflow: .ellipsis,
              ),
            ),
          ],
        ),
      );
    }
    return Flexible(
      child: InkWell(
        onTap: onTap,
        borderRadius: Style.mdRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 80),
          child: AspectRatio(
            aspectRatio: 1,
            child: Column(
              spacing: 4,
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              children: [
                Text(
                  count?.toString() ?? '-',
                  style: countStyle,
                ),
                Text(
                  name,
                  style: labelStyle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _autoRefresh(MineRefreshMixin tabCtr) {
    if (!mounted) return;
    if (isTelevision) {
      controller.scheduleRefresh();
    } else {
      Timer(
        const Duration(milliseconds: 150),
        () => tabCtr.onRefresh(isManual: false),
      );
    }
  }

  Widget _buildFav() {
    return _buildTab(
      .favorite,
      controller.favCtr!,
      itemBuilder: (element) => FavFolderItem(
        item: element,
        onPop: () => _autoRefresh(controller.favCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/fav',
      )?.whenComplete(() => _autoRefresh(controller.favCtr!)),
    );
  }

  Widget _buildHistory() {
    return _buildTab(
      .history,
      controller.historyCtr!,
      itemBuilder: (element) => MineHistoryItem(
        item: element,
        onPop: () => _autoRefresh(controller.historyCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/history',
      )?.whenComplete(() => _autoRefresh(controller.historyCtr!)),
    );
  }

  Widget _buildLater() {
    return _buildTab(
      .later,
      controller.laterCtr!,
      itemBuilder: (element) => MineLaterItem(
        item: element,
        onPop: () => _autoRefresh(controller.laterCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/later',
      )?.whenComplete(() => _autoRefresh(controller.laterCtr!)),
    );
  }

  Widget _buildSub() {
    return _buildTab(
      .sub,
      controller.subCtr!,
      itemBuilder: (element) => MineSubItem(
        item: element,
        onPop: () => _autoRefresh(controller.subCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/subscription',
      )?.whenComplete(() => _autoRefresh(controller.subCtr!)),
    );
  }

  Widget _buildTab<R, T>(
    MineTabType tab,
    MineRefreshMixin<R, T> tabCtr, {
    required Widget Function(T element) itemBuilder,
    required VoidCallback onPushDetail,
  }) {
    if (isTelevision) {
      final state = tabCtr.loadingState.value;
      final data = state.dataOrNull;
      final count = state.isSuccess ? tabCtr.count : null;
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            TvContextMenu(
              openMenu: tabCtr.onRefresh,
              child: TextButton(
                onPressed: onPushDetail,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  tapTargetSize: .shrinkWrap,
                  padding: const EdgeInsets.only(left: 8, right: 4),
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  foregroundColor: theme.colorScheme.onSecondaryContainer,
                  shape: const RoundedRectangleBorder(
                    borderRadius: Style.mdRadius,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tab.uiLabel,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: .bold),
                      ),
                    ),
                    if (count != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 38),
                        child: Text(
                          '$count',
                          style: const TextStyle(fontSize: 13),
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                      ),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            ),
            Expanded(
              child: data != null && data.isNotEmpty
                  ? ListView.separated(
                      key: PageStorageKey(tab),
                      controller: tabCtr.scrollController,
                      padding: const .symmetric(vertical: 12),
                      itemCount: data.length,
                      itemBuilder: (context, index) {
                        if (index == data.length - 1) tabCtr.onLoadMore();
                        return itemBuilder(data[index]);
                      },
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                    )
                  : Center(
                      child: Text(
                        switch (state) {
                          Loading() => trUi('加载中…', 'Loading…'),
                          Error(:final errMsg) =>
                            errMsg ?? trUi('加载失败', 'Could not load content'),
                          Success() => trUi('暂无内容', 'No content yet'),
                        },
                        textAlign: .center,
                        maxLines: 5,
                        overflow: .ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      );
    }
    final Widget child;
    switch (tabCtr.loadingState.value) {
      case Loading():
        return const SizedBox.shrink();
      case Success(:final response):
        if (response == null || response.isEmpty) {
          return const SizedBox.shrink();
        }
        child = SizedBox(
          height: 180,
          child: ListView.separated(
            itemCount: response.length,
            controller: tabCtr.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const .only(left: 20, top: 10, right: 20),
            itemBuilder: (context, index) {
              if (index == response.length - 1) {
                tabCtr.onLoadMore();
              }
              return SizedBox(width: 180, child: itemBuilder(response[index]));
            },
            scrollDirection: .horizontal,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
          ),
        );
      case Error(:final errMsg):
        if (errMsg == null) return const SizedBox.shrink();
        child = SizedBox(
          height: 160,
          child: Center(child: Text(errMsg, textAlign: .center)),
        );
    }
    final secondary = theme.colorScheme.secondary;
    return Column(
      children: [
        Divider(
          height: 20,
          color: theme.colorScheme.outline.withValues(alpha: 0.1),
        ),
        ListTile(
          dense: true,
          onTap: onPushDetail,
          title: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${tab.uiLabel}  ',
                    style: const TextStyle(fontSize: 16, fontWeight: .bold),
                  ),
                  if (tabCtr.count != null)
                    TextSpan(
                      text: '${tabCtr.count}  ',
                      style: TextStyle(color: secondary),
                    ),
                  WidgetSpan(
                    child: Icon(
                      Icons.arrow_forward_ios,
                      size: 18,
                      color: secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          trailing: IconButton(
            tooltip: trUi('刷新', 'Refresh'),
            onPressed: tabCtr.onRefresh,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ),
        child,
      ],
    );
  }
}

extension on MineTabType {
  String get uiLabel => trUi(label, switch (this) {
    MineTabType.favorite => 'Favorites',
    MineTabType.history => 'History',
    MineTabType.later => 'Watch later',
    MineTabType.sub => 'Subscriptions',
  });
}
