import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/bottom_sheet.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, FoldCard, Member, ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/common/reply/fold/reply_fold_mixin.dart';
import 'package:PiliPlus/pages/common/reply/reply_footer_mixin.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/video/reply_reply/controller.dart';
import 'package:PiliPlus/pages/video/reply_reply/view.dart';
import 'package:PiliPlus/pages/whisper/controller.dart';
import 'package:PiliPlus/pages/whisper/view.dart';
import 'package:PiliPlus/pages/whisper/widgets/tv_message_columns.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/tv_chat_menu.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class _ReaderAccount extends Fake implements LoginAccount {
  @override
  int get mid => 42;

  @override
  bool get isLogin => true;
}

class _FoldController extends Fake implements BaseReplyFoldMixin<void> {
  @override
  FoldCard? foldCard = FoldCard(bottomText: '展开折叠评论');

  @override
  bool get isEnd => true;

  @override
  Future<void> onLoadMore() async {}

  @override
  Future<void> loadFoldList({bool toast = true}) async {
    foldCard = null;
    replies.value = [...replies.value, _comment(2)];
  }

  final replies = ValueNotifier([_comment(1)]);
}

class _FoldThread extends StatefulWidget {
  const _FoldThread();

  @override
  State<_FoldThread> createState() => _FoldThreadState();
}

class _FoldThreadState extends State<_FoldThread>
    with ReplyFooterMixin<_FoldThread, void> {
  @override
  final _FoldController controller = _FoldController();

  @override
  ColorScheme get colorScheme => ColorScheme.of(context);

  @override
  void dispose() {
    controller.replies.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.replies,
    builder: (context, replies, _) => CustomScrollView(
      slivers: [
        SuperSliverList.builder(
          itemCount: replies.length + 1,
          itemBuilder: (context, index) => index == replies.length
              ? buildFooter()
              : ReplyItemGrpc(
                  replyItem: replies[index],
                  replyLevel: 2,
                  tvDetail: true,
                  actionsInMenu: true,
                ),
        ),
      ],
    ),
  );
}

ReplyInfo _comment(int id, {int author = 17}) => ReplyInfo(
  id: Int64(id),
  mid: Int64(author),
  member: Member(mid: Int64(author), name: '用户$author'),
  content: Content(message: '评论$id'),
);

FocusNode _cardFocus(WidgetTester tester, Finder card) =>
    FocusScope.of(tester.element(card)).traversalDescendants.singleWhere(
      (node) =>
          node.context?.findAncestorWidgetOfExactType<ReplyItemGrpc>() ==
          tester.widget<ReplyItemGrpc>(card),
    );

void _expectInstant(WidgetTester tester, Finder dialog) {
  final route = ModalRoute.of(tester.element(dialog))!;
  expect(route.transitionDuration, Duration.zero);
  expect(route.reverseTransitionDuration, Duration.zero);
}

Future<void> _back(WidgetTester tester) async {
  expect(await tester.binding.handlePopRoute(), isTrue);
  await tester.pumpAndSettle();
}

class _OfflineThread extends VideoReplyReplyPanel {
  _OfflineThread(this.source)
    : super(
        oid: 1,
        rpid: 2,
        replyType: 1,
        isVideoDetail: true,
        enableSlide: false,
      );
  final _ThreadController source;
  @override
  VideoReplyReplyController createController() => source;
}

class _ThreadController extends VideoReplyReplyController {
  _ThreadController()
    : super(
        hasRoot: false,
        id: null,
        oid: 1,
        rpid: 2,
        dialog: null,
        replyType: 1,
      );
  @override
  Future<void> queryData([bool isRefresh = true]) async {}
}

class _EmptyInbox extends WhisperController {
  @override
  Future<void> queryData([bool isRefresh = true]) async {
    loadingState.value = const Success([]);
  }

  @override
  Future<void> queryMsgFeedUnread() async {}
}

