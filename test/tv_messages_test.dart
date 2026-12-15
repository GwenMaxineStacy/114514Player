import 'dart:io';

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart'
    show
        Session,
        SessionInfo,
        SessionId,
        PrivateId,
        ThreeDotItem,
        ThreeDotItemType,
        KeywordBlockingItem;
import 'package:PiliPlus/grpc/bilibili/dagw/component/avatar/v1.pb.dart'
    show AvatarItem, LayerGroup, Layer;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/msg_feed_top/tv_notification_menu.dart';
import 'package:PiliPlus/pages/whisper/controller.dart';
import 'package:PiliPlus/pages/whisper/view.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/tv_chat_menu.dart';
import 'package:PiliPlus/pages/whisper_block/controller.dart';
import 'package:PiliPlus/pages/whisper_block/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Words extends WhisperBlockController {
  @override
  Future<void> queryData([bool isRefresh = true]) async {
    loadingState.value = Success([KeywordBlockingItem(keyword: '测试词')]);
  }
}

class _Inbox extends WhisperController {
  @override
  Future<void> queryData([bool isRefresh = true]) async {}

  @override
  Future<void> queryMsgFeedUnread() async {}

  void load(int count) {
    threeDotItems.value = [
      ThreeDotItem(
        title: '一键已读',
        type: ThreeDotItemType.THREE_DOT_ITEM_TYPE_READ_ALL,
      ),
    ];
    outsideItem.value = [
      ThreeDotItem(
        title: '通讯录',
        type: ThreeDotItemType.THREE_DOT_ITEM_TYPE_CONTACTS,
      ),
    ];
    loadingState.value = Success(
      List.generate(count, (index) {
        final mid = Int64(index + 1);
        return Session(
          id: SessionId(privateId: PrivateId(talkerUid: mid)),
          sessionInfo: SessionInfo(
            sessionName: '会话$index',
            avatar: AvatarItem(
              mid: mid,
              fallbackLayers: LayerGroup(layers: [Layer()]),
            ),
          ),
        );
      }),
    );
  }
}

Future<void> _open(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    GetMaterialApp(
      home: page,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          navigationMode: isTelevision ? .directional : .traditional,
        ),
        child: child!,
      ),
    ),
  );
  await tester.pump();
}

