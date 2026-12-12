import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/grpc/bilibili/app/interfaces/v1.pb.dart' show Arc;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/pages/member_search/child/widgets/search_archive_grpc.dart';
import 'package:PiliPlus/pages/member_video/widgets/video_card_h_member_video.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, GetMaterialApp, GetResetExt, RxBool;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Search extends HorizontalVideoModel {}

class _Home extends BaseRcmdVideoItemModel {}

class _LoggedIn extends Fake implements LoginAccount {
  @override
  bool get isLogin => true;
}

const _cover = 'https://example.invalid/cover.jpg';

Widget _card(String kind, String? cover) {
  if (kind == 'archive') {
    final result = Arc();
    result.ensureArchive()
      ..aid = Int64(123)
      ..title = 'archive'
      ..pic = cover ?? '';
    return SearchArchiveGrpc(item: result);
  }
  if (kind == 'member') {
    return VideoCardHMemberVideo(
      videoItem: SpaceArchiveItem.fromJson({
        'title': kind,
        'cover': cover,
        'bvid': 'BVmember',
        'first_cid': 1,
      }),
    );
  }
  final BaseVideoItemModel item =
      (switch (kind) {
          'home' => _Home()..goto = 'av',
          'picture' => _Home()..goto = 'picture',
          _ => _Search(),
        })
        ..title = kind
        ..cover = cover
        ..bvid = 'BV$kind'
        ..cid = 1
        ..pubdate = 1700000000
        ..owner = Owner(name: 'Uploader', mid: 42)
        ..stat = Stat.fromJson({'view': 1, 'danmaku': 2});
  return item is _Home
      ? VideoCardV(videoItem: item)
      : VideoCardH(videoItem: item as _Search);
}

Future<void> _mount(WidgetTester tester, String kind, String? cover) async {
  await tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(navigationMode: .directional),
        child: child!,
      ),
      home: Scaffold(
        body: SizedBox(
          width: kind == 'home' || kind == 'picture' ? 240 : 480,
          height: kind == 'home' || kind == 'picture' ? 270 : 120,
          child: _card(kind, cover),
        ),
      ),
    ),
  );
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  await tester.pumpAndSettle();
}

void main() {
  final previous = isTelevision;
  final account = Accounts.main;
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    await GStorage.setting.put(SettingBoxKey.enableAi, true);
  });
  tearDownAll(Hive.close);
  setUp(() {
    isTelevision = true;
    MineController.anonymity = RxBool(false);
    Accounts.accountMode[AccountType.main.index] = _LoggedIn();
  });
  tearDown(() {
    Accounts.accountMode[AccountType.main.index] = account;
    isTelevision = previous;
    Get.reset();
  });

  for (final kind in ['home', 'search', 'archive', 'member']) {
    for (final cover in [_cover, null]) {
      testWidgets('TV $kind menu, preview ${cover != null}', (tester) async {
        await _mount(tester, kind, cover);
        final focus = primaryFocus!;
        expect(find.byIcon(Icons.more_vert_outlined), findsNothing);
        expect(find.byType(PopupMenuButton<void>), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await tester.pumpAndSettle();
        final bvid = kind == 'archive' ? IdUtils.av2bv(123) : 'BV$kind';
        final expected = [
          if (cover != null) '预览封面',
          bvid,
          '稍后再看',
          if (kind != 'archive') ...[
            'AI总结',
            if (kind != 'member') ...['访问：Uploader', '不感兴趣', '拉黑：Uploader'],
            '进入无痕模式',
          ],
        ];
        expect(
          find.byType(PopupMenuItem<void>),
          findsNWidgets(expected.length),
        );
        for (final title in expected) {
          expect(find.text(title), findsOneWidget);
        }
        expect(
          Focus.of(tester.element(find.text(expected.first))).hasFocus,
          isTrue,
        );
        if (cover != null) {
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          expect(
            tester.widget<SelectionText>(find.byType(SelectionText)).data,
            kind,
          );
          expect(find.byTooltip('保存封面图'), findsOneWidget);
        } else {
          for (final label in expected.skip(1)) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await tester.pumpAndSettle();
            expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
          }
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(focus.hasPrimaryFocus, isTrue);
      });
    }
  }

  testWidgets('TV picture with a cover offers preview alone', (tester) async {
    await _mount(tester, 'picture', _cover);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.tvContentsMenu,
      physicalKey: PhysicalKeyboardKey.contextMenu,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<void>), findsOneWidget);
    expect(find.text('预览封面'), findsOneWidget);
  });

  testWidgets('TV empty cover retains anonymous video actions', (tester) async {
    Accounts.accountMode[AccountType.main.index] = account;
    await _mount(tester, 'search', '');
    await tester.sendKeyEvent(
      LogicalKeyboardKey.tvMediaContext,
      physicalKey: PhysicalKeyboardKey.contextMenu,
      platform: 'web',
    );
    await tester.pumpAndSettle();
    expect(find.text('预览封面'), findsNothing);
    expect(find.text('稍后再看'), findsNothing);
    expect(find.text('BVsearch'), findsOneWidget);
    expect(find.text('不感兴趣'), findsOneWidget);
  });

  testWidgets('phone archive keeps its two touch actions', (tester) async {
    isTelevision = false;
    await _mount(tester, 'archive', _cover);
    await tester.tap(find.byIcon(Icons.more_vert_outlined));
    await tester.pumpAndSettle();
    expect(find.text(IdUtils.av2bv(123)), findsOneWidget);
    expect(find.text('稍后再看'), findsOneWidget);
    expect(find.text('预览封面'), findsNothing);
  });
}
