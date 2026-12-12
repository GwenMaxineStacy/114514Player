import 'package:PiliPlus/common/widgets/image_viewer/tv_viewport_controls.dart';
import 'package:PiliPlus/pages/video/widgets/tv_video_detail_focus.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart'
    show PlayerPopupMenuButton;
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Obx, RxBool;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _Player extends Fake implements Player {
  @override
  final state = PlayerState(
    position: const Duration(seconds: 4),
    duration: const Duration(seconds: 12),
  );
}

class _Controller extends Fake implements PlPlayerController {
  @override
  final tvResumePosition = ValueNotifier<Duration?>(null);
  @override
  final _Player videoPlayerController = _Player();
  @override
  bool isLive = false;
  @override
  final fastForBackwardDuration = const Duration(seconds: 8);
  @override
  final showControls = RxBool(false);
  @override
  set controls(bool visible) => showControls.value = visible;

  final pops = <bool>[];
  @override
  void onPopInvokedWithResult(bool didPop, Object? result) => pops.add(didPop);

  int toggles = 0;
  final seeks = <Duration>[];

  @override
  Future<void> onDoubleTapCenter() async {
    toggles++;
    final state = videoPlayerController.state;
    state.playing = !state.playing;
  }

  @override
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    videoPlayerController.state.playing = false;
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    videoPlayerController.state.position = position;
  }
}

