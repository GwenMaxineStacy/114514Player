import 'package:PiliPlus/plugin/pl_player/playback.dart';

import 'dart:async';

import 'package:PiliPlus/common/widgets/image_viewer/tv_viewport_controls.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, Member, ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/main/view.dart' show TvExitConfirmation;
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/reply/controller.dart';
import 'package:PiliPlus/pages/video/reply/view.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/pages/video/widgets/tv_video_detail_focus.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart'
    show PlayerPopupMenuButton;
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:PiliPlus/utils/tv_focus_outline.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/rendering.dart' show MatrixUtils, RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart' show Hive;
import 'package:material_ui/material_ui.dart';

class _Player extends Fake implements Playback {
  @override
  final state = PlaybackState(
    position: const Duration(seconds: 4),
    duration: const Duration(seconds: 12),
  );
}

class _Controller extends Fake implements PlPlayerController {
  final endActions = <TvQueue, TvEndAction>{};
  @override
  TvEndAction tvEndAction(TvQueue queue) =>
      endActions[queue] ?? queue.resolve(null, playRepeat, false);
  @override
  PlayRepeat repeatFor(TvQueue queue) => tvEndAction(queue).repeat;
  @override
  void setTvEndAction(TvQueue queue, TvEndAction action) =>
      endActions[queue] = action;
  @override
  PlayRepeat playRepeat = .listOrder;
  @override
  void setPlayRepeat(PlayRepeat type) => playRepeat = type;
  @override
  final enableShowDanmaku = RxBool(true);
  @override
  double get playbackSpeed => 1;
  @override
  List<double> speedList = [1, 1.5];
  @override
  final tvResumePosition = ValueNotifier<Duration?>(null);
  @override
  final isFullScreen = RxBool(false);
  @override
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    isFullScreen.value = status;
  }

  @override
  DataSource dataSource = NetworkSource(
    videoSource: 'video',
    audioSource: null,
  );
  @override
  final _Player videoPlayerController = _Player();
  @override
  bool isLive = false;
  @override
  final fastForBackwardDuration = const Duration(seconds: 8);
  @override
  final showControls = RxBool(false);
  @override
  final isSeeking = RxBool(false);
  @override
  set controls(bool visible) => showControls.value = visible;

  final pops = <bool>[];
  @override
  void onPopInvokedWithResult(bool didPop, Object? result) => pops.add(didPop);

  int toggles = 0;
  final seeks = <Duration>[];
  final playRequests = <bool>[];
  @override
  int get positionInMilliseconds =>
      videoPlayerController.state.position.inMilliseconds;

  @override
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    playRequests.add(repeat);
  }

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

class _Intro extends Fake implements UgcIntroController {
  @override
  TvQueue get tvQueue => .parts;
  @override
  int? get seasonCid => null;
  @override
  final onStart = InternalFinalCallback<void>(callback: () {});
  @override
  final onDelete = InternalFinalCallback<void>(callback: () {});
  @override
  final videoDetail = Rx(VideoDetailData());
  @override
  final hasLike = RxBool(false);
}

class _Replies extends VideoReplyController {
  _Replies() : super(heroTag: 'tv-replies');

  ReplyInfo? opened;

  @override
  void replyReply(ReplyInfo replyItem, int? id) => opened = replyItem;

  @override
  Future<void> onReload() async {}
}

class _Detail extends Fake implements VideoDetailController {
  _Detail(TickerProvider vsync) {
    toolbarAnimCtr = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 100),
    );
    addTearDown(toolbarAnimCtr.dispose);
  }

  @override
  late final AnimationController toolbarAnimCtr;

  @override
  VoidCallback? onShowSettingSheet;
  @override
  int? epId;
  @override
  final cover = RxString('');
  @override
  late VideoItem firstVideo = data.dash!.video!.first;
  @override
  final List<int> highlightPositions = [];
  @override
  bool isFileSource = false;
  @override
  bool get isUgc => true;
  @override
  bool isPlayAll = false;
  @override
  final cid = RxInt(2);
  @override
  final currentVideoQa = Rxn<VideoQuality>(VideoQuality.high1080);
  @override
  AudioQuality? currentAudioQa = AudioQuality.k192;
  @override
  VideoDecodeFormatType currentDecodeFormats = .AVC;
  @override
  final languages = Rxn<List<LanguageItem>>();
  @override
  final currLang = Rxn<String>();
  @override
  void setLanguage(String language) => currLang.value = language;
  @override
  final tvSecondarySubtitleIndex = RxInt(0);
  @override
  Future<void> setSecondarySubtitle(int index) async =>
      tvSecondarySubtitleIndex.value = index;
  @override
  final subtitles = RxList<Subtitle>();
  @override
  final vttSubtitlesIndex = RxInt(0);
  @override
  final vttSubtitles = <int, SubtitleData>{};
  @override
  Future<void> setSubtitle(int index) async => vttSubtitlesIndex.value = index;
  @override
  PlayUrlModel data = PlayUrlModel(
    dash: Dash(
      video: [
        for (final quality in [VideoQuality.high1080, VideoQuality.high720])
          for (final codec in ['avc1', 'hev1'])
            VideoItem(
              id: quality.code,
              quality: quality,
              codecs: codec,
              baseUrl: 'https://example.org/video',
            ),
      ],
      audio: [
        for (final id in [30280, 30216])
          AudioItem.fromJson({
            'id': id,
            'baseUrl': 'https://example.org/audio',
          }),
      ],
    ),
  );
}

