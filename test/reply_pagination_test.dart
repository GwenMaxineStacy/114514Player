import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show DialogListReply, FoldCard, ReplyInfo;
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/reply/reply_footer_mixin.dart';
import 'package:PiliPlus/pages/video/reply_reply/controller.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

ReplyInfo _reply(int id, [int parent = 1]) =>
    ReplyInfo(id: Int64(id), parent: Int64(parent), root: Int64(1));

Success<DialogListReply> _page(List<ReplyInfo> items, [String offset = '']) =>
    Success(
      DialogListReply(
        replies: items,
        paginationReply: FeedPaginationReply(nextOffset: offset),
      ),
    );

class _Controller extends VideoReplyReplyController {
  _Controller()
    : super(
        hasRoot: false,
        id: null,
        oid: 1,
        rpid: 1,
        dialog: 2,
        replyType: 1,
      );

  final requests = <String?>[];
  final pages = <FutureOr<LoadingState>>[];
  int? jumped;
  int folds = 0;

  @override
  Future<LoadingState> customGetData() async {
    requests.add(nextOffset);
    return pages.removeAt(0);
  }

  @override
  void jumpToItem(int index) => jumped = index;

  @override
  Future<void> loadFoldList({bool toast = true}) async {
    folds++;
    // The fold mixin retains the card on failure.
  }
}

class _Footer extends StatefulWidget {
  const _Footer(this.controller);
  final _Controller controller;

  @override
  State<_Footer> createState() => _FooterState();
}

class _FooterState extends State<_Footer>
    with ReplyFooterMixin<_Footer, dynamic> {
  @override
  _Controller get controller => widget.controller;

  @override
  ColorScheme get colorScheme => ColorScheme.of(context);

  @override
  Widget build(BuildContext context) => Obx(() {
    final replies = controller.loadingState.value.data!;
    return ListView.builder(
      itemCount: replies.length + 1,
      itemBuilder: (_, index) => index == replies.length
          ? buildFooter()
          : Text('reply ${replies[index].id}'),
    );
  });
}

void main() {
  late _Controller controller;
  setUp(() => controller = _Controller());

  test(
    'stale indices are ignored and removal by ID uses the current list',
    () async {
      final old = _reply(2);
      controller
        ..removeById(old)
        ..onRemove(0, old, null);
      controller.pages.add(_page([_reply(3), _reply(2)]));
      await controller.queryData();
      controller.count.value = 2;
      controller
        ..onRemove(0, old, null)
        ..onRemove(-1, old, null)
        ..onRemove(2, old, null);
      expect(controller.count.value, 2);
      controller
        ..removeById(old)
        ..removeById(old);
      expect(controller.loadingState.value.data!.single.id, Int64(3));
      expect(controller.count.value, 1);
    },
  );

  test(
    'nested removal checks current parent and child before mutation',
    () async {
      final current = _reply(2)..replies.add(_reply(4, 2));
      final stale = _reply(2)..replies.add(_reply(5, 2));
      controller.pages.add(_page([current]));
      await controller.queryData();
      controller
        ..onRemove(0, stale, 0)
        ..onRemove(0, current, 1)
        ..onRemove(0, _reply(3)..replies.add(_reply(4, 2)), 0);
      expect(current.replies.single.id, Int64(4));
      controller.onRemove(0, current, 0);
      expect(current.replies, isEmpty);
    },
  );

  test('failed parent lookup can resume at the same cursor', () async {
    controller.pages.addAll([
      _page([_reply(3)], 'a'),
      const Error('failed'),
      _page([_reply(2)]),
    ]);
    await controller.queryData();
    expect(await controller.jumpToParent(Int64(2)), ParentJumpResult.failed);
    expect(await controller.jumpToParent(Int64(2)), ParentJumpResult.found);
    expect(controller.requests, [null, 'a', 'a']);
  });

  test(
    'deleting from a dialog preserves unknown count and cursor paging',
    () async {
      final item = _reply(2);
      controller.pages.addAll([
        _page([item], 'a'),
        _page([_reply(3)], 'b'),
      ]);
      await controller.queryData();
      controller.onRemove(0, item, null);
      await controller.onLoadMore();
      expect(controller.count.value, -1);
      expect(controller.isEnd, isFalse);
      expect(controller.nextOffset, 'b');
    },
  );

  test(
    'parent chain follows IDs in either direction and stops at cycles',
    () async {
      controller.pages.add(_page([_reply(4, 3), _reply(2, 3), _reply(3, 2)]));
      await controller.queryData();
      final chain = controller.getParentChain(0, _reply(1));
      expect(chain.map((item) => item.id.toInt()), [1, 2, 3, 4]);
    },
  );

  test('parent lookup joins scrolling and traverses empty pages', () async {
    final pending = Completer<LoadingState>();
    controller.pages.addAll([
      _page([_reply(5, 2)], 'a'),
      pending.future,
      _page([_reply(2)], 'b'),
    ]);
    await controller.queryData();
    final scrolling = controller.onLoadMore();
    final result = controller.jumpToParent(Int64(2));
    pending.complete(_page([], 'b'));
    await scrolling;
    expect(await result, ParentJumpResult.found);
    expect(controller.jumped, 1);
    expect(
      await controller.jumpToParent(Int64(7)),
      ParentJumpResult.unavailable,
    );
    expect(controller.requests, [null, 'a', 'b']);
  });

  test('refresh cancels a pending parent lookup', () async {
    final pending = Completer<LoadingState>();
    controller.pages.addAll([
      _page([_reply(5)], 'a'),
      pending.future,
      _page([_reply(6)]),
    ]);
    await controller.queryData();
    final result = controller.jumpToParent(Int64(2));
    final refresh = controller.onRefresh();
    pending.complete(_page([_reply(2)]));
    await refresh;
    expect(await result, ParentJumpResult.cancelled);
    expect(controller.jumped, isNull);
    expect(controller.requests, [null, 'a', null]);
  });

  testWidgets('tree fetch stops after page and fold failures', (tester) async {
    controller.pages.addAll([
      _page([_reply(3)], 'a'),
      const Error('failed'),
    ]);
    await controller.queryData();
    controller.nextReplyRound();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.requests, [null, 'a']);
    expect(controller.inFetchReply, isFalse);
    controller
      ..isEnd = true
      ..foldCard = FoldCard()
      ..nextReplyRound();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.folds, 1);
    expect(controller.inFetchReply, isFalse);
  });

  testWidgets('footer preserves replies and retries same cursor only on tap', (
    tester,
  ) async {
    controller.pages.addAll([
      _page([_reply(3)], 'a'),
      const Error('failed'),
      _page([_reply(2)]),
    ]);
    await controller.queryData();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: _Footer(controller))),
    );
    await tester.pumpAndSettle();
    expect(find.text('reply 3'), findsOneWidget);
    expect(controller.requests, [null, 'a']);
    await tester.tap(find.text('加载失败，点击重试'));
    await tester.pumpAndSettle();
    expect(controller.requests, [null, 'a', 'a']);
    expect(find.text('reply 2'), findsOneWidget);
    expect(find.text('没有更多了'), findsOneWidget);
  });
}
