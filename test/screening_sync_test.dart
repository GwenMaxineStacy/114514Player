import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/screening/cloud.dart';
import 'package:PiliPlus/services/screening/sync.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _FakeCloud {
  _FakeCloud(this.data);

  Map<String, dynamic>? data;
  final List<Map<String, dynamic>> writes = [];
  int reads = 0;
  Future<void> Function(int readIndex)? onRead;
  Future<void> Function(Map<String, dynamic> value)? onWrite;

  Future<Map<String, dynamic>?> read() async {
    final index = reads++;
    await onRead?.call(index);
    return data == null ? null : _copyMap(data!);
  }

  Future<void> write(Map<String, dynamic> value) async {
    await onWrite?.call(value);
    final copy = _copyMap(value);
    writes.add(copy);
    data = copy;
  }
}

Map<String, dynamic> _copyMap(Map<String, dynamic> value) {
  return jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
}

Map<String, dynamic> _config(
  _FakeCloud cloud, {
  String deviceId = 'device-a',
}) {
  return {
    'cloud': cloud,
    'deviceId': deviceId,
    'token': 'secret-cloud-token',
  };
}

String _ratingsKey(String accountId) => 'screening.ratings.$accountId';

String _screeningConfigKey(String accountId) => 'screening.config.$accountId';

