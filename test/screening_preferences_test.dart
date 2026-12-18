import 'dart:io';

import 'package:PiliPlus/services/screening/preferences.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('screening_prefs_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  tearDown(() async {
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('exportSettings exports only whitelisted general settings', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.appLanguage: 'zh',
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.danmakuOpacity: 0.8,
      SettingBoxKey.tabBarSort: ['home', 'dynamic'],
      // Credentials, account identifiers, local paths and device parameters
      // must never leave the device.
      SettingBoxKey.webdavUsername: 'user',
      SettingBoxKey.webdavPassword: 'secret',
      SettingBoxKey.webdavUri: 'https://dav.example.test',
      SettingBoxKey.webdavDirectory: '/backup',
      SettingBoxKey.buvid: 'device-id',
      SettingBoxKey.quickFavId: 12345,
      SettingBoxKey.blockUserID: 'uid',
      SettingBoxKey.windowSize: [1920, 1080],
      SettingBoxKey.windowPosition: [0, 0],
      SettingBoxKey.desktopVolume: 80,
      SettingBoxKey.uiScale: 1.25,
      SettingBoxKey.downloadPath: '/storage/downloads',
      SettingBoxKey.imageSavePath: '/storage/images',
      SettingBoxKey.appFont: '/storage/fonts/custom.ttf',
      SettingBoxKey.tvResolutionCodecs: {'1080': 'HEVC'},
      SettingBoxKey.tvUpdateProxy: 'http://proxy.example.test',
      SettingBoxKey.systemProxyHost: '127.0.0.1',
      SettingBoxKey.systemProxyPort: 7890,
      SettingBoxKey.hardwareDecoding: true,
      SettingBoxKey.tvMultichannelDb: 15,
      SettingBoxKey.tvPassthrough: true,
      SettingBoxKey.playerVolume: 0.8,
      SettingBoxKey.tvEnableHdr: true,
      SettingBoxKey.touchSlopH: 12.0,
      SettingBoxKey.angleDegrees: 30,
    });

    final exported = Preferences.exportSettings();

    expect(exported, {
      SettingBoxKey.appLanguage: 'zh',
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.danmakuOpacity: 0.8,
      SettingBoxKey.tabBarSort: ['home', 'dynamic'],
    });
    expect(exported.keys, everyElement(isIn(Preferences.whitelist)));
  });

  test('exportSettings returns a detached copy', () async {
    await GStorage.setting.put(SettingBoxKey.tabBarSort, ['home', 'dynamic']);

    final first = Preferences.exportSettings();
    (first[SettingBoxKey.tabBarSort] as List).add('mine');

    expect(GStorage.setting.get(SettingBoxKey.tabBarSort), ['home', 'dynamic']);
    expect(Preferences.exportSettings()[SettingBoxKey.tabBarSort], [
      'home',
      'dynamic',
    ]);
  });

  test('importSettings applies whitelist entries and ignores the rest', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.danmakuOpacity: 0.5,
      SettingBoxKey.webdavPassword: 'keep-secret',
      SettingBoxKey.windowSize: [800, 600],
    });

    await Preferences.importSettings({
      SettingBoxKey.themeMode: 2,
      SettingBoxKey.appLanguage: 'en',
      SettingBoxKey.danmakuOpacity: 0.9,
      SettingBoxKey.webdavPassword: 'overwritten',
      SettingBoxKey.webdavUsername: 'attacker',
      SettingBoxKey.buvid: 'other-device',
      SettingBoxKey.windowSize: [1280, 720],
      SettingBoxKey.downloadPath: '/tmp',
      SettingBoxKey.hardwareDecoding: true,
      'notARealSetting': 'ignored',
    });

    expect(GStorage.setting.get(SettingBoxKey.themeMode), 2);
    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'en');
    expect(GStorage.setting.get(SettingBoxKey.danmakuOpacity), 0.9);
    expect(GStorage.setting.get(SettingBoxKey.webdavPassword), 'keep-secret');
    expect(GStorage.setting.containsKey(SettingBoxKey.webdavUsername), isFalse);
    expect(GStorage.setting.containsKey(SettingBoxKey.buvid), isFalse);
    expect(GStorage.setting.get(SettingBoxKey.windowSize), [800, 600]);
    expect(GStorage.setting.containsKey(SettingBoxKey.downloadPath), isFalse);
    expect(GStorage.setting.containsKey(SettingBoxKey.hardwareDecoding), isFalse);
    expect(GStorage.setting.containsKey('notARealSetting'), isFalse);

    final snapshot = GStorage.localCache.get(Preferences.snapshotKey);
    expect(snapshot, isA<Map>());
    expect((snapshot as Map)[SettingBoxKey.themeMode], 1);
    expect(snapshot[SettingBoxKey.danmakuOpacity], 0.5);
  });

  test('failed import restores the local snapshot and rethrows', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.danmakuOpacity: 0.5,
      SettingBoxKey.webdavPassword: 'keep-secret',
    });

    await expectLater(
      Preferences.importSettings({
        SettingBoxKey.themeMode: 2,
        SettingBoxKey.appLanguage: 'en',
        SettingBoxKey.danmakuOpacity: Object(),
      }),
      throwsA(isA<HiveError>()),
    );

    expect(GStorage.setting.get(SettingBoxKey.themeMode), 1);
    expect(GStorage.setting.get(SettingBoxKey.danmakuOpacity), 0.5);
    expect(GStorage.setting.containsKey(SettingBoxKey.appLanguage), isFalse);
    expect(GStorage.setting.get(SettingBoxKey.webdavPassword), 'keep-secret');

    final snapshot = GStorage.localCache.get(Preferences.snapshotKey);
    expect(snapshot, isA<Map>());
    final saved = snapshot as Map;
    expect(saved[SettingBoxKey.themeMode], 1);
    expect(saved[SettingBoxKey.danmakuOpacity], 0.5);
    expect(saved.containsKey(SettingBoxKey.webdavPassword), isFalse);
  });
}
