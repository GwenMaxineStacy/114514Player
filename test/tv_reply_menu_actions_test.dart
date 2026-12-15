import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/text_more/text_more.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, Member, ReplyControl, ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/msg_feed_top/notification_labels.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/whisper_settings/labels.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Account extends Fake implements LoginAccount {
  @override
  int get mid => 42;

  @override
  bool get isLogin => true;
}

ReplyInfo _reply({int author = 17, String text = '原文内容'}) => ReplyInfo(
  id: Int64(3),
  dialog: Int64(2),
  parent: Int64(2),
  root: Int64.ONE,
  mid: Int64(author),
  member: Member(mid: Int64(author), name: '作者'),
  content: Content(message: text),
);

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  final target = find.text(label);
  expect(target, findsOneWidget);
  Focus.of(tester.element(target)).requestFocus();
  await tester.pumpAndSettle();
  expect(Focus.of(tester.element(target)).hasFocus, isTrue);
  await _press(tester, .enter);
}

Future<FocusNode> _open(
  WidgetTester tester, {
  ReplyInfo? item,
  bool full = true,
  int level = 2,
  VoidCallback? source,
  VoidCallback? remove,
  ValueChanged<ReplyInfo>? dialogue,
}) async {
  await tester.binding.setSurfaceSize(const Size(960, 540));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    GetMaterialApp(
      builder: FlutterSmartDialog.init(),
      home: Scaffold(
        body: ListView(
          children: [
            ReplyItemGrpc(
              replyItem: item ?? _reply(),
              replyLevel: level,
              tvDetail: true,
              actionsInMenu: true,
              onReply: (_) {},
              onOpenSource: source,
              onDelete: (_, _) => remove?.call(),
              dialogueCallback: dialogue,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final card =
      FocusScope.of(tester.element(find.byType(ReplyItemGrpc)))
          .traversalDescendants
          .singleWhere(
            (node) =>
                node.context?.findAncestorWidgetOfExactType<ReplyItemGrpc>() !=
                null,
          )
        ..requestFocus();
  await tester.pumpAndSettle();
  if (full) await _press(tester, .select);
  await _press(tester, .contextMenu);
  expect(find.byType(SimpleDialog), findsOneWidget);
  return card;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final slot = AccountType.main.index;
  final previous = isTelevision;
  setUpAll(() async {
    isTelevision = true;
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.reply = null;
  });
  setUp(() {
    final original = Accounts.accountMode[slot];
    Accounts.accountMode[slot] = _Account();
    addTearDown(() => Accounts.accountMode[slot] = original);
  });
  tearDown(Get.reset);
  tearDownAll(() async {
    isTelevision = previous;
    await Hive.close();
  });

  test('localize known message labels and preserve unknown server text', () {
    expect(messageSettingLabel('消息屏蔽词'), '消息屏蔽词');
    expect(notificationContentType('视频'), '视频');
    AppLanguage.restore('en');
    addTearDown(() => AppLanguage.restore(null));
    expect(messageSettingLabel('消息屏蔽词'), 'Blocked words');
    expect(messageSettingLabel('一键已读'), 'Mark all as read');
    expect(notificationContentType('视频'), 'video');
    expect(messageSettingLabel('自定义'), '自定义');
    expect(notificationContentType('自定义'), '自定义');
  });

  for (final full in [false, true]) {
    testWidgets('前往 closes menu and reader before dispatch, full=$full', (
      tester,
    ) async {
      var calls = 0;
      final card = await _open(
        tester,
        full: full,
        source: () {
          calls++;
          expect(
            ModalRoute.of(tester.element(find.byType(ReplyItemGrpc)))!
                .isCurrent,
            isTrue,
          );
        },
      );
      await _press(tester, .arrowUp);
      expect(Focus.of(tester.element(find.text('前往'))).hasFocus, isTrue);
      await _press(tester, .enter);
      expect(calls, 1);
      expect(find.byType(SimpleDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(primaryFocus, same(card));
    });
  }

  testWidgets('English reader menu and report preserve reason IDs', (
    tester,
  ) async {
    AppLanguage.restore('en');
    addTearDown(() => AppLanguage.restore(null));
    await _open(tester, source: () {});
    expect(find.text('Go to source'), findsOneWidget);
    expect(find.text('Select and copy'), findsOneWidget);
    await _choose(tester, 'Report');
    expect(find.text('Select a reason'), findsOneWidget);
    expect(find.text('Block on this device'), findsOneWidget);
    expect(
      ReportOptions.commentReport['Misinformation']![22],
      'False information*',
    );
    await _choose(tester, 'Cancel');
    expect(find.byType(Dialog), findsOneWidget);
  });

  for (final level in [2, 3]) {
    testWidgets('reader leaves before dialogue action at level $level', (
      tester,
    ) async {
      final item = _reply();
      final calls = <ReplyInfo>[];
      await _open(
        tester,
        item: item,
        level: level,
        dialogue: (reply) {
          expect(
            ModalRoute.of(tester.element(find.byType(ReplyItemGrpc)))!
                .isCurrent,
            isTrue,
          );
          calls.add(reply);
        },
      );
      expect(find.text('前往'), findsNothing);
      await _choose(tester, level == 2 ? '查看对话' : '跳转回复');
      expect(calls, [item]);
      expect(find.byType(Dialog), findsNothing);
    });
  }

  testWidgets('own report has no local or server block options', (
    tester,
  ) async {
    await _open(tester, item: _reply(author: 42));
    expect(find.text('屏蔽'), findsNothing);
    await _choose(tester, '举报');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('拉黑该用户'), findsNothing);
    expect(find.text('本地屏蔽'), findsNothing);
    await _choose(tester, '取消');
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('successful report closes before notifying the source once', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: Text('来源')),
      ),
    );
    await tester.pumpAndSettle();
    final source = tester.element(find.text('来源'));
    var removed = 0;
    autoWrapReportDialog(
      source,
      const {
        '分类': {1: '测试原因'},
      },
      (reason, _, ban) async {
        expect(reason, 1);
        expect(ban, isFalse);
        return const Success(true);
      },
      mid: () => 42,
      onRemove: () {
        expect(ModalRoute.of(source)!.isCurrent, isTrue);
        removed++;
      },
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('测试原因'));
    await tester.pumpAndSettle();
    await _choose(tester, '确定');
    expect(removed, 1);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('cancel delete leaves the reader and reply intact', (
    tester,
  ) async {
    var removed = 0;
    await _open(tester, item: _reply(author: 42), remove: () => removed++);
    await _choose(tester, '删除');
    await _choose(tester, '取消');
    expect(find.byType(Dialog), findsOneWidget);
    expect(removed, 0);
  });

  for (final viaReport in [false, true]) {
    testWidgets('block removes once and dismisses reader, report=$viaReport', (
      tester,
    ) async {
      var removed = 0;
      final card = await _open(tester, remove: () => removed++);
      GlobalData().blackMids.clear();
      if (viaReport) {
        await _choose(tester, '举报');
        expect(find.textContaining('拉黑该用户'), findsOneWidget);
      }
      await _choose(tester, viaReport ? '本地屏蔽' : '屏蔽');
      expect(GlobalData().blackMids, {17});
      expect(removed, 1);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SimpleDialog), findsNothing);
      expect(primaryFocus, same(card));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('cached translation updates both reader and card', (
    tester,
  ) async {
    final item = _reply()
      ..replyControl = ReplyControl(
        translationSwitch: .TRANSLATION_SWITCH_SHOW_TRANSLATION,
      )
      ..translatedContent = Content(message: '译文内容');
    await _open(tester, item: item);
    await _choose(tester, '翻译');
    final messages = tester
        .widgetList<TextMore>(find.byType(TextMore))
        .map((text) => text.textSpan?.toPlainText());
    expect(messages, ['译文内容', '译文内容']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _press(tester, .contextMenu);
    await _choose(tester, '原文');
    expect(
      tester.widget<TextMore>(find.byType(TextMore)).textSpan!.toPlainText(),
      '原文内容',
    );
  });

  testWidgets('remote copies a reversed range including a whole emoji', (
    tester,
  ) async {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(call.arguments['text'] as String);
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _open(tester, item: _reply(text: '甲👩‍💻乙丙'));
    await _choose(tester, '自由复制');
    await _press(tester, .arrowRight);
    await _press(tester, .arrowRight);
    await _press(tester, .select);
    await _press(tester, .arrowLeft);
    await _press(tester, .enter);
    expect(copied, ['👩‍💻乙']);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'remote selection scrolls a long message and back returns to reader',
    (tester) async {
      await _open(tester, item: _reply(text: '长文\n' * 80));
      await _choose(tester, '自由复制');
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .controller!;
      for (var i = 0; i < 6; i++) {
        await _press(tester, .arrowDown);
      }
      expect(scroll.offset, greaterThan(0));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await _press(tester, .contextMenu);
      expect(find.byType(SimpleDialog), findsOneWidget);
    },
  );
}
