import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/view.dart';
import 'package:PiliPlus/pages/video/widgets/tv_video_detail_focus.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart'
    show Get, GetxController, GetResetExt, Inst, RxInt, RxList;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Entry extends BiliDownloadEntryInfo {
  _Entry(String name)
    : super(
        title: name,
        ownerName: '作者',
        ownerId: 7,
        isCompleted: true,
        totalBytes: 100,
        downloadedBytes: 100,
        guessedTotalBytes: 100,
        totalTimeMilli: 60000,
        cover: '',
        preferedVideoQuality: 80,
        danmakuCount: 0,
        avid: 1,
        bvid: 'BV1',
      ) {
    entryDirPath = 'test/missing-offline-cover';
  }

  final selected = <String>[];
  @override
  Map<String, VoidCallback> get moreActions => {
    for (final label in super.moreActions.keys)
      label: () => selected.add(label),
  };
}

class _Offline extends GetxController implements LocalIntroController {
  @override
  final index = RxInt(0);
  @override
  final list = RxList<BiliDownloadEntryInfo>([_Entry('当前'), _Entry('下一集')]);
  final plays = <(int, BiliDownloadEntryInfo?)>[];
  @override
  void playIndex(int index, {BiliDownloadEntryInfo? entry}) {
    plays.add((index, entry));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);
  late _Offline controller;
  late _Entry next;
  const menu = Icons.more_vert_outlined;
  Future<void> mount(WidgetTester tester, {required bool tv}) async {
    final previous = isTelevision;
    isTelevision = tv;
    addTearDown(() {
      Get.reset();
      isTelevision = previous;
    });
    controller = _Offline();
    next = controller.list.last as _Entry;
    Get.put<LocalIntroController>(controller, tag: 'offline');
    const panel = CustomScrollView(
      slivers: [LocalIntroPanel(heroTag: 'offline')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: tv
              ? TvVideoDetailFocus(
                  fullScreen: false,
                  onMenu: (itemMenu) {
                    expect(itemMenu, isNotNull);
                    itemMenu!();
                  },
                  child: panel,
                )
              : panel,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'TV offline rows expose only the row and route MENU to the focused entry',
    (tester) async {
      await mount(tester, tv: true);
      expect(find.byIcon(menu), findsNothing);
      expect(find.byType(TvContextMenu), findsNWidgets(2));
      final row = Focus.of(
        tester.element(find.text('下一集')),
        createDependency: false,
      )..requestFocus();
      await tester.pumpAndSettle();
      expect(row.hasPrimaryFocus, isTrue);
      expect(row.traversalDescendants, isEmpty);
      for (final cancel in [true, false]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await tester.pumpAndSettle();
        expect(find.byType(SimpleDialog), findsOneWidget);
        for (final label in next.moreActions.keys) {
          expect(find.text(label), findsOneWidget);
        }
        if (cancel) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        }
        await tester.pumpAndSettle();
        expect(find.byType(SimpleDialog), findsNothing);
        expect(row.hasPrimaryFocus, isTrue);
        expect(next.selected, cancel ? <String>[] : ['查看详情页']);
        expect(controller.plays, isEmpty);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.plays, [(1, next)]);
    },
  );

  testWidgets('mobile keeps per-row three dots, popup selection and playback', (
    tester,
  ) async {
    await mount(tester, tv: false);
    expect(find.byType(TvContextMenu), findsNothing);
    expect(find.byIcon(menu), findsNWidgets(2));
    await tester.tap(find.byIcon(menu).last);
    await tester.pumpAndSettle();
    for (final label in next.moreActions.keys) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('访问：作者'));
    await tester.pumpAndSettle();
    expect(next.selected, ['访问：作者']);
    expect(controller.plays, isEmpty);
    await tester.tap(find.text('当前'));
    await tester.pumpAndSettle();
    expect(controller.plays, isEmpty);
    await tester.tap(find.text('下一集'));
    await tester.pumpAndSettle();
    expect(controller.plays, [(1, next)]);
  });
}