Future<void> _show(WidgetTester tester, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(960, 540));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(navigationMode: .directional),
        child: child!,
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = isTelevision;
  setUpAll(() async {
    isTelevision = true;
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.reply = null;
  });
  tearDown(Get.reset);
  tearDownAll(() async {
    isTelevision = previous;
    await Hive.close();
  });

  test('fresh TV hides background, PiP and portrait preferences', () {
    expect(Pref.showMobileFeatures, isFalse);
    expect(Pref.autoPiP, isFalse);
    expect(Pref.continuePlayInBackground, isFalse);
    expect(Pref.enableVerticalExpand, isFalse);
    final titles = playSettings.map((item) => item.title);
    for (final title in ['后台画中画', '画中画不加载弹幕', '后台播放', '竖屏扩大展示', '默认全屏方向']) {
      expect(titles, isNot(contains(title)));
    }
  });

  testWidgets('inbox categories and menu hint fit left of the divider', (
    tester,
  ) async {
    Get.put<WhisperController>(_EmptyInbox());
    await _show(tester, const WhisperPage());
    final divider = tester.getRect(find.byType(VerticalDivider));
    expect(divider.left, lessThan(480));
    for (final text in ['回复我的', '@我', '收到的赞', '系统通知', '新增粉丝', '按菜单键查看更多功能']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.right, lessThanOrEqualTo(divider.left), reason: text);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(540));
    }
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('back-only bar leaves full width and focus to the body', (
    tester,
  ) async {
    await _show(
      tester,
      SimpleScaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: Text('聊天设置' * 50),
        ),
        body: SizedBox.expand(
          child: TextButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('正文'),
          ),
        ),
      ),
    );
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(TvReadOnlyHeader), findsOneWidget);
    expect(tester.getSize(find.byType(TextButton)).width, 960);
    final style = DefaultTextStyle.of(tester.element(find.text('聊天设置' * 50)));
    expect(style.maxLines, 1);
    expect(style.overflow, TextOverflow.ellipsis);
    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
    ]) {
      await _press(tester, key);
      expect(Focus.of(tester.element(find.text('正文'))).hasFocus, isTrue);
    }
  });

  testWidgets('chat MENU dispatches profile, settings and report once', (
    tester,
  ) async {
    final calls = <String>[];
    await _show(
      tester,
      Builder(
        builder: (context) => TvContextMenu(
          openMenu: () => showTvChatMenu(
            context: context,
            profile: const Text('发送人'),
            openProfile: () => calls.add('发送人'),
            openSettings: () => calls.add('设置'),
            compose: () => calls.add('写消息'),
            messageAction: () => calls.add('举报'),
            owner: false,
          ),
          child: TvMessageColumns(
            title: '私信',
            actions: const [],
            hasItems: true,
            header: TextButton(onPressed: () {}, child: const Text('只读联系人')),
            body: TextButton(onPressed: () {}, child: const Text('消息')),
          ),
        ),
      ),
    );
    final original = primaryFocus!;
    expect(Focus.of(tester.element(find.text('消息'))).hasFocus, isTrue);
    await _press(tester, .arrowUp);
    expect(primaryFocus, same(original));
    for (final steps in [0, 2, 3]) {
      await _press(tester, .contextMenu);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('撤回'), findsNothing);
      for (var i = 0; i < steps; i++) {
        await _press(tester, .arrowDown);
      }
      await _press(tester, .select);
      expect(primaryFocus, same(original));
    }
    expect(calls, ['发送人', '设置', '举报']);
  });

  for (final (role, signedIn, author) in [
    ('guest', false, 17),
    ('own', true, 42),
    ('other', true, 17),
  ]) {
    testWidgets('reply MENU and full text restore focus for $role', (
      tester,
    ) async {
      final slot = AccountType.main.index;
      final original = Accounts.accountMode[slot];
      addTearDown(() => Accounts.accountMode[slot] = original);
      Accounts.accountMode[slot] = signedIn
          ? _ReaderAccount()
          : AnonymousAccount();
      await _show(
        tester,
        Scaffold(
          body: TvReplyReader(
            child: ListView(
              children: [
                ReplyItemGrpc(
                  replyItem: _comment(2, author: author),
                  replyLevel: 2,
                  tvDetail: true,
                  actionsInMenu: true,
                  onReply: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      final card = _cardFocus(tester, find.byType(ReplyItemGrpc))
        ..requestFocus();
      await tester.pumpAndSettle();
      final detail = find.byType(Dialog);
      final menu = find.byType(SimpleDialog);
      for (final inDetail in [false, true]) {
        if (inDetail) {
          await _press(tester, .select);
          _expectInstant(tester, detail);
        }
        final source = primaryFocus!;
        await _press(tester, .contextMenu);
        _expectInstant(tester, menu);
        final expected = {
          if (role != 'own') '屏蔽',
          if (signedIn) '举报',
        };
        for (final label in ['屏蔽', '举报']) {
          final item = find.descendant(of: menu, matching: find.text(label));
          expect(
            item,
            expected.contains(label) ? findsOneWidget : findsNothing,
          );
        }
        final reached = <String>{};
        for (var i = 0; i < 8 && reached.length < expected.length; i++) {
          await _press(tester, .arrowDown);
          for (final label in expected) {
            if (Focus.of(tester.element(find.text(label))).hasFocus) {
              reached.add(label);
            }
          }
        }
        expect(reached, expected);
        await _back(tester);
        expect(menu, findsNothing);
        expect(primaryFocus, same(source));
        if (inDetail) {
          expect(detail, findsOneWidget);
          await _back(tester);
          expect(detail, findsNothing);
        }
        expect(primaryFocus, same(card));
      }
    });
  }

  testWidgets(
    'TV thread sheet returns to the original top-level card without transitions',
    (tester) async {
      final scaffold = GlobalKey<MiniScaffoldState>();
      await _show(
        tester,
        Scaffold(
          body: MiniScaffold(
            key: scaffold,
            body: ListView(
              children: [
                for (var i = 1; i <= 3; i++)
                  ReplyItemGrpc(
                    replyItem: _comment(i),
                    replyLevel: 1,
                    actionsInMenu: true,
                    replyReply: (reply, _) {
                      scaffold.currentState!.showBottomSheet(
                        constraints: const BoxConstraints(),
                        (_) => FocusScope(
                          child: TvReplyReader(
                            child: ListView(
                              children: [
                                ReplyItemGrpc(
                                  replyItem: reply,
                                  replyLevel: 2,
                                  tvDetail: true,
                                  actionsInMenu: true,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      );
      final original = _cardFocus(tester, find.byType(ReplyItemGrpc).at(1))
        ..requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, .contextMenu);
      _expectInstant(tester, find.byType(SimpleDialog));
      await _back(tester);
      expect(primaryFocus, same(original));
      await _press(tester, .select);
      final sheet = find.byType(BottomSheet_);
      final animation = tester.widget<BottomSheet_>(sheet).animationController!;
      expect(animation.duration, Duration.zero);
      expect(animation.reverseDuration, Duration.zero);
      final root = find.descendant(
        of: sheet,
        matching: find.byType(ReplyItemGrpc),
      );
      expect(tester.widget<ReplyItemGrpc>(root).replyItem.id, Int64(2));
      final inner = _cardFocus(tester, root)..requestFocus();
      await tester.pumpAndSettle();
      expect(primaryFocus, same(inner));
      await _press(tester, .select);
      _expectInstant(tester, find.byType(Dialog));
      await _back(tester);
      expect(primaryFocus, same(inner));
      await _back(tester);
      expect(sheet, findsNothing);
      expect(primaryFocus, same(original));
    },
  );

  testWidgets(
    'real thread claims delayed cards and restores the covered card',
    (tester) async {
      final source = _ThreadController();
      final scaffold = GlobalKey<MiniScaffoldState>();
      await _show(
        tester,
        Scaffold(
          body: MiniScaffold(
            key: scaffold,
            body: ListView(
              children: [
                ReplyItemGrpc(
                  replyItem: _comment(2),
                  replyLevel: 1,
                  replyReply: (_, _) {
                    scaffold.currentState!.showBottomSheet(
                      (_) => _OfflineThread(source),
                      constraints: const BoxConstraints(),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
      final origin = _cardFocus(tester, find.byType(ReplyItemGrpc))
        ..requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(.select);
      await tester.pump();
      await tester.pump();
      expect(primaryFocus, isNot(same(origin)));
      source.firstFloor.value = _comment(2);
      source.isEnd = true;
      source.loadingState.value = Success([_comment(3), _comment(4)]);
      await tester.pumpAndSettle();
      expect(find.text('评论详情'), findsOneWidget);
      expect(find.byTooltip('前往'), findsNothing);
      final cards = find.descendant(
        of: find.byType(TvReplyReader),
        matching: find.byType(ReplyItemGrpc),
      );
      expect(cards, findsNWidgets(3));
      expect(primaryFocus, same(_cardFocus(tester, cards.first)));
      await _press(tester, .arrowDown);
      expect(primaryFocus, same(_cardFocus(tester, cards.at(1))));
      await _press(tester, .arrowLeft);
      expect(primaryFocus, same(_cardFocus(tester, cards.at(1))));
      await _press(tester, .select);
      await _back(tester);
      expect(primaryFocus, same(_cardFocus(tester, cards.at(1))));
      await _back(tester);
      expect(primaryFocus, same(origin));
    },
  );

  testWidgets('thread skips error text and unrelated buttons on retry', (
    tester,
  ) async {
    var retries = 0;
    await _show(
      tester,
      Scaffold(
        body: TvReplyReader(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ReplyItemGrpc(
                  replyItem: _comment(1),
                  replyLevel: 2,
                  tvDetail: true,
                  actionsInMenu: true,
                ),
              ),
              HttpError(errMsg: '跟评加载失败', onReload: () => retries++),
              SliverToBoxAdapter(
                child: FilledButton(onPressed: () {}, child: const Text('其他')),
              ),
            ],
          ),
        ),
      ),
    );
    final card = _cardFocus(tester, find.byType(ReplyItemGrpc))..requestFocus();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionArea), findsOneWidget);
    await _press(tester, .arrowDown);
    final retry = Focus.of(tester.element(find.text('点击重试')));
    expect(primaryFocus, same(retry));
    await _press(tester, .arrowDown);
    expect(primaryFocus, same(retry));
    await _press(tester, .select);
    expect(retries, 1);
    await _press(tester, .arrowUp);
    expect(primaryFocus, same(card));
  });

  testWidgets('removing the fold footer restores the card before new replies', (
    tester,
  ) async {
    await _show(
      tester,
      Scaffold(
        body: TvReadOnlyHeader(
          title: TextButton(onPressed: () {}, child: const Text('评论详情')),
          body: const TvReplyReader(child: _FoldThread()),
        ),
      ),
    );
    final card = _cardFocus(tester, find.byType(ReplyItemGrpc))..requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, .arrowUp);
    expect(primaryFocus, same(card));
    await _press(tester, .arrowDown);
    final footer = Focus.of(tester.element(find.text('展开折叠评论')));
    expect(primaryFocus, same(footer));
    await _press(tester, .arrowDown);
    expect(primaryFocus, same(footer));
    await _press(tester, .select);
    expect(find.text('展开折叠评论'), findsNothing);
    expect(find.text('没有更多了'), findsOneWidget);
    expect(footer.parent, isNull);
    expect(primaryFocus, same(card));
    final added = _cardFocus(tester, find.byType(ReplyItemGrpc).last);
    await _press(tester, .arrowDown);
    expect(primaryFocus, same(added));
    await _press(tester, .arrowDown);
    expect(primaryFocus, same(added));
    await _press(tester, .arrowUp);
    expect(primaryFocus, same(card));
  });

  testWidgets(
    'thread cards open instantly, scroll both ways and restore focus',
    (
      tester,
    ) async {
      final limit = ReplyItemGrpc.replyLengthLimit;
      addTearDown(() => ReplyItemGrpc.replyLengthLimit = limit);
      ReplyItemGrpc.replyLengthLimit = 3;
      await _show(
        tester,
        Scaffold(
          body: TvReplyReader(
            child: ListView(
              children: [
                for (var i = 0; i < 3; i++)
                  ReplyItemGrpc(
                    replyLevel: 2,
                    tvDetail: true,
                    actionsInMenu: true,
                    replyItem: ReplyInfo(
                      id: Int64(i + 1),
                      member: Member(name: '作者$i'),
                      content: Content(
                        message: i == 1 ? '跟评全文\n' * 80 : '内容$i',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      final cards = find.byType(ReplyItemGrpc);
      final scope = FocusScope.of(tester.element(cards.first));
      final nodes =
          scope.traversalDescendants
              .where(
                (node) =>
                    node.context
                        ?.findAncestorWidgetOfExactType<ReplyItemGrpc>() !=
                    null,
              )
              .toList()
            ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      expect(nodes, hasLength(3));
      nodes.first.requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, .arrowDown);
      expect(primaryFocus, same(nodes[1]));
      await _press(tester, .select);
      final dialog = find.byType(Dialog);
      _expectInstant(tester, dialog);
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.descendant(
              of: dialog,
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .controller!;
      expect(scroll.offset, 0);
      await _press(tester, .arrowDown);
      expect(scroll.offset, greaterThan(0));
      final offset = scroll.offset;
      final reader = primaryFocus!;
      await _press(tester, .contextMenu);
      _expectInstant(tester, find.byType(SimpleDialog));
      await _back(tester);
      expect(find.byType(SimpleDialog), findsNothing);
      expect(primaryFocus, same(reader));
      expect(scroll.offset, offset);
      await _press(tester, .arrowUp);
      expect(scroll.offset, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(primaryFocus, same(nodes[1]));
      await _press(tester, .arrowDown);
      expect(primaryFocus, same(nodes.last));
      await _press(tester, .arrowUp);
      expect(primaryFocus, same(nodes[1]));
    },
  );
}
