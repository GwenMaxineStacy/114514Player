import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart';
import 'package:PiliPlus/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show Msg, MsgType;
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, Member, Picture, ReplyInfo;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show OpusPicModel;
import 'package:PiliPlus/pages/dynamics/widgets/dynamic_pictures.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/chat_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _first = 'https://example.org/first.jpg';
const _second = 'https://example.org/second.jpg';

class _Account extends Fake implements LoginAccount {
  @override
  int get mid => 42;

  @override
  bool get isLogin => true;
}

Future<void> _show(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  for (final url in [_first, _second]) {
    for (final provider in <ImageProvider>[
      CachedNetworkImageProvider(url),
      ResizeImage(
        CachedNetworkImageProvider(ImageUtils.thumbnailUrl(url)),
        width: 120,
      ),
    ]) {
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final image = await tester.runAsync(
        () => createTestImage(width: 120, height: 120),
      );
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );
      addTearDown(() => imageCache.evict(key));
    }
  }
  await tester.pumpWidget(
    GetMaterialApp(
      defaultTransition: Transition.noTransition,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(navigationMode: .directional),
        child: child!,
      ),
      home: const Scaffold(),
    ),
  );
  await tester.pumpAndSettle();
  Get.to(
    () => Scaffold(body: Center(child: child)),
    routeName: '/dynamicDetail',
  );
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(
    key,
    physicalKey: key == LogicalKeyboardKey.goBack
        ? PhysicalKeyboardKey.escape
        : null,
  );
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  expect(await tester.binding.handlePopRoute(), isTrue);
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 350));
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
    GlobalData().imgQuality = 100;
  });
  tearDown(Get.reset);
  tearDownAll(() async {
    isTelevision = previous;
    await Hive.close();
  });

  testWidgets('post grid opens the selected picture and restores its focus', (
    tester,
  ) async {
    final oldPreview = ImageGridView.horizontalPreview;
    ImageGridView.horizontalPreview = true;
    addTearDown(() => ImageGridView.horizontalPreview = oldPreview);
    final pictures = dynamicPictures([
      OpusPicModel(url: _first, width: 120, height: 120),
      OpusPicModel(url: ' '),
      OpusPicModel(src: _second, width: 120, height: 120),
    ]);
    await _show(
      tester,
      SizedBox(
        width: 245,
        height: 180,
        child: MiniScaffold(body: ImageGridView(picArr: pictures)),
      ),
    );
    expect(Get.currentRoute, '/dynamicDetail');
    final thumbnail = Focus.of(
      tester.element(find.byType(NetworkImgLayer).last),
    )..requestFocus();
    await tester.pump();
    await _press(tester, .select);
    final gallery = find.byType(GalleryViewer);
    expect(tester.getSize(gallery), const Size(800, 600));
    expect(tester.widget<GalleryViewer>(gallery).sources.last.url, _second);
    expect(find.text('2/2'), findsOneWidget);
    await _press(tester, .arrowRight);
    expect(find.text('2/2'), findsOneWidget);
    await _press(tester, .arrowLeft);
    expect(find.text('1/2'), findsOneWidget);
    await _press(tester, .arrowLeft);
    expect(find.text('1/2'), findsOneWidget);
    await _press(tester, .arrowRight);
    expect(find.text('2/2'), findsOneWidget);
    await _press(tester, .goBack);
    await tester.pump(const Duration(milliseconds: 350));
    expect(gallery, findsNothing);
    expect(thumbnail.hasPrimaryFocus, isTrue);
  });

  testWidgets('OK on a picture message opens the image with one focus stop', (
    tester,
  ) async {
    var menus = 0;
    await _show(
      tester,
      ChatItem(
        item: Msg(
          msgType: MsgType.EN_MSG_TYPE_PIC.value,
          content: '{"url":"$_first","width":120,"height":120}',
        ),
        eInfos: null,
        onLongPress: () => menus++,
        onSecondaryTapUp: null,
        isOwner: false,
      ),
    );
    final scope = FocusScope.of(tester.element(find.byType(ChatItem)));
    final message = scope.traversalDescendants.singleWhere(
      (node) => node.context?.findAncestorWidgetOfExactType<ChatItem>() != null,
    )..requestFocus();
    await tester.pump();
    await _press(tester, .enter);
    expect(menus, 0);
    expect(find.text('1/1'), findsOneWidget);
    final image = find.descendant(
      of: find.byType(GalleryViewer),
      matching: find.byType(RawImage),
    );
    expect(tester.widget<RawImage>(image).fit, BoxFit.contain);
    await _back(tester);
    expect(message.hasPrimaryFocus, isTrue);
  });

  testWidgets('reply reader survives preview from OK and the picture menu', (
    tester,
  ) async {
    final slot = AccountType.main.index;
    final original = Accounts.accountMode[slot];
    Accounts.accountMode[slot] = _Account();
    addTearDown(() => Accounts.accountMode[slot] = original);
    await _show(
      tester,
      ListView(
        children: [
          ReplyItemGrpc(
            replyLevel: 2,
            tvDetail: true,
            actionsInMenu: true,
            replyItem: ReplyInfo(
              id: Int64(2),
              mid: Int64(17),
              member: Member(mid: Int64(17), name: '作者'),
              content: Content(
                message: '评论',
                pictures: [
                  Picture(imgSrc: _first, imgWidth: 120, imgHeight: 120),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final scope = FocusScope.of(tester.element(find.byType(ReplyItemGrpc)));
    final card = scope.traversalDescendants.singleWhere(
      (node) =>
          node.context?.findAncestorWidgetOfExactType<ReplyItemGrpc>() != null,
    )..requestFocus();
    await tester.pump();
    await _press(tester, .select);
    final reader = primaryFocus;
    await _press(tester, .select);
    expect(find.text('1/1'), findsOneWidget);
    await _back(tester);
    expect(primaryFocus, same(reader));
    await _press(tester, .contextMenu);
    await tester.tap(find.text('查看图片'));
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await _back(tester);
    expect(primaryFocus, same(reader));
    await _back(tester);
    expect(card.hasPrimaryFocus, isTrue);
  });
}
