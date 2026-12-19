import 'dart:async';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/media_list/page.dart' as media;
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/pages/video/view.dart';
import 'package:PiliPlus/pages/video/widgets/tv_end_screen.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/tv_media3.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/tv_video_back_scope.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:dio/dio.dart' show InterceptorsWrapper, Response;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart' show Hive;

class _Related extends RelatedController {
  _Related() : super(autoQuery: false);

  final started = Completer<void>();
  final result = Completer<LoadingState<List<HotVideoItemModel>?>>();

  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() {
    started.complete();
    return result.future;
  }
}

class _Detail extends VideoDetailController {
  @override
  bool get isUgc => true;

  bool? fullScreenAtQuery;

  @override
  Future<void> queryVideoUrl({
    bool fromReset = false,
    String? language,
    bool autoFullScreenFlag = false,
  }) async {
    fullScreenAtQuery = isFullScreen;
  }
}

// Stop at the request to load another video, before any network access.
class _Intro extends UgcIntroController {
  _Intro(this.videoDetailCtr);
  @override
  // ignore: overridden_fields
  final VideoDetailController videoDetailCtr;
  final changes = <BaseEpisodeItem>[];

  @override
  Future<bool> onChangeEpisode(
    BaseEpisodeItem episode, {
    bool isStein = false,
  }) async {
    changes.add(episode);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previousTv = isTelevision;
  late _Detail detail;
  late PlPlayerController player;
  late _Intro intro;
  late TvMedia3 native;
  late _Related related;
  const tag = 'local-end';
  const end = Duration(seconds: 90);
  const channel = MethodChannel('piliplus/media3');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async {
    isTelevision = true;
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.reply = null;
    // AnonymousAccount requests a device ID during player construction.
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, endsWith('/x/frontend/finger/spi'));
          handler.resolve(
            Response(requestOptions: options, data: {'code': -1}),
          );
        },
      ),
    );
    detail = _Detail()
      ..cid = RxInt(1)
      ..isVertical = RxBool(false)
      ..cover = RxString('')
      ..args = {'count': 2}
      ..bvid = 'local'
      ..isFileSource = false;
    player = detail.plPlayerController;
  });
  tearDownAll(() async {
    isTelevision = previousTv;
    await Hive.close();
  });
  setUp(() async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    Get.routing.args = {'heroTag': tag, 'bvid': 'local'};
    await GStorage.video.clear();
    detail.cid.value = 1;
    detail.isPlayAll = false;
    detail.mediaList.clear();
    intro = _Intro(detail)..heroTag = tag;
    related = _Related();
    Get.put<RelatedController>(related, tag: tag);
    related.loadingState.value = const Success<List<HotVideoItemModel>>([]);
    native = TvMedia3();
    await native.start({'video': 'local-fixture'});
    native.state
      ..duration = end
      ..position = end
      ..completed = true
      ..playing = false;
    player.nativeVideo.value = native;
    player.playerStatus = .completed;
    player.isFullScreen.value = true;
    player.tvResumePosition.value = const Duration(seconds: 30);
  });
  tearDown(() async {
    detail.stopTvPlaybackLayout();
    player.nativeVideo.value = null;
    await native.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    Get.reset();
  });

  Future<void> sendNativeState({
    required int width,
    required int height,
  }) async {
    final call = MethodCall('state', {
      'id': native.id,
      'position': 0,
      'duration': 9000,
      'buffer': 0,
      'playing': true,
      'ended': false,
      'buffering': false,
      'width': width,
      'height': height,
    });
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(call),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
  }

  for (final vertical in [false, true]) {
    test(
      'TV entry starts fullscreen before stream lookup (entry vertical=$vertical)',
      () {
        player.isFullScreen.value = vertical;
        detail.isVertical.value = vertical;
        detail.fullScreenAtQuery = null;
        final autoPlay = detail.autoPlay;
        addTearDown(() {
          detail.autoPlay = autoPlay;
          detail.isVertical.value = false;
        });
        detail.autoPlay = false;
        // ignore: invalid_use_of_protected_member
        final dynamic page = const VideoDetailPageV().createState();
        // ignore: cascade_invocations
        page
          ..videoDetailController = detail
          ..videoSourceInit();
        expect(detail.fullScreenAtQuery, isTrue);
        expect(player.isFullScreen.value, isTrue);
        expect(detail.isVertical.value, vertical);
      },
    );
  }

  test(
    'TV portrait is confirmed by loaded media before sidebar opens',
    () async {
      player.isFullScreen.value = false;
      detail.isVertical.value = false;
      final autoPlay = detail.autoPlay;
      addTearDown(() {
        detail.autoPlay = autoPlay;
        detail.isVertical.value = false;
      });
      detail.autoPlay = false;
      // ignore: invalid_use_of_protected_member
      final dynamic page = const VideoDetailPageV().createState();
      // ignore: cascade_invocations
      page
        ..videoDetailController = detail
        ..videoSourceInit();
      expect(player.isFullScreen.value, isTrue);
      await sendNativeState(width: 720, height: 1280);
      expect(detail.isVertical.value, isTrue);
      expect(player.isFullScreen.value, isFalse);
    },
  );

  test('TV loaded landscape keeps fullscreen despite portrait entry', () async {
    player.isFullScreen.value = false;
    detail.isVertical.value = true;
    final autoPlay = detail.autoPlay;
    addTearDown(() {
      detail.autoPlay = autoPlay;
      detail.isVertical.value = false;
    });
    detail.autoPlay = false;
    // ignore: invalid_use_of_protected_member
    final dynamic page = const VideoDetailPageV().createState();
    // ignore: cascade_invocations
    page
      ..videoDetailController = detail
      ..videoSourceInit();
    await sendNativeState(width: 1920, height: 1080);
    expect(detail.isVertical.value, isFalse);
    expect(player.isFullScreen.value, isTrue);
  });

  test('TV stale shared size waits for the next loaded media', () async {
    await sendNativeState(width: 720, height: 1280);
    player.isFullScreen.value = true;
    detail.isVertical.value = false;
    final autoPlay = detail.autoPlay;
    addTearDown(() {
      detail.autoPlay = autoPlay;
      detail.isVertical.value = false;
    });
    detail.autoPlay = false;
    // ignore: invalid_use_of_protected_member
    final dynamic page = const VideoDetailPageV().createState();
    // ignore: cascade_invocations
    page
      ..videoDetailController = detail
      ..videoSourceInit();
    await Future<void>.delayed(Duration.zero);
    expect(player.isFullScreen.value, isTrue);
    await native.start({'video': 'next-fixture'});
    await sendNativeState(width: 720, height: 1280);
    expect(player.isFullScreen.value, isFalse);
  });

  test('TV episode changes recheck each loaded size on the same route', () async {
    addTearDown(() => detail.isVertical.value = false);
    detail.startTvPlaybackLayout();
    await sendNativeState(width: 720, height: 1280);
    expect(player.isFullScreen.value, isFalse);
    for (final portrait in [false, true]) {
      detail.onReset();
      expect(player.isFullScreen.value, isTrue);
      await native.start({'video': 'episode-$portrait'});
      expect(player.isFullScreen.value, isTrue);
      await sendNativeState(width: 720, height: portrait ? 1280 : 405);
      expect(player.isFullScreen.value, !portrait);
    }
  });

  test('TV manual sidebar during loading is not overridden by load', () async {
    player.isFullScreen.value = true;
    detail.isVertical.value = false;
    final autoPlay = detail.autoPlay;
    addTearDown(() {
      detail.autoPlay = autoPlay;
      detail.isVertical.value = false;
    });
    detail.autoPlay = false;
    // ignore: invalid_use_of_protected_member
    final dynamic page = const VideoDetailPageV().createState();
    // ignore: cascade_invocations
    page
      ..videoDetailController = detail
      ..videoSourceInit();
    await player.triggerFullScreen(status: false);
    await sendNativeState(width: 1920, height: 1080);
    expect(player.isFullScreen.value, isFalse);
    await sendNativeState(width: 720, height: 1280);
    expect(player.isFullScreen.value, isFalse);
  });

  test('TV back restoring fullscreen is not reopened by later media', () async {
    player.isFullScreen.value = false;
    detail.isVertical.value = false;
    final autoPlay = detail.autoPlay;
    addTearDown(() {
      detail.autoPlay = autoPlay;
      detail.isVertical.value = false;
    });
    detail.autoPlay = false;
    // ignore: invalid_use_of_protected_member
    final dynamic page = const VideoDetailPageV().createState();
    // ignore: cascade_invocations
    page
      ..videoDetailController = detail
      ..videoSourceInit();
    await sendNativeState(width: 720, height: 1280);
    expect(player.isFullScreen.value, isFalse);
    // Back from the sidebar enters fullscreen through TvVideoBackScope.
    await player.triggerFullScreen(status: true);
    await sendNativeState(width: 720, height: 1280);
    expect(player.isFullScreen.value, isTrue);
  });

  Future<void> complete(TvEndAction action) async {
    await GStorage.video.put(intro.tvQueue.key, action.name);
    // Invoke the production listener without mounting the network-backed page.
    // ignore: invalid_use_of_protected_member
    final dynamic page = const VideoDetailPageV().createState();
    // ignore: cascade_invocations
    page
      ..videoDetailController = detail
      ..introController = intro
      ..plPlayerController = player;
    await page.playerListener(PlayerStatus.completed);
    await Future<void>.delayed(Duration.zero);
  }

  void playlist(int current) {
    detail.isPlayAll = true;
    detail.cid.value = current;
    detail.mediaList.addAll([
      for (final id in [1, 2])
        MediaListItemModel(
          pages: [media.Page(id: id)],
          title: 'item $id',
        ),
    ]);
  }

  for (final action in [TvEndAction.stay, TvEndAction.exit]) {
    test('294/295 ${action.name} retains stopped media at end', () async {
      await complete(action);
      expect(player.isFullScreen.value, action == TvEndAction.stay);
      expect(player.nativeVideo.value, same(native));
      expect(native.state.position, end);
      expect(native.state.playing, isFalse);
      expect(player.playerStatus, PlayerStatus.completed);
      expect(intro.changes, isEmpty);
    });
  }
  test('296 replay enters play and clears pending resume via seek', () async {
    await complete(.replay);
    expect(player.playerStatus, PlayerStatus.playing);
    expect(player.tvResumePosition.value, isNull);
    expect(player.isFullScreen.value, isTrue);
    expect(intro.changes, isEmpty);
  });
  test('297 parts advance to the next cid', () async {
    intro.videoDetail.value.pages = [Part(cid: 1), Part(cid: 2)];
    await complete(.next);
    expect(intro.changes.single.cid, 2);
  });
  test('297 playlist advances once then stops at the tail', () async {
    playlist(1);
    await complete(.next);
    expect(intro.changes.single.cid, 2);
    detail.cid.value = 2;
    await complete(.next);
    expect(intro.changes, hasLength(1));
    expect(player.playerStatus, PlayerStatus.completed);
  });
  test('298 loop wraps playlist from last to first', () async {
    playlist(2);
    await complete(.loop);
    expect(intro.changes.single.cid, 1);
  });
  for (final replay in [false, true]) {
    test('pending recommendations respect replay=$replay', () async {
      final loading = related.queryData();
      expect(related.queryData(), same(loading));
      final ended = complete(TvEndAction.recommend);
      await related.started.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(intro.pendingTvRelated, same(loading));
      if (replay) native.state.completed = false;
      related.result.complete(Success([
        HotVideoItemModel.fromJson({
          'aid': 3,
          'cid': 3,
          'bvid': 'related3',
          'title': 'next',
          'duration': 90,
          'owner': <String, dynamic>{},
          'stat': <String, dynamic>{},
        }),
      ]));
      await ended;
      expect(intro.changes.length, replay ? 0 : 1);
    });
  }

  for (final action in [TvEndAction.recommend, TvEndAction.continueRelated]) {
    test(
      '299 ${action.name} selects the first cached recommendation',
      () async {
        if (action == TvEndAction.continueRelated) playlist(2);
        related.loadingState.value = Success([
          for (final id in [3, 4])
            HotVideoItemModel.fromJson({
              'aid': id,
              'cid': id,
              'bvid': 'related$id',
              'title': 'item $id',
              'duration': 90,
              'owner': <String, dynamic>{},
              'stat': <String, dynamic>{},
            }),
        ]);
        await complete(action);
        expect(intro.changes.single.cid, 3);
        expect(intro.changes.single.bvid, 'related3');
      },
    );
  }
  for (final (playing, ended) in [
    (true, false),
    (true, true),
    (false, false),
  ]) {
    test('307 ignores completion playing=$playing ended=$ended', () async {
      native.state
        ..playing = playing
        ..completed = ended;
      player.playerStatus = playing ? .playing : .paused;
      playlist(1);
      await complete(.next);
      await complete(.exit);
      await complete(.replay);
      expect(intro.changes, isEmpty);
      expect(player.isFullScreen.value, isTrue);
      expect(player.tvResumePosition.value, isNotNull);
      expect(
        player.playerStatus,
        playing ? PlayerStatus.playing : PlayerStatus.paused,
      );
    });
  }
  testWidgets('308 double Back restores actionable end screen', (
    tester,
  ) async {
    playlist(1);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: TvEndScreen.forVideo(intro),
      ),
    );
    await tester.pumpAndSettle();
    player.tvResumePosition.value = null;
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TvVideoBackScope(controller: player, child: const Text('playing')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(player.isFullScreen.value, isTrue);
    expect(find.textContaining('再按一次'), findsOneWidget);
    expect(find.text('playing'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('item 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(intro.changes.single.cid, 2);
  });
  testWidgets('309 end screen replay invokes real player repeat path', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: TvEndScreen.forVideo(intro)));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(player.playerStatus, PlayerStatus.playing);
    expect(player.tvResumePosition.value, isNull);
  });

  // Windows does not install the Android backend in PlPlayerController.
  // Verify the transport boundary independently of the replay button.
  test(
    '309 Media3 sends seek zero before play and clears completion',
    () async {
      final commands = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        return null;
      });
      await native.seek(Duration.zero);
      await native.play();
      expect(commands.map((call) => call.method), ['seek', 'play']);
      expect(commands.first.arguments['value'], 0);
      expect(native.state.position, Duration.zero);
      expect(native.state.completed, isFalse);
    },
  );
}