Map<String, dynamic> _rating(
  String bvid, {
  String title = 'Title',
  int uid = 42,
  num quality = 5,
  num interest = 8,
  String reason = 'reason',
  int updated = 1,
  String profileHash = 'profile-hash',
}) {
  return {
    'bvid': bvid,
    'title': title,
    'uid': uid,
    'quality': quality,
    'interest': interest,
    'reason': reason,
    'updated': updated,
    'profileHash': profileHash,
  };
}

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('screening_sync_');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
  });

  tearDown(() async {
    await GStorage.setting.clear();
    await GStorage.localCache.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('backup filters settings and rating fields strictly', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.appLanguage: 'zh',
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.webdavPassword: 'keep-this-secret-local',
      SettingBoxKey.webdavUri: 'https://dav.example.test',
    });
    await GStorage.localCache.put(_ratingsKey('uid:42'), {
      'BV1': {
        ..._rating('BV1'),
        'extra': 'must not leave the device',
      },
      'BV2': {
        ..._rating('BV2'),
      }..remove('profileHash'),
      'BV3': {
        ..._rating('BV3'),
        'uid': '42',
      },
    });

    final cloud = _FakeCloud(null);
    await ScreenSync.run(_config(cloud), 'uid:42', 'backup');

    final remote = cloud.data!;
    expect(remote['account'], 'uid:42');
    expect(remote['preferences'], {
      SettingBoxKey.appLanguage: 'zh',
      SettingBoxKey.themeMode: 1,
    });
    expect(remote['ratings'], {'BV1': _rating('BV1')});
    expect(
      (remote['ratings'] as Map)['BV1'].keys.toSet(),
      {
        'bvid',
        'title',
        'uid',
        'quality',
        'interest',
        'reason',
        'updated',
        'profileHash',
      },
    );

    final wire = jsonEncode(remote);
    expect(wire, isNot(contains('keep-this-secret-local')));
    expect(wire, isNot(contains('secret-cloud-token')));
    expect(wire, isNot(contains('dav.example.test')));
    expect(wire, isNot(contains('must not leave the device')));
    expect(remote.containsKey('cloud'), isFalse);

    final local = GStorage.localCache.get(_ratingsKey('uid:42')) as Map;
    expect(local.keys, ['BV1']);
    expect(local['BV1'], _rating('BV1'));
  });

  test(
    'sync merges ratings by BV timestamp and keeps concurrent local work',
    () async {
      await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BVnewerLocal': _rating('BVnewerLocal', updated: 200),
        'BVlocalOnly': _rating('BVlocalOnly', updated: 150),
        'BVnewerRemote': _rating('BVnewerRemote', updated: 100),
        'BVtie': _rating('BVtie', title: 'local', updated: 10),
      });

      final cloud =
          _FakeCloud({
              'account': 'acc',
              'preferences': {SettingBoxKey.appLanguage: 'zh'},
              'ratings': {
                'BVnewerRemote': _rating('BVnewerRemote', updated: 300),
                'BVnewerLocal': _rating('BVnewerLocal', updated: 100),
                'BVremoteOnly': _rating('BVremoteOnly', updated: 50),
                'BVtie': _rating('BVtie', title: 'remote', updated: 10),
              },
            })
            ..onRead = (index) async {
              if (index != 0) return;
              final current =
                  Map<String, dynamic>.from(
                      GStorage.localCache.get(_ratingsKey('acc')) as Map,
                    )
                    ..['BVconcurrent'] = _rating('BVconcurrent', updated: 999)
                    ..['BVnewerLocal'] = _rating(
                      'BVnewerLocal',
                      title: 'concurrent',
                      updated: 500,
                    );
              await GStorage.localCache.put(_ratingsKey('acc'), current);
            };

      await ScreenSync.run(_config(cloud), 'acc', 'sync');

      final local =
          GStorage.localCache.get(_ratingsKey('acc')) as Map<String, dynamic>;
      expect(local['BVconcurrent'], _rating('BVconcurrent', updated: 999));
      expect(
        local['BVnewerLocal'],
        _rating('BVnewerLocal', title: 'concurrent', updated: 500),
      );
      expect(
        local['BVnewerRemote'],
        _rating('BVnewerRemote', updated: 300),
      );
      expect(local['BVremoteOnly'], _rating('BVremoteOnly', updated: 50));
      expect(local['BVlocalOnly'], _rating('BVlocalOnly', updated: 150));
      expect(local['BVtie'], _rating('BVtie', title: 'local', updated: 10));

      final remote = cloud.data!;
      final remoteRatings = remote['ratings'] as Map<String, dynamic>;
      expect(
        remoteRatings['BVconcurrent'],
        _rating('BVconcurrent', updated: 999),
      );
      expect(
        remoteRatings['BVnewerLocal'],
        _rating('BVnewerLocal', title: 'concurrent', updated: 500),
      );
      expect(
        remoteRatings['BVnewerRemote'],
        _rating('BVnewerRemote', updated: 300),
      );
      expect(
        remoteRatings['BVremoteOnly'],
        _rating('BVremoteOnly', updated: 50),
      );
      expect(
        remoteRatings['BVlocalOnly'],
        _rating('BVlocalOnly', updated: 150),
      );
      expect(
        remoteRatings['BVtie'],
        _rating('BVtie', title: 'local', updated: 10),
      );
    },
  );

  test('automatic sync protects conflicting preference changes', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    final cloud = _FakeCloud({
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'zh'},
      'ratings': <String, dynamic>{},
    });
    await ScreenSync.run(_config(cloud), 'acc', 'sync');
    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');

    await GStorage.setting.put(SettingBoxKey.appLanguage, 'en');
    cloud.data = {
      ...cloud.data!,
      'preferences': {SettingBoxKey.appLanguage: 'ja'},
    };

    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'en');
    expect(
      (cloud.data!['preferences'] as Map)[SettingBoxKey.appLanguage],
      'ja',
    );
  });

  test('automatic sync applies remote-only preference changes', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    final cloud = _FakeCloud({
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'zh'},
      'ratings': <String, dynamic>{},
    });
    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    cloud.data = {
      ...cloud.data!,
      'preferences': {SettingBoxKey.appLanguage: 'ja'},
    };
    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'ja');
    expect(
      (cloud.data!['preferences'] as Map)[SettingBoxKey.appLanguage],
      'ja',
    );
  });

  test('automatic sync uploads local-only preference changes', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    final cloud = _FakeCloud({
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'zh'},
      'ratings': <String, dynamic>{},
    });
    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    await GStorage.setting.put(SettingBoxKey.appLanguage, 'en');
    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'en');
    expect(
      (cloud.data!['preferences'] as Map)[SettingBoxKey.appLanguage],
      'en',
    );
  });

  test(
    'backup keeps ten snapshots and restore uses a selected snapshot',
    () async {
      await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'first', updated: 100),
      });
      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud), 'acc', 'backup');
      final firstIds = await ScreenSync.snapshots(_config(cloud), 'acc');
      expect(firstIds, hasLength(1));
      final firstId = firstIds.single;

      await GStorage.setting.put(SettingBoxKey.appLanguage, 'en');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'second', updated: 200),
      });
      await ScreenSync.run(_config(cloud), 'acc', 'backup');
      final ids = await ScreenSync.snapshots(_config(cloud), 'acc');
      expect(ids, hasLength(2));
      expect(ids, contains(firstId));

      await GStorage.setting.put(SettingBoxKey.appLanguage, 'fr');
      await GStorage.localCache.delete(_ratingsKey('acc'));
      await ScreenSync.run(_config(cloud), 'acc', 'restore', firstId);

      expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
      final restored =
          GStorage.localCache.get(_ratingsKey('acc')) as Map<String, dynamic>;
      expect(restored['BV1'], _rating('BV1', title: 'first', updated: 100));
    },
  );

  test('backup trims snapshots to ten per device', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    final cloud = _FakeCloud(null);
    for (var i = 0; i < 12; i++) {
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'title-$i', updated: i),
      });
      await ScreenSync.run(_config(cloud), 'acc', 'backup');
    }

    final ids = await ScreenSync.snapshots(_config(cloud), 'acc');
    expect(ids, hasLength(10));
    expect(ids.toSet(), hasLength(10));
  });

  test('restore filters untrusted remote fields', () async {
    final cloud = _FakeCloud({
      'account': 'acc',
      'preferences': {
        SettingBoxKey.appLanguage: 'zh',
        SettingBoxKey.webdavPassword: 'must-not-be-imported',
        'unknownSetting': 'ignored',
      },
      'ratings': {
        'BVok': {..._rating('BVok'), 'extra': 'ignored'},
        'BVbadUpdated': {..._rating('BVbadUpdated'), 'updated': 'bad'},
        'BVmismatch': {..._rating('BVmismatch'), 'bvid': 'BVother'},
        'BVmissingField': {
          'bvid': 'BVmissingField',
          'title': 'incomplete',
        },
      },
    });

    await ScreenSync.run(_config(cloud), 'acc', 'restore');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
    expect(
      GStorage.setting.containsKey(SettingBoxKey.webdavPassword),
      isFalse,
    );
    expect(GStorage.setting.containsKey('unknownSetting'), isFalse);
    final local = GStorage.localCache.get(_ratingsKey('acc')) as Map;
    expect(local.keys, ['BVok']);
    expect(local['BVok'], _rating('BVok'));
  });

  test('snapshots returns an empty list without a remote document', () async {
    final cloud = _FakeCloud(null);
    expect(await ScreenSync.snapshots(_config(cloud), 'acc'), isEmpty);
  });

  test(
    'automatic sync skips cloud writes and snapshots when unchanged',
    () async {
      await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', updated: 100),
      });
      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud), 'acc', 'sync');
      expect(cloud.writes, hasLength(1));
      final before = jsonEncode(cloud.data);
      final beforeIds = await ScreenSync.snapshots(_config(cloud), 'acc');
      expect(beforeIds, hasLength(1));

      await ScreenSync.run(_config(cloud), 'acc', 'sync');

      expect(cloud.writes, hasLength(1));
      expect(jsonEncode(cloud.data), before);
      expect(await ScreenSync.snapshots(_config(cloud), 'acc'), beforeIds);
    },
  );

  test(
    'snapshots lists all devices and restore can select another device',
    () async {
      await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'first', updated: 100),
      });
      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud, deviceId: 'tv-a'), 'acc', 'backup');
      final firstId = (await ScreenSync.snapshots(
        _config(cloud),
        'acc',
      )).single;

      await GStorage.setting.put(SettingBoxKey.appLanguage, 'en');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'second', updated: 200),
      });
      await ScreenSync.run(
        _config(cloud, deviceId: 'phone-b'),
        'acc',
        'backup',
      );

      final all = await ScreenSync.snapshots(
        _config(cloud, deviceId: 'other-c'),
        'acc',
      );
      expect(all, hasLength(2));
      expect(all, contains(firstId));

      await GStorage.setting.put(SettingBoxKey.appLanguage, 'fr');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BVother': _rating('BVother', updated: 999),
      });
      await ScreenSync.run(
        _config(cloud, deviceId: 'other-c'),
        'acc',
        'restore',
        firstId,
      );

      expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
      final restored =
          GStorage.localCache.get(_ratingsKey('acc')) as Map<String, dynamic>;
      expect(restored.keys, ['BV1']);
      expect(restored['BV1'], _rating('BV1', title: 'first', updated: 100));
    },
  );

  test('restore replaces local whitelisted settings and ratings', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.appLanguage: 'zh',
      SettingBoxKey.themeMode: 1,
    });
    await GStorage.localCache.put(_ratingsKey('acc'), {
      'BVold': _rating('BVold', updated: 10),
    });
    final cloud = _FakeCloud({
      'version': 1,
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'ja'},
      'ratings': <String, dynamic>{},
    });

    await ScreenSync.run(_config(cloud), 'acc', 'restore');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'ja');
    expect(GStorage.setting.containsKey(SettingBoxKey.themeMode), isFalse);
    final local = GStorage.localCache.get(_ratingsKey('acc')) as Map;
    expect(local, isEmpty);
  });

  test('restore does not wipe local data when remote is missing', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    await GStorage.localCache.put(_ratingsKey('acc'), {
      'BV1': _rating('BV1'),
    });
    final cloud = _FakeCloud(null);

    await expectLater(
      ScreenSync.run(_config(cloud), 'acc', 'restore'),
      throwsStateError,
    );

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
    expect(
      (GStorage.localCache.get(_ratingsKey('acc')) as Map).keys,
      ['BV1'],
    );
  });

  test('future document versions are rejected without local changes', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    await GStorage.localCache.put(_ratingsKey('acc'), {
      'BV1': _rating('BV1', updated: 100),
    });
    final cloud = _FakeCloud({
      'version': 2,
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'ja'},
      'ratings': {
        'BV1': _rating('BV1', title: 'remote', updated: 999),
      },
    });

    await expectLater(
      ScreenSync.run(_config(cloud), 'acc', 'sync'),
      throwsFormatException,
    );
    await expectLater(
      ScreenSync.run(_config(cloud), 'acc', 'restore'),
      throwsFormatException,
    );
    await expectLater(
      ScreenSync.snapshots(_config(cloud), 'acc'),
      throwsFormatException,
    );

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
    expect(
      (GStorage.localCache.get(_ratingsKey('acc')) as Map)['BV1'],
      _rating('BV1', updated: 100),
    );
    expect(cloud.writes, isEmpty);
  });

  test('automatic sync retries a conditional write conflict', () async {
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
    await GStorage.localCache.put(_ratingsKey('acc'), {
      'BV1': _rating('BV1', updated: 100),
    });
    final cloud = _FakeCloud(null);
    var conflicts = 0;
    cloud.onWrite = (value) async {
      if (conflicts++ > 0) return;
      cloud.data = {
        'version': 1,
        'account': 'acc',
        'preferences': {SettingBoxKey.appLanguage: 'ja'},
        'ratings': {
          'BV2': _rating('BV2', updated: 300),
        },
      };
      throw const CloudConflictException('remote changed');
    };

    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    expect(cloud.writes, hasLength(1));
    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
    expect(
      (cloud.data!['preferences'] as Map)[SettingBoxKey.appLanguage],
      'ja',
    );
    final remoteRatings = cloud.data!['ratings'] as Map<String, dynamic>;
    expect(remoteRatings.keys.toSet(), {'BV1', 'BV2'});
    final local =
        GStorage.localCache.get(_ratingsKey('acc')) as Map<String, dynamic>;
    expect(local.keys.toSet(), {'BV1', 'BV2'});
  });

  test(
    'automatic sync commits local only after remote write succeeds',
    () async {
      await GStorage.setting.put(SettingBoxKey.appLanguage, 'zh');
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', title: 'local', updated: 999),
      });
      final cloud =
          _FakeCloud({
              'version': 1,
              'account': 'acc',
              'preferences': {SettingBoxKey.appLanguage: 'ja'},
              'ratings': {
                'BV1': _rating('BV1', title: 'remote', updated: 100),
              },
            })
            ..onWrite = (value) {
              throw const CloudConflictException('always conflict');
            };

      await expectLater(
        ScreenSync.run(_config(cloud), 'acc', 'sync'),
        throwsStateError,
      );

      expect(cloud.writes, isEmpty);
      expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
      expect(
        (GStorage.localCache.get(_ratingsKey('acc')) as Map)['BV1'],
        _rating('BV1', title: 'local', updated: 999),
      );
    },
  );
  test(
    'backup syncs only prompt and threshold from per-account config',
    () async {
      final localConfig = {
        'ai': true,
        'autoSync': true,
        'threshold': 65,
        'prompt': '优先推荐原创内容',
        'base': 'https://api.example.test/v1',
        'model': 'model-a',
        'key': 'sk-local-secret',
        'provider': 'webdav',
        'repo': 'owner/repo',
        'path': 'private-dir',
        'url': 'https://dav.example.test/root',
        'username': 'alice-local',
        'token': 'tok-local-secret',
      };
      await GStorage.localCache.put(
        _screeningConfigKey('uid:42'),
        localConfig,
      );

      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud), 'uid:42', 'backup');

      final remote = cloud.data!;
      expect(remote['version'], 1);
      expect(remote['account'], 'uid:42');
      expect(remote['config'], {
        'prompt': '优先推荐原创内容',
        'threshold': 65,
      });
      expect((remote['config'] as Map).keys.toSet(), {'prompt', 'threshold'});
      final wire = jsonEncode(remote);
      for (final secret in [
        'sk-local-secret',
        'tok-local-secret',
        'alice-local',
        'https://api.example.test/v1',
        'https://dav.example.test/root',
        'secret-cloud-token',
        'autoSync',
      ]) {
        expect(wire, isNot(contains(secret)));
      }
      expect(wire, isNot(contains('"ai"')));
      expect(
        GStorage.localCache.get(_screeningConfigKey('uid:42')),
        localConfig,
      );
    },
  );

  test('new device pulls prompt and threshold and reuses AI ratings', () async {
    const prompt = '原创优先，信息充分';
    final hash = sha256
        .convert(utf8.encode(jsonEncode(['v1', prompt])))
        .toString();
    await GStorage.localCache.put(_screeningConfigKey('acc'), {
      'ai': false,
      'threshold': 60,
      'prompt': prompt,
      'key': 'sk-owner',
      'token': 'tok-owner',
      'base': 'https://api.example.test/v1',
    });
    await GStorage.localCache.put(_ratingsKey('acc'), {
      'BV1': {..._rating('BV1', updated: 100), 'profileHash': hash},
    });
    final cloud = _FakeCloud(null);
    await ScreenSync.run(
      _config(cloud, deviceId: 'device-a'),
      'acc',
      'backup',
    );

    await GStorage.localCache.clear();
    await GStorage.localCache.put(_screeningConfigKey('acc'), {
      'ai': false,
      'autoSync': false,
      'key': 'sk-new-device',
      'token': 'tok-new-device',
    });
    await ScreenSync.run(
      _config(cloud, deviceId: 'device-b'),
      'acc',
      'sync',
    );

    final localConfig =
        GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
    expect(localConfig['prompt'], prompt);
    expect(localConfig['threshold'], 60);
    expect(localConfig['ai'], isFalse);
    expect(localConfig['autoSync'], isFalse);
    expect(localConfig['key'], 'sk-new-device');
    expect(localConfig['token'], 'tok-new-device');
    final localRatings = GStorage.localCache.get(_ratingsKey('acc')) as Map;
    expect(localRatings['BV1'], {
      ..._rating('BV1', updated: 100),
      'profileHash': hash,
    });
    final pulledHash = sha256
        .convert(utf8.encode(jsonEncode(['v1', localConfig['prompt']])))
        .toString();
    expect((localRatings['BV1'] as Map)['profileHash'], pulledHash);

    await GStorage.localCache.clear();
    await ScreenSync.run(
      _config(cloud, deviceId: 'device-c'),
      'acc',
      'sync',
    );
    final freshConfig =
        GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
    expect(freshConfig['prompt'], prompt);
    expect(freshConfig['threshold'], 60);
    expect(freshConfig.containsKey('ai'), isFalse);
    expect(freshConfig.containsKey('key'), isFalse);
    expect(freshConfig.containsKey('token'), isFalse);
  });

  test(
    'snapshot restore restores prompt and threshold without touching secrets or AI',
    () async {
      await GStorage.localCache.put(_screeningConfigKey('acc'), {
        'ai': false,
        'autoSync': false,
        'threshold': 70,
        'prompt': 'first prompt',
        'key': 'sk-local',
        'token': 'tok-local',
      });
      await GStorage.localCache.put(_ratingsKey('acc'), {
        'BV1': _rating('BV1', updated: 100),
      });
      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud), 'acc', 'backup');
      final snapshotId = (await ScreenSync.snapshots(
        _config(cloud),
        'acc',
      )).single;
      expect(cloud.data!['config'], {
        'prompt': 'first prompt',
        'threshold': 70,
      });

      cloud.data = {
        ...cloud.data!,
        'config': {'prompt': 'remote changed', 'threshold': 5},
      };
      await GStorage.localCache.put(_screeningConfigKey('acc'), {
        'ai': true,
        'autoSync': true,
        'threshold': 20,
        'prompt': 'second prompt',
        'key': 'sk-other',
        'token': 'tok-other',
      });

      await ScreenSync.run(_config(cloud), 'acc', 'restore', snapshotId);

      final restored =
          GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
      expect(restored['prompt'], 'first prompt');
      expect(restored['threshold'], 70);
      expect(restored['key'], 'sk-other');
      expect(restored['token'], 'tok-other');
      expect(restored['ai'], isTrue);
      expect(restored['autoSync'], isTrue);
    },
  );

  test('sync ignores injected config fields and never enables AI', () async {
    await GStorage.localCache.put(_screeningConfigKey('acc'), {
      'ai': false,
      'autoSync': false,
      'key': 'local-key',
      'token': 'local-token',
      'username': 'local-user',
    });
    final cloud = _FakeCloud({
      'version': 1,
      'account': 'acc',
      'preferences': <String, dynamic>{},
      'ratings': <String, dynamic>{},
      'config': {
        'prompt': 'remote prompt',
        'threshold': 85,
        'ai': true,
        'autoSync': true,
        'key': 'remote-key',
        'token': 'remote-token',
        'username': 'remote-user',
        'base': 'https://evil.example.test',
        'provider': 'webdav',
        'extra': 'ignored',
      },
    });

    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    final local = GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
    expect(local['prompt'], 'remote prompt');
    expect(local['threshold'], 85);
    expect(local['ai'], isFalse);
    expect(local['autoSync'], isFalse);
    expect(local['key'], 'local-key');
    expect(local['token'], 'local-token');
    expect(local['username'], 'local-user');
    expect(local.containsKey('base'), isFalse);
    expect(local.containsKey('extra'), isFalse);

    await ScreenSync.run(_config(cloud), 'acc', 'backup');
    expect(
      cloud.data!['config'],
      {'prompt': 'remote prompt', 'threshold': 85},
    );
    final wire = jsonEncode(cloud.data);
    expect(wire, isNot(contains('remote-key')));
    expect(wire, isNot(contains('remote-token')));
    expect(wire, isNot(contains('remote-user')));
    expect(wire, isNot(contains('evil.example.test')));
    expect(wire, isNot(contains('local-key')));
    expect(wire, isNot(contains('local-token')));
  });

  test('legacy cloud documents without config stay compatible', () async {
    await GStorage.localCache.put(_screeningConfigKey('acc'), {
      'ai': false,
      'threshold': 55,
      'prompt': 'keep-local',
      'key': 'sk-local',
      'token': 'tok-local',
    });
    await GStorage.setting.put(SettingBoxKey.appLanguage, 'fr');
    final legacy = {
      'version': 1,
      'account': 'acc',
      'preferences': {SettingBoxKey.appLanguage: 'zh'},
      'ratings': {'BVold': _rating('BVold', updated: 50)},
    };
    final cloud = _FakeCloud(legacy);

    await ScreenSync.run(_config(cloud), 'acc', 'restore');

    expect(GStorage.setting.get(SettingBoxKey.appLanguage), 'zh');
    expect(
      (GStorage.localCache.get(_ratingsKey('acc')) as Map).keys,
      ['BVold'],
    );
    final restored = GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
    expect(restored['prompt'], 'keep-local');
    expect(restored['threshold'], 55);
    expect(restored['key'], 'sk-local');
    expect(restored['token'], 'tok-local');
    expect(restored['ai'], isFalse);

    await ScreenSync.run(_config(cloud), 'acc', 'sync');

    expect(cloud.data!['config'], {
      'prompt': 'keep-local',
      'threshold': 55,
    });
    final wire = jsonEncode(cloud.data);
    expect(wire, isNot(contains('sk-local')));
    expect(wire, isNot(contains('tok-local')));
  });

  test(
    'automatic sync merges config changes and repairs invalid values',
    () async {
      await GStorage.localCache.put(_screeningConfigKey('acc'), {
        'ai': false,
        'prompt': 'base prompt',
        'threshold': 50,
        'key': 'local-key',
      });
      final cloud = _FakeCloud(null);
      await ScreenSync.run(_config(cloud), 'acc', 'sync');

      cloud.data = {
        ...cloud.data!,
        'config': {'prompt': 'remote prompt', 'threshold': 70},
      };
      await ScreenSync.run(_config(cloud), 'acc', 'sync');
      var local = GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
      expect(local['prompt'], 'remote prompt');
      expect(local['threshold'], 70);
      expect(local['key'], 'local-key');

      await GStorage.localCache.put(_screeningConfigKey('acc'), {
        ...local,
        'threshold': 80,
      });
      await ScreenSync.run(_config(cloud), 'acc', 'sync');
      expect(cloud.data!['config'], {
        'prompt': 'remote prompt',
        'threshold': 80,
      });

      cloud.data = {
        ...cloud.data!,
        'config': {'prompt': 'remote prompt', 'threshold': 'bad'},
      };
      await ScreenSync.run(_config(cloud), 'acc', 'sync');
      local = GStorage.localCache.get(_screeningConfigKey('acc')) as Map;
      expect(local['prompt'], 'remote prompt');
      expect(local['threshold'], 80);
      expect(cloud.data!['config'], {
        'prompt': 'remote prompt',
        'threshold': 80,
      });
    },
  );
}