void main() {
  late bool previousTv;
  setUp(() {
    previousTv = isTelevision;
    isTelevision = true;
  });
  tearDown(() => isTelevision = previousTv);

  testWidgets('resume restart and timed double back', (tester) async {
    final controller = _Controller();
    await tester.pumpWidget(const MaterialApp(home: Text('列表')));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TvVideoBackScope(controller: controller, child: const Text('视频')),
      ),
    );
    await tester.pumpAndSettle();
    controller.tvResumePosition.value = const Duration(minutes: 1);
    await tester.pump();
    expect(find.textContaining('从头播放'), findsOneWidget);
    await navigator.maybePop();
    await tester.pump();
    expect(controller.seeks, [Duration.zero]);
    controller.tvResumePosition.value = const Duration(minutes: 2);
    await tester.pump(const Duration(seconds: 5));
    expect(find.textContaining('从头播放'), findsNothing);
    await navigator.maybePop();
    await tester.pump();
    expect(find.textContaining('再按一次'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('再按一次'), findsNothing);
    await navigator.maybePop();
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('列表'), findsOneWidget);
    expect(controller.pops, [true]);
  });

  testWidgets('outline follows focus and layout, then clears on unfocus', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Widget surface(double left) => Directionality(
      textDirection: TextDirection.ltr,
      child: TvFocusOutline(
        child: Stack(
          children: [
            for (final (node, x) in [(first, 10.0), (second, left)])
              Positioned(
                left: x,
                top: 20,
                child: Focus(
                  focusNode: node,
                  child: const SizedBox(width: 80, height: 32),
                ),
              ),
          ],
        ),
      ),
    );
    final overlay = find.byType(CustomPaint);
    void expectOutline(double x) {
      final rect = Rect.fromLTWH(x, 20, 80, 32).deflate(2);
      expect(
        tester.renderObject(overlay),
        paints..rrect(
          rrect: RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        ),
      );
    }

    await tester.pumpWidget(surface(140));
    first.requestFocus();
    await tester.pumpAndSettle();
    expectOutline(10);
    second.requestFocus();
    await tester.pumpAndSettle();
    expectOutline(140);
    await tester.pumpWidget(surface(210));
    await tester.pump();
    expectOutline(210);
    second.unfocus();
    await tester.pumpAndSettle();
    expect(
      tester.renderObject(overlay),
      paintsExactlyCountTimes(#drawRRect, 0),
    );
  });

  testWidgets(
    'partial playback surface stays unoutlined while its button gets an outline',
    (
      tester,
    ) async {
      const icon = SizedBox(key: ValueKey('playback control'));
      await tester.pumpWidget(
        MaterialApp(
          home: TvFocusOutline(
            child: Center(
              child: SizedBox(
                width: 320,
                height: 180,
                child: TvPlayerFocus(
                  controller: _Controller(),
                  child: Center(
                    child: ComBtn(onTap: () {}, icon: icon),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final player = find.byType(TvPlayerFocus);
      final outline = find.byType(TvFocusOutline);
      final overlay = tester.renderObject(
        find.descendant(
          of: outline,
          matching: find.byType(CustomPaint),
        ),
      );
      final surfaceFocus = FocusManager.instance.primaryFocus!;
      expect(surfaceFocus.context!.widget, isA<TvPlaybackSurface>());
      expect(tester.getSize(player), const Size(320, 180));
      expect(tester.getSize(outline).width, greaterThan(320));
      void expectNoPlayerOutline() {
        expect(overlay, paintsExactlyCountTimes(#drawRRect, 0));
        expect(
          find.descendant(
            of: player,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).border != null,
            ),
          ),
          findsNothing,
        );
      }

      expectNoPlayerOutline();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.byWidget(icon))).hasPrimaryFocus,
        isTrue,
      );
      final button = tester
          .getRect(find.byType(ComBtn))
          .shift(-tester.getTopLeft(outline));
      expect(
        overlay,
        paints..rrect(
          rrect: RRect.fromRectAndRadius(
            button.deflate(2),
            const Radius.circular(6),
          ),
        ),
      );

      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(surfaceFocus.hasPrimaryFocus, isTrue);
      expectNoPlayerOutline();
    },
  );

  testWidgets('menu opens once from the surface and a focused button', (
    tester,
  ) async {
    final controller = _Controller();
    final navigator = GlobalKey<NavigatorState>();
    var opens = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: TvContextMenu(
          openMenu: () {
            opens++;
            showDialog<void>(
              context: navigator.currentContext!,
              builder: (_) => const AlertDialog(title: Text('播放菜单')),
            );
          },
          child: TvPlayerFocus(
            controller: controller,
            child: Center(
              child: ComBtn(onTap: () {}, icon: const SizedBox()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final surface = FocusManager.instance.primaryFocus!;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(find.text('播放菜单'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(surface.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final button = FocusManager.instance.primaryFocus!;
    expect(button, isNot(surface));
    await tester.sendKeyEvent(
      LogicalKeyboardKey.tvContentsMenu,
      physicalKey: PhysicalKeyboardKey.contextMenu,
    );
    await tester.pumpAndSettle();
    expect(opens, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(button.hasPrimaryFocus, isTrue);
    expect(controller.pops, isEmpty);
    expect(controller.toggles, 0);
  });

  testWidgets(
    'video Menu waits for release and suppresses long press repeats',
    (
      tester,
    ) async {
      final controller = _Controller();
      var menus = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => TvVideoDetailFocus(
              fullScreen: true,
              onMenu: (_) => menus++,
              child: TvPlayerFocus(
                controller: controller,
                externalBack: true,
                child: Center(
                  child: ComBtn(onTap: () {}, icon: const SizedBox()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final surface = primaryFocus!;
      const menu = LogicalKeyboardKey.contextMenu;
      await tester.sendKeyDownEvent(menu);
      await tester.sendKeyRepeatEvent(menu);
      expect(menus, 0);
      await tester.sendKeyUpEvent(menu);
      expect(menus, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(surface.hasPrimaryFocus, isFalse);
      for (final expected in [1, 2]) {
        await tester.sendKeyDownEvent(menu);
        await tester.pump(kLongPressTimeout);
        await tester.sendKeyRepeatEvent(menu);
        await tester.pump(kLongPressTimeout);
        await tester.pumpAndSettle();
        expect(surface.hasPrimaryFocus, isFalse);
        await tester.sendKeyUpEvent(menu);
        expect(menus, expected + 1);
      }
      await tester.sendKeyEvent(
        LogicalKeyboardKey.tvContentsMenu,
        physicalKey: PhysicalKeyboardKey.contextMenu,
      );
      expect(menus, 4);
      expect(controller.toggles, 0);
    },
  );

  testWidgets('window mode keeps focus on details until fullscreen', (
    tester,
  ) async {
    final key = GlobalKey<TvVideoDetailTabsState>();
    final tabs = TabController(
      length: 3,
      vsync: const TestVSync(),
      animationDuration: Duration.zero,
    );
    addTearDown(tabs.dispose);
    var selected = -1;
    var cardMenus = 0;
    VoidCallback? itemAction;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: TvVideoDetailFocus(
            fullScreen: false,
            onMenu: (action) {
              itemAction = action;
              if (action == null) key.currentState!.focusTab(1);
            },
            child: Row(
              children: [
                Expanded(
                  child: TvPlayerFocus(
                    controller: _Controller(),
                    externalBack: true,
                    child: const SizedBox.expand(),
                  ),
                ),
                Expanded(
                  child: TvVideoDetailTabs(
                    key: key,
                    controller: tabs,
                    tabs: const [
                      Tab(text: '相关视频'),
                      Tab(text: '评论'),
                      Tab(text: '简介'),
                    ],
                    children: [
                      for (var index = 0; index < tabs.length; index++)
                        Center(
                          child: TvContextMenu(
                            openMenu: () => cardMenus++,
                            child: TextButton(
                              onPressed: () => selected = index,
                              child: Text('content $index'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    key.currentState!.focusTab(0);
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(.contextMenu);
    expect(tabs.index, 1);
    await press(.arrowDown);
    await press(.arrowDown);
    expect(tabs.index, 2);
    await press(.arrowRight);
    await press(.enter);
    expect(selected, 2);
    await press(.contextMenu);
    expect(cardMenus, 0);
    itemAction!();
    expect(cardMenus, 1);
    await press(.arrowLeft);
    await press(.arrowUp);
    expect(tabs.index, 1);
    await press(.enter);
    await press(.arrowLeft);
    await press(.arrowLeft);
    expect(Focus.of(tester.element(find.text('评论'))).hasFocus, isTrue);
    await press(.contextMenu);
    await press(.arrowUp);
    await press(.arrowUp);
    expect(tabs.index, 0);
    await press(.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(kLongPressTimeout);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(itemAction, isNotNull);
    expect(cardMenus, 1);
    expect(find.text('全屏'), findsNothing);
  });

  testWidgets('external Back bypasses the player scope and focused controls', (
    tester,
  ) async {
    final controller = _Controller();
    var backs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          onKeyEvent: (_, event) {
            if (event.logicalKey != .goBack) return .ignored;
            if (event is KeyDownEvent) backs++;
            return .handled;
          },
          child: TvPlayerFocus(
            controller: controller,
            externalBack: true,
            child: Center(
              child: ComBtn(onTap: () {}, icon: const SizedBox()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopScope<Object?>), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final button = primaryFocus;
    await tester.sendKeyEvent(
      LogicalKeyboardKey.goBack,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await tester.pumpAndSettle();
    expect(backs, 1);
    expect(primaryFocus, button);
    expect(controller.showControls.value, isTrue);
    expect(controller.pops, isEmpty);
  });

  testWidgets(
    'player menus select once, skip disabled rows and restore focus',
    (
      tester,
    ) async {
      final controller = _Controller();
      final selected = <String>[];
      final tapped = <String>[];
      const labels = ['超分辨率', '画面比例', '翻译', '字幕', '倍速', '画质'];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: .directional),
            child: child!,
          ),
          home: Material(
            child: TvPlayerFocus(
              controller: controller,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final label in labels)
                      PlayerPopupMenuButton<String>(
                        tooltip: label,
                        initialValue: switch (label) {
                          '翻译' => null,
                          '画质' => '禁用',
                          _ => '当前',
                        },
                        itemBuilder: (_) => [
                          for (final value in ['首项', '当前', '禁用', '末项'])
                            PopupMenuItem<String>(
                              height: 35,
                              value: value,
                              enabled: value != '禁用',
                              onTap: () => tapped.add(value),
                              child: Text(value),
                            ),
                        ],
                        onSelected: selected.add,
                        child: Text(label),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      void expectFocus(String text) {
        final focus = FocusManager.instance.primaryFocus!;
        expect(
          find.descendant(
            of: find.byWidget(focus.context!.widget),
            matching: find.text(text),
          ),
          findsOneWidget,
        );
      }

      await tester.pumpAndSettle();
      await press(.arrowDown);
      for (final label in labels) {
        expectFocus(label);
        final button = FocusManager.instance.primaryFocus!;
        await press(.select);
        final startsOnFirst = label == '翻译' || label == '画质';
        if (startsOnFirst) {
          expectFocus('首项');
          await press(.arrowDown);
        }
        expectFocus('当前');
        await press(.arrowDown);
        expectFocus('末项');
        await press(.arrowUp);
        expectFocus('当前');
        await press(.arrowUp);
        expectFocus('首项');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(selected, ['首项']);
        expect(tapped, ['首项']);
        expect(find.text('首项'), findsNothing);
        expect(button.hasPrimaryFocus, isTrue);
        await press(.enter);
        if (startsOnFirst) await press(.arrowDown);
        await press(.arrowDown);
        expectFocus('末项');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(button.hasPrimaryFocus, isTrue);
        await press(.select);
        await tester.sendKeyEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        );
        await tester.pumpAndSettle();
        expect(button.hasPrimaryFocus, isTrue);
        expect(selected, ['首项']);
        expect(tapped, ['首项']);
        selected.clear();
        tapped.clear();
        if (label != labels.last) await press(.arrowRight);
      }
      expect(controller.toggles, 0);
      expect(controller.seeks, isEmpty);
      expect(controller.pops, isEmpty);
    },
  );

  testWidgets('mobile speed menu keeps pointer selection', (tester) async {
    isTelevision = false;
    final speeds = <double>[];
    final button = PlayerPopupMenuButton<double>(
      tooltip: '倍速',
      initialValue: 1.0,
      itemBuilder: (_) => [
        for (final speed in [1.0, 1.5])
          PopupMenuItem<double>(
            value: speed,
            onTap: () => speeds.add(speed),
            child: Text('${speed}X'),
          ),
      ],
      child: const Text('倍速'),
    );
    expect(button.requestFocus, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(child: Center(child: button)),
      ),
    );
    await tester.tap(find.text('倍速'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5X'));
    await tester.pumpAndSettle();
    expect(speeds, [1.5]);
    expect(find.text('1.5X'), findsNothing);
  });

  testWidgets('arrows reach both bars and the separate zoom button', (
    tester,
  ) async {
    final controller = _Controller();
    final animation = AnimationController(vsync: tester);
    addTearDown(animation.dispose);
    const topIcon = SizedBox(key: ValueKey('top button'));
    const menuIcon = SizedBox(key: ValueKey('menu button'));
    const shareIcon = SizedBox(key: ValueKey('share button'));
    const bottomIcon = SizedBox(key: ValueKey('bottom button'));
    Widget bar(bool top) => AppBarAni(
      controller: animation,
      isTop: top,
      isFullScreen: true,
      removeSafeArea: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ComBtn(
                  onTap: () {},
                  width: 42,
                  icon: top ? topIcon : bottomIcon,
                ),
                if (top) ...[
                  const Spacer(),
                  ComBtn(onTap: () {}, width: 42, icon: menuIcon),
                ],
              ],
            ),
            if (top)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ComBtn(onTap: () {}, width: 42, icon: shareIcon),
                  const SizedBox(width: kMinInteractiveDimension + 16),
                ],
              ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TvPlayerFocus(
          controller: controller,
          canPop: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Obx(
                () => TvViewportControls(
                  visible: controller.showControls.value,
                  onZoom: (_) {},
                  onPan: (_) {},
                  onReset: () {},
                  child: const SizedBox.expand(),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [bar(true), bar(false)],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final surface = FocusManager.instance.primaryFocus!;
    final zoom = find.byTooltip('画面缩放与平移');
    expect(zoom, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.byWidget(topIcon))).hasPrimaryFocus,
      isTrue,
    );
    expect(zoom, findsOneWidget);
    controller.controls = false;
    await tester.pumpAndSettle();
    expect(zoom, findsNothing);
    expect(tester.getRect(find.byWidget(topIcon)).top, 12);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.byWidget(menuIcon))).hasPrimaryFocus,
      isTrue,
    );
    expect(zoom, findsOneWidget);
    final playerRect = tester.getRect(find.byType(TvPlayerFocus));
    final zoomRect = tester.getRect(find.byType(IconButton));
    expect(zoomRect.top - playerRect.top, 68);
    expect(playerRect.right - zoomRect.right, 12);
    for (final button in find.byType(ComBtn).evaluate()) {
      expect(
        tester.getRect(find.byWidget(button.widget)).overlaps(zoomRect),
        isFalse,
      );
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byTooltip('放大'), findsOneWidget);
    expect(controller.seeks, isEmpty);
    expect(controller.toggles, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip('放大'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(surface.hasPrimaryFocus, isTrue);
    expect(zoom, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.byWidget(bottomIcon))).hasPrimaryFocus,
      isTrue,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(surface.hasPrimaryFocus, isTrue);
    expect(controller.pops, isEmpty);
    await tester.binding.handlePopRoute();
    expect(controller.pops, [false]);
  });

  testWidgets('shared button repeat does not activate twice', (tester) async {
    var taps = 0;
    const icon = SizedBox(key: ValueKey('control'));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ComBtn(onTap: () => taps++, icon: icon),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      Focus.of(tester.element(find.byWidget(icon))).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    expect(taps, 1);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    final afterRepeat = taps;
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(afterRepeat, 1, reason: 'The repeat must not invoke the action.');
    expect(taps, 1);
  });

  testWidgets('focused player button handles select and enter locally', (
    tester,
  ) async {
    final controller = _Controller();
    var starts = 0;
    var taps = 0;
    const icon = SizedBox(key: ValueKey('child button'));
    await tester.pumpWidget(
      MaterialApp(
        home: TvPlayerFocus(
          controller: controller,
          startPlayback: () => starts++,
          child: Center(
            child: ComBtn(onTap: () => taps++, icon: icon),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPause);
    expect(starts, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(starts, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      Focus.of(tester.element(find.byWidget(icon))).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 2);
    expect(starts, 1);
    expect(controller.toggles, 0);
  });

  testWidgets(
    'mobile button retains pointer activation without a TV focus stop',
    (tester) async {
      isTelevision = false;
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: ComBtn(onTap: () => taps++, icon: const SizedBox()),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(ComBtn),
          matching: find.byType(FocusableActionDetector),
        ),
        findsNothing,
      );
      await tester.tap(find.byType(ComBtn));
      expect(taps, 1);
    },
  );

  testWidgets('remote controls toggle once, clamp seeks and preserve pause', (
    tester,
  ) async {
    final controller = _Controller();
    final state = controller.videoPlayerController.state;
    await tester.pumpWidget(
      MaterialApp(
        home: TvPlayerFocus(
          controller: controller,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(controller.toggles, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlay);
    expect(controller.toggles, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPause);
    expect(state.playing, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(controller.seeks, [
      Duration.zero,
      const Duration(seconds: 8),
      state.duration,
    ]);
    expect(state.playing, isFalse);
    controller.isLive = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    expect(controller.seeks, hasLength(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(state.playing, isTrue);
  });
}