void _focused(WidgetTester tester, String text) {
  expect(
    Focus.of(tester.element(find.text(text))).hasFocus,
    isTrue,
    reason: text,
  );
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  if (key == .tvContentsMenu || key == .tvMediaContext) {
    await tester.sendKeyEvent(
      key,
      physicalKey: PhysicalKeyboardKey.contextMenu,
      platform: key == .tvMediaContext ? 'web' : 'android',
    );
  } else {
    await tester.sendKeyEvent(key);
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory directory;
  final previousTv = isTelevision;
  late _Inbox inbox;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('tv_messages');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() {
    isTelevision = true;
    inbox = _Inbox();
    Get.put<WhisperController>(inbox);
  });
  tearDown(() {
    Get.reset();
    isTelevision = previousTv;
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  for (final reversed in [false, true]) {
    testWidgets('read long messages before moving focus, reverse=$reversed', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final list = ListView(
        controller: controller,
        reverse: reversed,
        children: [
          SizedBox(
            height: 1500,
            child: TextButton(
              autofocus: true,
              onPressed: () {},
              child: const Text('长消息'),
            ),
          ),
          TextButton(onPressed: () {}, child: const Text('相邻消息')),
        ],
      );
      await _open(
        tester,
        reversed
            ? TvMessageColumns(
                title: '私信',
                actions: const [],
                body: list,
                hasItems: true,
              )
            : Scaffold(body: list.asMessageColumn()),
      );
      await tester.pumpAndSettle();
      _focused(tester, '长消息');
      final start = controller.offset;
      final top = primaryFocus!.rect.top;
      await _press(tester, .arrowDown);
      expect(primaryFocus!.rect.top, lessThan(top));
      _focused(tester, '长消息');
      await _press(tester, .arrowUp);
      expect(controller.offset, closeTo(start, 0.1));
      _focused(tester, '长消息');
      for (var i = 0; i < 4; i++) {
        await _press(tester, reversed ? .arrowUp : .arrowDown);
      }
      _focused(tester, '相邻消息');
    });
  }

  testWidgets('chat header is read only and MENU uses a single column', (
    tester,
  ) async {
    var selected = '';
    await _open(
      tester,
      Builder(
        builder: (context) => TvMessageColumns(
          title: '私信',
          header: const Text('联系人'),
          actions: const [],
          hasItems: true,
          body: TextButton(
            onPressed: () => showTvChatMenu(
              context: context,
              profile: const Text('主页'),
              openProfile: () => selected = 'profile',
              openSettings: () => selected = 'settings',
              compose: () => selected = 'compose',
              messageAction: () => selected = 'report',
              owner: false,
            ),
            child: const Text('消息内容'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButtonIcon), findsNothing);
    _focused(tester, '消息内容');
    await _press(tester, .select);
    _focused(tester, '主页');
    await _press(tester, .arrowDown);
    _focused(tester, '写消息');
    await _press(tester, .arrowDown);
    _focused(tester, '设置');
    await _press(tester, .arrowDown);
    _focused(tester, '举报');
    await _press(tester, .arrowUp);
    await _press(tester, .arrowUp);
    await _press(tester, .select);
    expect(selected, 'compose');
    _focused(tester, '消息内容');
  });

  testWidgets('inbox loads into first session and remembers each column', (
    tester,
  ) async {
    await _open(tester, const WhisperPage());
    inbox.load(2);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SimpleScaffold>(find.byType(SimpleScaffold)).appBar,
      isNull,
    );
    expect(find.byIcon(Icons.more_vert), findsNothing);
    _focused(tester, '会话0');
    await _press(tester, .arrowUp);
    _focused(tester, '会话0');
    await _press(tester, .arrowDown);
    await _press(tester, .arrowDown);
    _focused(tester, '会话1');
    await _press(tester, .arrowLeft);
    _focused(tester, '回复我的');
    await _press(tester, .arrowUp);
    _focused(tester, '回复我的');
    expect(find.byType(BackButtonIcon), findsNothing);
    for (final entry in ['@我', '收到的赞', '系统通知', '新增粉丝', '通讯录']) {
      await _press(tester, .arrowDown);
      _focused(tester, entry);
    }
    await _press(tester, .arrowDown);
    _focused(tester, '通讯录');
    await _press(tester, .arrowRight);
    _focused(tester, '会话1');
    await _press(tester, .arrowLeft);
    _focused(tester, '通讯录');
  });

  testWidgets('empty inbox starts on first entry and MENU opens page actions', (
    tester,
  ) async {
    inbox.load(0);
    await _open(tester, const WhisperPage());
    await tester.pumpAndSettle();
    _focused(tester, '回复我的');
    await _press(tester, .contextMenu);
    _focused(tester, '一键已读');
    await _press(tester, .select);
    expect(find.text('是否清除全部新消息提醒？'), findsOneWidget);
  });

  testWidgets('session MENU exposes row and page actions once', (tester) async {
    inbox.load(1);
    await _open(tester, const WhisperPage());
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.tvContentsMenu,
      LogicalKeyboardKey.tvMediaContext,
    ]) {
      await _press(tester, key);
      expect(find.byType(SimpleDialog), findsOneWidget);
      _focused(tester, '置顶');
      for (final label in ['查看主页', '开启免打扰', '删除', '一键已读']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      _focused(tester, '会话0');
    }
  });

  testWidgets('page actions return to the same entry in either column', (
    tester,
  ) async {
    inbox.load(2);
    inbox.threeDotItems.value!.add(
      ThreeDotItem(
        title: '清空列表',
        type: ThreeDotItemType.THREE_DOT_ITEM_TYPE_CLEAR_LIST,
      ),
    );
    await _open(tester, const WhisperPage());
    await tester.pumpAndSettle();
    await _press(tester, .arrowDown);
    for (final label in ['会话1', '回复我的']) {
      if (label == '回复我的') await _press(tester, .arrowLeft);
      _focused(tester, label);
      final original = primaryFocus;
      await _press(tester, .contextMenu);
      expect(find.byType(SimpleDialog), findsOneWidget);
      expect(find.text('一键已读'), findsOneWidget);
      expect(find.text('清空列表'), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        if (Focus.of(tester.element(find.text('清空列表'))).hasFocus) break;
        await _press(tester, .arrowDown);
      }
      _focused(tester, '清空列表');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      expect(primaryFocus, same(original));
    }
  });

  testWidgets('blocked words use a left add action and confirm removal', (
    tester,
  ) async {
    Get.put<WhisperBlockController>(_Words());
    await _open(tester, const WhisperBlockPage());
    await tester.pumpAndSettle();
    _focused(tester, '测试词');
    await _press(tester, .arrowLeft);
    _focused(tester, '添加屏蔽词');
    await _press(tester, .select);
    expect(find.byType(TextField), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _press(tester, .arrowRight);
    await _press(tester, .select);
    expect(find.text('删除屏蔽词？'), findsOneWidget);
  });

  testWidgets('notification MENU returns only the selected action', (
    tester,
  ) async {
    var notices = 0;
    var deletes = 0;
    await _open(
      tester,
      Material(
        child: Builder(
          builder: (context) =>
              TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('通知'),
              ).withNotificationMenu(
                context: context,
                mid: 1,
                noticeLabel: '接收通知',
                onNotice: () => notices++,
                onDelete: () => deletes++,
              ),
        ),
      ),
    );
    await _press(tester, .contextMenu);
    _focused(tester, '查看主页');
    await _press(tester, .arrowDown);
    await _press(tester, .select);
    expect(notices, 1);
    expect(deletes, 0);
    _focused(tester, '通知');
  });

  testWidgets(
    'touch inbox keeps app bar, horizontal entries and overflow menu',
    (tester) async {
      isTelevision = false;
      inbox.load(1);
      await _open(tester, const WhisperPage());
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        tester.getCenter(find.text('回复我的')).dy,
        tester.getCenter(find.text('系统通知')).dy,
      );
      await tester.tap(find.byType(PopupMenuButton<dynamic>));
      await tester.pumpAndSettle();
      expect(find.textContaining('一键已读'), findsOneWidget);
    },
  );
}