void _setTvSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.reply = null;
  });
  tearDownAll(Hive.close);

  late bool previousTv;
  setUp(() {
    previousTv = isTelevision;
    isTelevision = true;
  });
  tearDown(() => isTelevision = previousTv);

  testWidgets('TV root accepts immediate double back and resets', (
    tester,
  ) async {
    final exit = TvExitConfirmation();
    expect(exit.confirm(), isFalse);
    expect(exit.confirm(), isTrue);
    expect(exit.confirm(), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(exit.confirm(), isFalse);
    exit.reset();
    expect(exit.confirm(), isFalse);
    expect(exit.confirm(), isTrue);
  });

  Future<NavigatorState> openVideo(
    WidgetTester tester,
    _Controller controller, {
    bool Function()? undoSkip,
    bool nested = false,
  }) async {
    await tester.pumpWidget(const MaterialApp(home: Text('列表')));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    if (nested) {
      navigator.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/videoV'),
          builder: (_) => const Text('上一条视频'),
        ),
      );
      await tester.pumpAndSettle();
    }
    navigator.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/videoV'),
        builder: (_) => TvVideoBackScope(
          controller: controller,
          undoSkip: undoSkip,
          child: const Text('视频'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return navigator;
  }

  testWidgets('resume consumes back before the sidebar closes', (tester) async {
    final controller = _Controller();
    final navigator = await openVideo(tester, controller);
    controller.tvResumePosition.value = const Duration(minutes: 1);
    await tester.pump();
    expect(find.text('已续播至 01:00 · 按返回键从头播放'), findsOneWidget);
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(controller.seeks, [Duration.zero]);
    expect(controller.isFullScreen.value, isFalse);
    expect(find.textContaining('已续播至'), findsNothing);
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(controller.isFullScreen.value, isTrue);
    expect(controller.pops, isEmpty);
    expect(find.textContaining('再按一次'), findsNothing);
    await navigator.maybePop();
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(controller.pops, [true]);
    expect(find.text('列表'), findsOneWidget);
  });

  testWidgets('preview cancels first and exit confirmation expires', (
    tester,
  ) async {
    final controller = _Controller();
    controller.isFullScreen.value = true;
    final navigator = await openVideo(tester, controller);
    controller.tvResumePosition.value = const Duration(minutes: 2);
    await tester.pump(const Duration(seconds: 5));
    expect(find.textContaining('已续播至'), findsNothing);
    controller.isSeeking.value = true;
    controller.controls = true;
    await navigator.maybePop();
    expect(controller.isSeeking.value, isFalse);
    expect(controller.showControls.value, isFalse);
    expect(controller.isFullScreen.value, isTrue);
    expect(controller.seeks, isEmpty);
    await navigator.maybePop();
    await tester.pump();
    expect(controller.isFullScreen.value, isTrue);
    expect(controller.pops, isEmpty);
    expect(find.text('再按一次返回键退出视频'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('再按一次'), findsNothing);
    await navigator.maybePop();
    expect(controller.pops, isEmpty);
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(controller.pops, [true]);
  });

  testWidgets(
    'immediate double back returns to the previous video before the list',
    (tester) async {
      final controller = _Controller();
      controller.isFullScreen.value = true;
      final navigator = await openVideo(tester, controller, nested: true);
      controller.tvResumePosition.value = const Duration(minutes: 1);
      await navigator.maybePop();
      expect(controller.seeks, [Duration.zero]);
      await navigator.maybePop();
      expect(controller.isFullScreen.value, isTrue);
      expect(controller.pops, isEmpty);
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('上一条视频'), findsOneWidget);
      expect(controller.pops, [true]);
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('列表'), findsOneWidget);
    },
  );

  testWidgets('sheets and skip undo consume back before video exit', (
    tester,
  ) async {
    final controller = _Controller()..isFullScreen.value = true;
    var undo = true;
    final navigator = await openVideo(
      tester,
      controller,
      undoSkip: () {
        if (!undo) return false;
        undo = false;
        return true;
      },
    );
    final route = ModalRoute.of(tester.element(find.text('视频')))!
      ..addLocalHistoryEntry(LocalHistoryEntry());
    await tester.pump();
    await navigator.maybePop();
    await tester.pump();
    expect(route.willHandlePopInternally, isFalse);
    expect(undo, isTrue);
    await navigator.maybePop();
    await tester.pump();
    expect(undo, isFalse);
    expect(find.textContaining('再按一次'), findsNothing);
    await navigator.maybePop();
    await tester.pump();
    expect(controller.isFullScreen.value, isTrue);
    expect(find.textContaining('再按一次'), findsOneWidget);
    undo = true;
    await navigator.maybePop();
    await tester.pump();
    expect(find.textContaining('再按一次'), findsNothing);
    expect(controller.pops, isEmpty);
  });

  testWidgets('opening a menu cancels pending exit', (tester) async {
    final controller = _Controller()..isFullScreen.value = true;
    final navigator = await openVideo(tester, controller);
    await navigator.maybePop();
    await tester.pump();
    expect(controller.isFullScreen.value, isTrue);
    expect(find.textContaining('再按一次'), findsOneWidget);
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('视频')),
        builder: (_) => const Dialog(child: Text('播放菜单')),
      ),
    );
    await tester.pumpAndSettle();
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.textContaining('再按一次'), findsNothing);
    await navigator.maybePop();
    expect(controller.pops, isEmpty);
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(controller.pops, [true]);
    expect(find.text('列表'), findsOneWidget);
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
      final rect = Rect.fromLTWH(x, 20, 80, 32).deflate(1.5);
      expect(
        tester.renderObject(overlay),
        paints..rrect(
          rrect: RRect.fromRectAndRadius(rect, const Radius.circular(11)),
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

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.byWidget(icon))).hasPrimaryFocus,
        isTrue,
      );
      expect(overlay, paintsExactlyCountTimes(#drawRRect, 1));
      final button = tester
          .getRect(find.byType(ComBtn))
          .shift(-tester.getTopLeft(outline));
      expect(
        overlay,
        paints..rrect(
          color: const Color(0xFFFFFFFF),
          style: PaintingStyle.stroke,
          rrect: RRect.fromRectAndRadius(
            button.deflate(1.5),
            const Radius.circular(11),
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
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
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
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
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
    _setTvSize(tester);
    final key = GlobalKey<TvVideoDetailTabsState>();
    final tabs = TabController(
      length: 3,
      vsync: const TestVSync(),
      animationDuration: Duration.zero,
    );
    addTearDown(tabs.dispose);
    var selected = -1;
    var cardMenus = 0;
    var fullScreenRequests = 0;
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
                  child: ExcludeFocus(
                    child: TvPlayerFocus(
                      controller: _Controller(),
                      externalBack: true,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                Expanded(
                  child: TvVideoDetailTabs(
                    key: key,
                    onEnterFullScreen: () => fullScreenRequests++,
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
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(
                                  onPressed: () => selected = index,
                                  child: Text('content $index'),
                                ),
                                TextButton(
                                  onPressed: () {},
                                  child: Text('second $index'),
                                ),
                              ],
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
    expect(Focus.of(tester.element(find.text('相关视频'))).hasFocus, isTrue);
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
    await press(.arrowRight);
    expect(Focus.of(tester.element(find.text('second 2'))).hasFocus, isTrue);
    await press(.arrowLeft);
    expect(Focus.of(tester.element(find.text('content 2'))).hasFocus, isTrue);
    expect(fullScreenRequests, 0);
    await press(.contextMenu);
    expect(cardMenus, 0);
    itemAction!();
    expect(cardMenus, 1);
    await press(.arrowLeft);
    await press(.arrowUp);
    expect(tabs.index, 1);
    await press(.enter);
    await press(.arrowLeft);
    expect(fullScreenRequests, 0);
    await press(.arrowLeft);
    expect(fullScreenRequests, 1);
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

  testWidgets('the comments tab navigates visible whole cards and their menu', (
    tester,
  ) async {
    _setTvSize(tester);
    final limit = ReplyItemGrpc.replyLengthLimit;
    ReplyItemGrpc.replyLengthLimit = null;
    addTearDown(() => ReplyItemGrpc.replyLengthLimit = limit);
    final items = List.generate(
      18,
      (index) => ReplyInfo(
        id: Int64(index + 1),
        member: Member(name: '用户$index'),
        content: Content(message: index == 0 ? '长评论\n' * 46 : '内容$index'),
      ),
    );
    final replies = _Replies()
      ..isEnd = true
      ..loadingState.value = Success(items);
    Get.put<VideoReplyController>(replies, tag: replies.heroTag);
    addTearDown(Get.reset);
    final tabs = TabController(
      length: 2,
      vsync: const TestVSync(),
      animationDuration: Duration.zero,
    );
    addTearDown(tabs.dispose);
    final key = GlobalKey<TvVideoDetailTabsState>();
    await tester.pumpWidget(
      GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(navigationMode: .directional),
          child: child!,
        ),
        home: Material(
          child: TvVideoDetailFocus(
            fullScreen: false,
            onMenu: (action) {
              final context = key.currentContext!;
              showDialog<void>(
                context: context,
                builder: (dialog) => SimpleDialog(
                  children: [
                    if (action != null)
                      ListTile(
                        autofocus: true,
                        title: const Text('当前项操作'),
                        onTap: () {
                          Navigator.pop(dialog);
                          action();
                        },
                      ),
                    ...VideoReplyPanel.tvMenuEntries(
                      context,
                      replies,
                      () => key.currentState!.focusTab(1),
                    ),
                  ],
                ),
              );
            },
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 365,
                child: TvVideoDetailTabs(
                  key: key,
                  controller: tabs,
                  tabs: const [
                    Tab(text: '相关视频'),
                    Tab(text: '评论'),
                  ],
                  children: [
                    const SizedBox.expand(),
                    VideoReplyPanel(heroTag: replies.heroTag, isNested: false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    key.currentState!.focusTab(1);
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Finder card(int index) => find.byWidgetPredicate(
      (widget) => widget is ReplyItemGrpc && widget.replyItem == items[index],
    );
    void expectCard(int index) {
      final rect = tester.getRect(card(index));
      expect(primaryFocus!.rect, rect, reason: '评论 $index');
      expect(
        rect.overlaps(tester.getRect(find.byType(VideoReplyPanel))),
        isTrue,
      );
    }

    expect(tester.getSize(card(0)).height, greaterThan(1080));
    expect(find.byType(FloatingActionButton), findsNothing);
    await press(.arrowRight);
    expectCard(0);
    expect(replies.scrollController.offset, 0);
    await press(.arrowRight);
    expectCard(0);
    await press(.arrowUp);
    expectCard(0);
    await press(.enter);
    expect(replies.opened, same(items.first));
    await press(.contextMenu);
    expect(find.text('发表评论'), findsOneWidget);
    expect(find.text('按时间排序'), findsOneWidget);
    await press(.enter);
    expect(Focus.of(tester.element(find.text('回复'))).hasFocus, isTrue);
    expect(find.text('复制全部'), findsOneWidget);
    for (final label in ['点踩', '点赞']) {
      await press(.arrowRight);
      final icon = find.byWidgetPredicate(
        (widget) => widget is Icon && widget.semanticLabel == label,
      );
      expect(Focus.of(tester.element(icon)).hasFocus, isTrue, reason: label);
    }
    await press(.escape);
    expectCard(0);
    for (
      var step = 0;
      step < 5 && tester.getRect(card(0)).bottom > 540;
      step++
    ) {
      await press(.arrowDown);
      expectCard(0);
    }
    for (var index = 1; index <= 8; index++) {
      await press(.arrowDown);
      expectCard(index);
    }
    await press(.arrowUp);
    expectCard(7);
    await press(.arrowLeft);
    expect(Focus.of(tester.element(find.text('评论'))).hasFocus, isTrue);
    final first = tester
        .widgetList<ReplyItemGrpc>(find.byType(ReplyItemGrpc))
        .where((item) => tester.getRect(find.byWidget(item)).bottom > 0)
        .first;
    final offset = replies.scrollController.offset;
    await press(.arrowRight);
    expectCard(items.indexOf(first.replyItem));
    expect(replies.scrollController.offset, offset);
    for (var index = items.indexOf(first.replyItem) - 1; index >= 0; index--) {
      await press(.arrowUp);
      expectCard(index);
    }
    expect(tester.getRect(card(0)).bottom, closeTo(540, 0.01));
    await press(.arrowLeft);
    await press(.arrowRight);
    expectCard(0);
    expect(tester.getRect(card(0)).bottom, closeTo(540, 0.01));
    for (var index = 1; index < items.length; index++) {
      await press(.arrowDown);
      expectCard(index);
    }
    await press(.arrowDown);
    expectCard(items.length - 1);
    await press(.select);
    expect(replies.opened, same(items.last));
    await press(.contextMenu);
    await press(.arrowDown);
    await press(.arrowDown);
    await press(.enter);
    expect(replies.sortType.value.desc, '最新评论');
    expect(Focus.of(tester.element(find.text('评论'))).hasFocus, isTrue);
  });

  for (final (quality, height, fps, label) in [
    (VideoQuality.dolbyVision, 1080, 24, '1080P 杜比视界 24帧'),
    (VideoQuality.dolbyVision, 2160, 60, '4K 杜比视界 60帧'),
    (VideoQuality.hdrVivid, 1080, 60, '1080P HDR Vivid 60帧'),
    (VideoQuality.hdrVivid, 2160, 50, '4K HDR Vivid 50帧'),
  ]) {
    testWidgets('TV playback menu fits $label', (tester) async {
      _setTvSize(tester);
      const tag = 'tv-quality-menu';
      final intro = Get.put<UgcIntroController>(_Intro(), tag: tag);
      addTearDown(Get.reset);
      final header = GlobalKey<HeaderControlState>();
      final track = VideoItem(
        id: quality.code,
        quality: quality,
        width: height * 16 ~/ 9,
        height: height,
        frameRate: '$fps',
        codecs: quality == VideoQuality.dolbyVision ? 'dvh1' : 'hev1',
        baseUrl: 'https://example.org/video',
      );
      final detail = _Detail(tester)
        ..firstVideo = track
        ..currentVideoQa.value = quality;
      detail.data.dash!.video!.add(track);
      VideoUtils.prepareTvDash(detail.data, [.HEVC, .AVC]);
      await tester.pumpWidget(
        GetMaterialApp(
          home: HeaderControl(
            key: header,
            controller: _Controller(),
            heroTag: tag,
            videoDetailCtr: detail,
          ),
        ),
      );
      Future<void> openMenu() async {
        header.currentState!.showTvMenu([
          TvVideoDetailFocus.sidebarMenuItem(fullScreen: true, onTap: () {}),
        ]);
        await tester.pumpAndSettle();
        expect(Focus.of(tester.element(find.text('侧边栏'))).hasFocus, isTrue);
      }

      final title = find.text('画质');
      final row = find.ancestor(of: title, matching: find.byType(ListTile));
      final value = find.descendant(of: row, matching: find.text(label));
      // The middle column spans x=220..420 in the 640×360 Hisense capture.
      void checkLabel(bool focused) {
        final tile = tester.getRect(row);
        expect(tile.left / 1.5, closeTo(220, 1));
        expect(tile.right / 1.5, closeTo(420, 1));
        expect(Focus.of(tester.element(title)).hasFocus, focused);
        expect(value.hitTestable(), findsOneWidget);
        final text = tester.renderObject<RenderParagraph>(value);
        expect(text.didExceedMaxLines, isFalse);
        expect(text.maxLines, 1);
        // Include the FittedBox transform when checking the painted bounds.
        final bounds = MatrixUtils.transformRect(
          text.getTransformTo(null),
          Offset.zero & text.size,
        );
        final slot = tester.getRect(
          find.ancestor(of: value, matching: find.byType(FittedBox)),
        );
        expect(bounds.width, greaterThan(0));
        expect(bounds.height, greaterThan(0));
        expect(bounds.left, greaterThanOrEqualTo(tester.getRect(title).right));
        expect(bounds.intersect(slot.inflate(0.01)), bounds);
        expect(bounds.intersect(tile), bounds);
        debugPrint(
          '$label focused=$focused tile=$tile slot=$slot '
          'painted=$bounds scale=${bounds.width / text.size.width}',
        );
      }

      await openMenu();
      checkLabel(false);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      intro.videoDetail.value.owner = Owner(mid: 1, name: '视频作者');
      await openMenu();
      checkLabel(false);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      checkLabel(true);
      expect(tester.getRect(row).center.dy / 1.5, closeTo(108, 1));
    });
  }

  testWidgets(
    'playback menu scrolls settings and keeps detail tabs in the sidebar',
    (
      tester,
    ) async {
      _setTvSize(tester);
      const tag = 'tv-menu';
      final intro = Get.put<UgcIntroController>(_Intro(), tag: tag);
      addTearDown(Get.reset);
      intro.videoDetail.value
        ..owner = Owner(mid: 1, name: '视频作者')
        ..pages = [Part(cid: 1), Part(cid: 2), Part(cid: 3)];
      final header = GlobalKey<HeaderControlState>();
      final detail = _Detail(tester);
      VideoUtils.prepareTvDash(detail.data, [.AVC, .HEVC]);
      detail.subtitles.addAll([
        Subtitle(id: 1, lan: 'en'),
        Subtitle(id: 2, lan: 'zh', lanDoc: '简体中文', subtitleUrl: 'sub'),
      ]);
      const labels = ['相关视频', '评论', '简介', '播放列表'];
      final key = GlobalKey<TvVideoDetailTabsState>();
      final tabs = TabController(
        length: labels.length,
        vsync: const TestVSync(),
        animationDuration: Duration.zero,
      );
      addTearDown(tabs.dispose);
      final player = _Controller();
      var fullScreen = true;
      await tester.pumpWidget(
        GetMaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: .directional),
            child: child!,
          ),
          home: StatefulBuilder(
            builder: (context, setState) {
              Future<void> changeMode(bool value) async {
                setState(() => fullScreen = value);
              }

              return Material(
                child: TvVideoDetailFocus(
                  fullScreen: fullScreen,
                  onMenu: (itemMenu) => header.currentState!.showTvMenu([
                    TvVideoDetailFocus.sidebarMenuItem(
                      fullScreen: fullScreen,
                      onTap: () {
                        Navigator.pop(context);
                        changeMode(!fullScreen);
                      },
                    ),
                    if (itemMenu != null)
                      ListTile(
                        dense: true,
                        title: const Text('当前项操作'),
                        onTap: itemMenu,
                      ),
                  ]),
                  child: Row(
                    children: [
                      HeaderControl(
                        key: header,
                        controller: player,
                        heroTag: tag,
                        videoDetailCtr: detail,
                      ),
                      Expanded(
                        child: ExcludeFocus(
                          excluding: !fullScreen,
                          child: TvPlayerFocus(
                            controller: player,
                            externalBack: true,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                      ExcludeFocus(
                        excluding: fullScreen,
                        child: Offstage(
                          offstage: fullScreen,
                          child: SizedBox(
                            width: 360,
                            child: TvVideoDetailTabs(
                              key: key,
                              onEnterFullScreen: () => changeMode(true),
                              controller: tabs,
                              tabs: [
                                for (final label in labels) Tab(text: label),
                              ],
                              children: [
                                for (final label in labels)
                                  TvContextMenu(
                                    openMenu: () {},
                                    child: Center(
                                      child: TextButton(
                                        onPressed: () {},
                                        child: Text('$label内容'),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      Future<void> openSidebar() async {
        await press(.contextMenu);
        for (final label in [...labels, '更多设置']) {
          expect(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text(label),
            ),
            findsNothing,
          );
        }
        expect(Focus.of(tester.element(find.text('侧边栏'))).hasFocus, isTrue);
        await press(.enter);
        expect(find.byType(Dialog), findsNothing);
      }

      void expectTab(int index) {
        expect(fullScreen, isFalse);
        expect(tabs.index, index);
        final label = labels[index];
        expect(find.text('$label内容').hitTestable(), findsOneWidget);
        expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
      }

      void expectVisibleRow(String label) {
        final row = find.widgetWithText(ListTile, label);
        final scroll = find.ancestor(
          of: row,
          matching: find.byType(SingleChildScrollView),
        );
        final bounds = tester.getRect(scroll);
        final rect = tester.getRect(row);
        expect(
          rect.top,
          greaterThanOrEqualTo(bounds.top - 0.01),
          reason: label,
        );
        expect(
          rect.bottom,
          lessThanOrEqualTo(bounds.bottom + 0.01),
          reason: label,
        );
      }

      expect(primaryFocus!.context!.widget, isA<TvPlaybackSurface>());
      await openSidebar();
      expectTab(0);
      for (var i = 1; i < labels.length; i++) {
        await press(.arrowDown);
        expectTab(i);
      }
      await press(.arrowRight);
      expect(Focus.of(tester.element(find.text('播放列表内容'))).hasFocus, isTrue);
      await press(.contextMenu);
      for (final label in ['当前项操作', '上一集', '下一集']) {
        await press(.arrowDown);
        final entry = find.descendant(
          of: find.byType(Dialog),
          matching: find.text(label),
        );
        expect(Focus.of(tester.element(entry)).hasFocus, isTrue, reason: label);
        expect(entry.hitTestable(), findsOneWidget);
      }
      expectVisibleRow('下一集');
      await press(.escape);
      expect(Focus.of(tester.element(find.text('播放列表内容'))).hasFocus, isTrue);
      await press(.arrowLeft);
      await press(.arrowUp);
      await press(.arrowUp);
      expectTab(1);
      await press(.arrowLeft);
      expect(fullScreen, isTrue);
      expect(primaryFocus!.context!.widget, isA<TvPlaybackSurface>());
      await openSidebar();
      expectTab(1);
      await press(.contextMenu);
      for (final label in ['上一集', '下一集', '从头播放', '播完后']) {
        await press(.arrowDown);
        expect(
          Focus.of(tester.element(find.text(label))).hasFocus,
          isTrue,
          reason: label,
        );
      }
      await press(.enter);
      expect(find.text('播完后 · 分别设置'), findsOneWidget);
      await press(.enter);
      expect(find.text('暂停，退出全屏'), findsOneWidget);
      await press(.arrowUp);
      await press(.arrowUp);
      await press(.enter);
      expect(player.tvEndAction(.parts), TvEndAction.exit);
      expect(player.tvEndAction(.playlist), TvEndAction.next);
      expect(player.tvEndAction(.related), TvEndAction.stay);
      player.endActions.clear();
      await press(.contextMenu);
      for (final label in ['上一集', '下一集', '从头播放']) {
        await press(.arrowDown);
        expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
      }
      await press(.enter);
      expect(player.playRequests, [true]);
      final mediaState = player.videoPlayerController.state;
      final originalDuration = mediaState.duration;
      mediaState.duration = const Duration(minutes: 1);
      detail.highlightPositions.addAll([12000, 45000]);
      await press(.contextMenu);
      for (var step = 0; step < 4; step++) {
        await press(.arrowDown);
      }
      expect(Focus.of(tester.element(find.text('跳到精彩位置'))).hasFocus, isTrue);
      await press(.enter);
      await press(.arrowDown);
      await press(.enter);
      expect(player.seeks, [const Duration(seconds: 45)]);
      expect(player.playRequests, [true, false]);
      mediaState.duration = originalDuration;
      detail.highlightPositions.clear();
      final originalSpeeds = player.speedList;
      player.speedList = [for (var i = 1; i <= 20; i++) i / 20];
      await press(.contextMenu);
      await press(.arrowRight);
      await press(.arrowDown);
      expect(Focus.of(tester.element(find.text('倍速'))).hasFocus, isTrue);
      await press(.enter);
      expect(Focus.of(tester.element(find.text('1.0×'))).hasFocus, isTrue);
      expect(find.text('1.0×').hitTestable(), findsOneWidget);
      expectVisibleRow('1.0×');
      await press(.arrowUp);
      expect(Focus.of(tester.element(find.text('0.95×'))).hasFocus, isTrue);
      expectVisibleRow('0.95×');
      await press(.escape);
      player.speedList = originalSpeeds;
      await press(.contextMenu);
      await press(.arrowRight);
      expect(Focus.of(tester.element(find.text('画质'))).hasFocus, isTrue);
      for (final label in [
        '倍速',
        '音质',
        '解码格式',
        '字幕',
        '播放信息',
        '重载视频',
        'CDN 设置',
        '字幕设置',
        '加载字幕',
        '保存字幕',
        '播放地址',
      ]) {
        await press(.arrowDown);
        expect(
          Focus.of(tester.element(find.text(label))).hasFocus,
          isTrue,
          reason: label,
        );
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      await press(.arrowDown);
      expect(Focus.of(tester.element(find.text('播放地址'))).hasFocus, isTrue);
      expectVisibleRow('播放地址');
      await press(.arrowRight);
      for (var step = 0; step < 9; step++) {
        if (Focus.of(tester.element(find.text('举报'))).hasFocus) break;
        await press(.arrowDown);
      }
      await press(.arrowDown);
      expect(Focus.of(tester.element(find.text('举报'))).hasFocus, isTrue);
      expectVisibleRow('举报');
      expect(find.text('192K'), findsOneWidget);
      expect(find.text('关'), findsOneWidget);
      await press(.escape);
      await press(.contextMenu);
      await press(.arrowRight);
      for (var step = 0; step < 4; step++) {
        await press(.arrowDown);
      }
      expect(Focus.of(tester.element(find.text('字幕'))).hasFocus, isTrue);
      await press(.enter);
      expect(find.text('en'), findsNothing);
      expect(Focus.of(tester.element(find.text('关闭字幕'))).hasFocus, isTrue);
      await press(.arrowDown);
      await press(.enter);
      expect(detail.vttSubtitlesIndex.value, 2);
      await press(.contextMenu);
      expect(find.text('简体中文'), findsOneWidget);
      expect(find.text('双语字幕'), findsNothing);
      expect(find.text('AI 配音'), findsNothing);
      await press(.escape);

      Future<void> openTrack(String label, int steps, String current) async {
        await press(.contextMenu);
        await press(.arrowRight);
        for (var step = 0; step < steps; step++) {
          await press(.arrowDown);
        }
        expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
        await press(.enter);
        expect(Focus.of(tester.element(find.text(current))).hasFocus, isTrue);
      }

      detail.languages.value = [
        LanguageItem(lang: '', title: '无效语言'),
        LanguageItem.fromJson({
          'lang': 'en',
          'title': '英语',
          'production_type': 2,
        }),
        LanguageItem(lang: 'ja', title: '日语'),
      ];
      await openTrack('AI 配音', 4, '原声');
      expect(find.text('无效语言'), findsNothing);
      expect(find.text('日语'), findsOneWidget);
      await press(.arrowDown);
      await press(.enter);
      expect(detail.currLang.value, 'en');
      await openTrack('AI 配音', 4, '英语（AI）');
      await press(.arrowUp);
      await press(.enter);
      expect(detail.currLang.value, '');

      detail.subtitles.add(
        Subtitle(id: 3, lan: 'ja', lanDoc: '日文', subtitleUrl: 'sub-ja'),
      );
      await openTrack('双语字幕', 6, '关闭双语字幕');
      expect(find.text('en'), findsNothing);
      expect(find.text('简体中文'), findsNothing);
      await press(.arrowDown);
      await press(.enter);
      expect(detail.tvSecondarySubtitleIndex.value, 3);
      await openTrack('双语字幕', 6, '日文');
      await press(.arrowUp);
      await press(.enter);
      expect(detail.tvSecondarySubtitleIndex.value, 0);
      expect(detail.vttSubtitlesIndex.value, 2);
      detail.languages.value = [];
      detail.subtitles.removeLast();
      detail.subtitles.add(
        Subtitle.fromJson({
          'id': 4,
          'lan': 'ai-en',
          'lan_doc': '英语',
          'type': 1,
          'subtitle_url': 'sub-ai',
        }),
      );
      await openTrack('字幕', 4, '简体中文');
      await press(.arrowDown);
      expect(Focus.of(tester.element(find.text('英语（AI）'))).hasFocus, isTrue);
      await press(.enter);
      expect(detail.vttSubtitlesIndex.value, 3);
      detail.subtitles.removeLast();
      detail.data.dash!.audio!.removeLast();
      detail.data.dash!.video!.removeRange(1, 4);
      VideoUtils.prepareTvDash(detail.data, [.AVC]);
      detail.subtitles.removeLast();
      await press(.contextMenu);
      for (final label in ['音质', '画质', '解码格式', '字幕', '双语字幕', 'AI 配音']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      await press(.escape);
      detail
        ..cid.value = 1
        ..data = PlayUrlModel();
      player.speedList = [];
      await press(.contextMenu);
      expect(find.text('上一集'), findsNothing);
      expect(find.text('下一集'), findsOneWidget);
      expect(find.text('倍速'), findsNothing);
      await press(.arrowRight);
      await press(.arrowDown);
      await press(.arrowDown);
      await press(.arrowDown);
      expect(Focus.of(tester.element(find.text('字幕设置'))).hasFocus, isTrue);
      await press(.escape);
      detail.cid.value = 3;
      await press(.contextMenu);
      expect(find.text('上一集'), findsOneWidget);
      expect(find.text('下一集'), findsNothing);
      await press(.escape);
      player.playRepeat = .listCycle;
      await press(.contextMenu);
      expect(find.text('上一集'), findsOneWidget);
      expect(find.text('下一集'), findsOneWidget);
      await press(.escape);
      expectTab(1);
    },
  );

  testWidgets('external Back bypasses the player scope and focused controls', (
    tester,
  ) async {
    final controller = _Controller()..isLive = true;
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
      await press(.tab);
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

  testWidgets('live arrows reach both bars and the separate zoom button', (
    tester,
  ) async {
    final controller = _Controller()..isLive = true;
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
    expect(controller.seeks, [Duration.zero]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(controller.seeks, [
      Duration.zero,
      const Duration(seconds: 8),
    ]);
    expect(state.playing, isFalse);
    controller.isLive = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    expect(controller.seeks, hasLength(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(state.playing, isTrue);
  });
}
