import 'dart:convert';

import 'package:PiliPlus/services/screening/cloud.dart';
import 'package:PiliPlus/services/screening/preferences.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv.dart';

/// Synchronises general preferences, per-account screening settings and local
/// screening ratings with a remote JSON document.
///
/// The public surface intentionally stays small:
/// - [run] handles `sync`, `backup` and `restore`.
/// - [snapshots] lists the snapshot identifiers stored for this device.
///
/// Ratings are kept in [GStorage.localCache] under
/// `screening.ratings.<accountId>` as a `BV -> rating` map. Every rating is
/// filtered to these fields only: `bvid`, `title`, `uid`, `quality`,
/// `interest`, `reason`, `updated` (milliseconds) and `profileHash`.
///
/// Per-account settings live under `screening.config.<accountId>`. Only the
/// non-sensitive prompt and score thresholds are transferred so another
/// device can reuse ratings whose `profileHash` was computed from the prompt.
/// Credentials, service endpoints and the AI/auto-sync switches stay local.
abstract final class ScreenSync {
  static const int maxSnapshotsPerDevice = 10;

  static const String ratingsKeyPrefix = 'screening.ratings.';
  static const String configKeyPrefix = 'screening.config.';
  static const String _syncStateKeyPrefix = 'screening.sync.';

  static const Set<String> _modes = {'sync', 'backup', 'restore'};

  // Existing cloud documents and TV snapshots store navigation in the
  // flat preferences map. Keep those values on the cloud side of a phone sync.
  static const _layoutKeys = {
    SettingBoxKey.defaultHomePage,
    SettingBoxKey.mainTabBarView,
    SettingBoxKey.tabBarSort,
    SettingBoxKey.navBarSort,
    SettingBoxKey.useSideBar,
    SettingBoxKey.hideSideBarLabel,
    SettingBoxKey.hideTopBar,
    SettingBoxKey.hideBottomBar,
    SettingBoxKey.barHideType,
    SettingBoxKey.floatingNavBar,
    SettingBoxKey.dynamicDetailRatioV2,
    SettingBoxKey.dynamicsWaterfallFlow,
    SettingBoxKey.upPanelPosition,
  };

  static Map<String, dynamic> _withCloudLayout(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    if (isTelevision) return local;
    return {
      for (final entry in local.entries)
        if (!_layoutKeys.contains(entry.key)) entry.key: entry.value,
      for (final key in _layoutKeys)
        if (remote.containsKey(key)) key: remote[key],
    };
  }

  static int _snapshotSequence = 0;

  // Ratings are scoped by account, but general settings are shared. Recheck
  // the session after cloud I/O before reading or applying those settings.
  static void Function() _guardSession() {
    final owner = Accounts.main.mid;
    return () {
      if (owner != Accounts.main.mid) throw StateError('账号已切换，请重新同步');
    };
  }

  /// Runs one screening synchronisation operation.
  ///
  /// [mode] must be `sync`, `backup` or `restore`. [snapshotId] is only valid
  /// for `restore`. Without an ID, use the latest snapshot, falling back to
  /// the top-level state for legacy documents without snapshots.
  static Future<void> run(
    Map<String, dynamic> config,
    String accountId,
    String mode, [
    String? snapshotId,
  ]) async {
    if (!_modes.contains(mode)) {
      throw ArgumentError.value(
        mode,
        'mode',
        'Expected sync, backup or restore.',
      );
    }
    if (accountId.trim().isEmpty) {
      throw ArgumentError.value(accountId, 'accountId');
    }
    if (snapshotId != null && mode != 'restore') {
      throw ArgumentError.value(
        snapshotId,
        'snapshotId',
        'A snapshot id can only be used with restore.',
      );
    }

    switch (mode) {
      case 'backup':
        await _backup(config, accountId);
      case 'restore':
        await _restore(config, accountId, snapshotId);
      case 'sync':
        await _sync(config, accountId);
    }
  }

  /// Returns the snapshot identifiers available for the configured device,
  /// newest first.
  static Future<List<String>> snapshots(
    Map<String, dynamic> config,
    String accountId,
  ) async {
    final check = _guardSession();
    final cloud = _createCloud(config);
    final deviceId = _deviceId(config);
    final raw = await _readRaw(cloud);
    check();
    if (raw == null) return const [];
    final remote = _RemoteData.fromMap(
      raw,
      accountId: accountId,
      deviceId: deviceId,
    );
    if (remote.account != null && remote.account != accountId) {
      return const [];
    }
    return remote.orderedSnapshots.keys.toList();
  }

  static Future<void> _backup(
    Map<String, dynamic> config,
    String accountId,
  ) async {
    final check = _guardSession();
    final cloud = _createCloud(config);
    final deviceId = _deviceId(config);

    for (var attempt = 0; attempt < 3; attempt++) {
      check();
      final remote = await _readRemote(cloud, accountId, deviceId);
      check();
      final localPreferences = _withCloudLayout(
        _sanitizePreferences(Preferences.exportSettings()),
        remote.preferences,
      );
      final localRatings = _readLocalRatings(accountId);
      final localConfig = _sanitizeConfig(
        GStorage.localCache.get(_configKey(accountId)),
      );
      final mergedConfig = _sanitizeConfig({
        ...remote.config,
        ...localConfig,
      });
      final now = _nextTimestamp(remote);
      final snapshot = _Snapshot(
        id: _newSnapshotId(remote.allSnapshotIds(), now),
        createdAt: now,
        preferences: localPreferences,
        ratings: localRatings,
        config: localConfig,
      );

      remote
        ..preferences = _sanitizePreferences(localPreferences)
        ..ratings = _mergeRatings(localRatings, remote.ratings)
        ..config = mergedConfig
        ..updatedAt = now
        ..addSnapshot(deviceId, snapshot);

      try {
        await _writeRemote(cloud, remote, accountId);
      } on CloudConflictException {
        continue;
      }

      // Commit local normalisation only after the remote write succeeded.
      check();
      await _writeLocalRatings(accountId, localRatings);
      await _saveBaseState(
        accountId,
        deviceId,
        localPreferences,
        mergedConfig,
      );
      return;
    }

    throw StateError(
      'Cloud data changed repeatedly during backup; '
      'the remote document was not overwritten.',
    );
  }

  static Future<void> _sync(
    Map<String, dynamic> config,
    String accountId,
  ) async {
    final check = _guardSession();
    final cloud = _createCloud(config);
    final deviceId = _deviceId(config);
    final base = _readBaseState(accountId, deviceId);

    for (var attempt = 0; attempt < 3; attempt++) {
      check();
      final remote = await _readRemote(cloud, accountId, deviceId);
      check();
      final localPreferences = _withCloudLayout(
        _sanitizePreferences(Preferences.exportSettings()),
        remote.preferences,
      );
      final localRatings = _readLocalRatings(accountId);
      final localConfig = _sanitizeConfig(
        GStorage.localCache.get(_configKey(accountId)),
      );
      final plan = _planPreferences(
        local: localPreferences,
        remote: remote.preferences,
        base: base?.preferences,
      );
      final configPlan = _planConfig(
        local: localConfig,
        remote: remote.config,
        base: base?.config,
      );
      final mergedRatings = _mergeRatings(localRatings, remote.ratings);
      final remotePreferences = _sanitizePreferences(plan.remote);
      final remoteConfig = _sanitizeConfig(configPlan.remote);
      final remoteRatings = _sanitizeRatings(mergedRatings);

      final changed =
          !_deepEquals(remotePreferences, remote.preferences) ||
          !_deepEquals(remoteConfig, remote.config) ||
          !_deepEquals(remoteRatings, remote.ratings);

      if (changed) {
        final localPreferencesAfter = _projectLocalPreferences(
          localPreferences,
          plan,
        );
        final localConfigAfter = _projectLocalConfig(localConfig, configPlan);
        final now = _nextTimestamp(remote);
        final snapshot = _Snapshot(
          id: _newSnapshotId(remote.allSnapshotIds(), now),
          createdAt: now,
          preferences: localPreferencesAfter,
          ratings: mergedRatings,
          config: localConfigAfter,
        );

        remote
          ..preferences = remotePreferences
          ..ratings = remoteRatings
          ..config = remoteConfig
          ..updatedAt = now
          ..addSnapshot(deviceId, snapshot);

        try {
          await _writeRemote(cloud, remote, accountId);
        } on CloudConflictException {
          // Local state has not been touched yet; retry from a fresh read.
          continue;
        }
      }

      // The remote write succeeded (or needed no change). Only now commit the
      // merged local state, keeping concurrent local changes intact.
      check();
      await _commitSyncLocalPreferences(plan, localPreferences, check);
      await _commitSyncLocalConfig(accountId, configPlan, localConfig);
      await _writeLocalRatings(accountId, mergedRatings);
      await _saveBaseState(
        accountId,
        deviceId,
        plan.base,
        configPlan.base,
      );
      return;
    }

    throw StateError(
      'Cloud data changed repeatedly during automatic sync; '
      'the remote document was not overwritten.',
    );
  }

  static Future<void> _restore(
    Map<String, dynamic> config,
    String accountId,
    String? snapshotId,
  ) async {
    final check = _guardSession();
    final cloud = _createCloud(config);
    final deviceId = _deviceId(config);
    final raw = await _readRaw(cloud);
    check();
    if (raw == null) {
      if (snapshotId != null) {
        throw StateError('Snapshot not found: $snapshotId');
      }
      throw StateError('Remote sync data not found.');
    }
    final remote = _RemoteData.fromMap(
      raw,
      accountId: accountId,
      deviceId: deviceId,
    );
    if (remote.account != null && remote.account != accountId) {
      throw StateError(
        'Cloud document belongs to a different account domain.',
      );
    }

    final available = remote.orderedSnapshots;
    final snapshot = snapshotId == null
        ? available.values.firstOrNull
        : available[snapshotId];
    if (snapshotId != null && snapshot == null) {
      throw StateError('Snapshot not found: $snapshotId');
    }

    final preferences = _sanitizePreferences(
      snapshot?.preferences ?? remote.preferences,
    );
    final ratings = _sanitizeRatings(snapshot?.ratings ?? remote.ratings);
    final restoredConfig = _sanitizeConfig(
      snapshot != null ? snapshot.config : remote.config,
    );

    final box = GStorage.localCache;
    final ratingsKey = _ratingsKey(accountId);
    final configKey = _configKey(accountId);
    final previousRatingsRaw = box.get(ratingsKey);
    final previousConfigRaw = box.get(configKey);
    final previousPreferences = _sanitizePreferences(
      Preferences.exportSettings(),
    );

    try {
      // Restore uses replacement semantics: whitelisted settings and ratings
      // that are absent from the snapshot are removed locally as well.
      if (!isTelevision) {
        preferences.removeWhere((key, _) => _layoutKeys.contains(key));
      }
      await Preferences.importSettings(preferences, checkSession: check);
      for (final key in Preferences.whitelist) {
        if (!isTelevision && _layoutKeys.contains(key)) continue;
        check();
        if (!preferences.containsKey(key) &&
            GStorage.setting.containsKey(key)) {
          await GStorage.setting.delete(key);
        }
      }
      check();
      await box.put(ratingsKey, _sanitizeRatings(ratings));
      check();
      if (snapshot?.hasConfig == true || restoredConfig.isNotEmpty) {
        final currentConfig = _readRawLocalConfig(accountId);
        if (snapshot?.hasConfig == true) {
          currentConfig.removeWhere((key, _) => _portableKeys.contains(key));
        }
        await box.put(configKey, <String, dynamic>{
          ...currentConfig,
          for (final entry in restoredConfig.entries)
            entry.key: _copyValue(entry.value),
        });
        check();
      }
    } catch (error, stackTrace) {
      try {
        await _restoreWhitelistedSettings(previousPreferences);
      } catch (_) {
        // Preserve the original restore failure.
      }
      try {
        if (previousRatingsRaw == null) {
          await box.delete(ratingsKey);
        } else {
          await box.put(ratingsKey, previousRatingsRaw);
        }
      } catch (_) {
        // Preserve the original restore failure.
      }
      try {
        if (previousConfigRaw == null) {
          if (box.containsKey(configKey)) await box.delete(configKey);
        } else {
          await box.put(configKey, previousConfigRaw);
        }
      } catch (_) {
        // Preserve the original restore failure.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }

    // A restore is an explicit local operation. Clearing the automatic sync
    // baseline makes the next sync treat the restored state as local changes
    // instead of silently re-applying the latest remote values over it.
    await _clearBaseState(accountId, deviceId);
  }

  static Map<String, dynamic> _projectLocalPreferences(
    Map<String, dynamic> local,
    _PreferencePlan plan,
  ) {
    final result = <String, dynamic>{...local};
    for (final entry in plan.applyLocal.entries) {
      result[entry.key] = _copyValue(entry.value);
    }
    for (final key in plan.deleteLocal) {
      result.remove(key);
    }
    return _sanitizePreferences(result);
  }

  static Map<String, dynamic> _projectLocalConfig(
    Map<String, dynamic> local,
    _ConfigPlan plan,
  ) {
    final result = <String, dynamic>{...local};
    for (final entry in plan.applyLocal.entries) {
      result[entry.key] = _copyValue(entry.value);
    }
    for (final key in plan.deleteLocal) {
      result.remove(key);
    }
    return _sanitizeConfig(result);
  }

  static Future<void> _commitSyncLocalPreferences(
    _PreferencePlan plan,
    Map<String, dynamic> expectedLocal,
    void Function() check,
  ) async {
    final current = _sanitizePreferences(Preferences.exportSettings());
    final apply = <String, dynamic>{};
    for (final entry in plan.applyLocal.entries) {
      if (_samePreferenceState(current, expectedLocal, entry.key)) {
        apply[entry.key] = _copyValue(entry.value);
      }
    }
    final delete = <String>{
      for (final key in plan.deleteLocal)
        if (_samePreferenceState(current, expectedLocal, key)) key,
    };
    if (apply.isEmpty && delete.isEmpty) return;

    try {
      await Preferences.importSettings(apply, checkSession: check);
      for (final key in delete) {
        check();
        if (GStorage.setting.containsKey(key)) {
          await GStorage.setting.delete(key);
        }
      }
      check();
    } catch (error, stackTrace) {
      try {
        await _restoreWhitelistedSettings(current);
      } catch (_) {
        // Preserve the original failure.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static Future<void> _commitSyncLocalConfig(
    String accountId,
    _ConfigPlan plan,
    Map<String, dynamic> expectedLocal,
  ) async {
    if (plan.applyLocal.isEmpty && plan.deleteLocal.isEmpty) return;
    final raw = _readRawLocalConfig(accountId);
    final current = _sanitizeConfig(raw);
    final apply = <String, dynamic>{};
    for (final entry in plan.applyLocal.entries) {
      if (_samePreferenceState(current, expectedLocal, entry.key)) {
        apply[entry.key] = _copyValue(entry.value);
      }
    }
    final delete = <String>{
      for (final key in plan.deleteLocal)
        if (_samePreferenceState(current, expectedLocal, key)) key,
    };
    if (apply.isEmpty && delete.isEmpty) return;

    final updated = <String, dynamic>{...raw};
    for (final entry in apply.entries) {
      updated[entry.key] = entry.value;
    }
    for (final key in delete) {
      updated.remove(key);
    }
    final storageKey = _configKey(accountId);
    final box = GStorage.localCache;
    if (updated.isEmpty) {
      if (box.containsKey(storageKey)) await box.delete(storageKey);
    } else {
      await box.put(storageKey, updated);
    }
  }

  static bool _samePreferenceState(
    Map<String, dynamic> current,
    Map<String, dynamic> expected,
    String key,
  ) {
    final currentHas = current.containsKey(key);
    final expectedHas = expected.containsKey(key);
    if (currentHas != expectedHas) return false;
    if (!currentHas) return true;
    return _deepEquals(current[key], expected[key]);
  }

  static Future<void> _restoreWhitelistedSettings(
    Map<String, dynamic> snapshot,
  ) async {
    final box = GStorage.setting;
    final restored = _sanitizePreferences(snapshot);
    for (final key in Preferences.whitelist) {
      if (restored.containsKey(key)) {
        await box.put(key, _copyValue(restored[key]));
      } else if (box.containsKey(key)) {
        await box.delete(key);
      }
    }
  }

  static dynamic _createCloud(Map<String, dynamic> config) {
    final injected = config['cloud'];
    if (injected != null && injected is! Map && injected is! String) {
      return injected;
    }
    final factory = config['cloudFactory'];
    if (factory is Function) {
      final created = Function.apply(factory, [config]);
      if (created != null) return created;
    }
    final dio = config['dio'];
    if (dio != null) return Cloud(config, dio: dio);
    return Cloud(config);
  }

  static Future<_RemoteData> _readRemote(
    dynamic cloud,
    String accountId,
    String deviceId,
  ) async {
    final raw = await _readRaw(cloud);
    final remote = _RemoteData.fromMap(
      raw,
      accountId: accountId,
      deviceId: deviceId,
    );
    if (remote.account != null && remote.account != accountId) {
      throw StateError(
        'Cloud document belongs to a different account domain.',
      );
    }
    return remote;
  }

  static Future<Map<String, dynamic>?> _readRaw(dynamic cloud) async {
    final value = await cloud.read();
    if (value == null) return null;
    if (value is! Map) {
      throw const FormatException('Cloud document must be a JSON object.');
    }
    return _stringMap(value);
  }

  static Future<void> _writeRemote(
    dynamic cloud,
    _RemoteData remote,
    String accountId,
  ) async {
    await cloud.write(remote.toMap(accountId: accountId));
  }

  static String _deviceId(Map<String, dynamic> config) {
    const keys = [
      'deviceId',
      'device',
      'deviceName',
      'clientId',
      'terminalId',
    ];
    for (final key in keys) {
      final value = config[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      if (value is Map) {
        final id = value['id'];
        if (id is String && id.trim().isNotEmpty) return id.trim();
      }
    }
    return 'default';
  }

  static String _ratingsKey(String accountId) => '$ratingsKeyPrefix$accountId';

  static String _configKey(String accountId) =>
      '$configKeyPrefix$accountId';

  static String _baseKey(String accountId, String deviceId) =>
      '$_syncStateKeyPrefix$accountId.$deviceId';

  static Map<String, dynamic> _readRawLocalConfig(String accountId) {
    final raw = GStorage.localCache.get(_configKey(accountId));
    final map = _asStringMap(raw);
    if (map == null) return <String, dynamic>{};
    final result = <String, dynamic>{};
    for (final entry in map.entries) {
      final copied = _copyValue(entry.value);
      result[entry.key] = identical(copied, _invalid)
          ? entry.value
          : copied;
    }
    return result;
  }

  static Map<String, Map<String, dynamic>> _readLocalRatings(
    String accountId,
  ) {
    return _sanitizeRatings(GStorage.localCache.get(_ratingsKey(accountId)));
  }

  static Future<void> _writeLocalRatings(
    String accountId,
    Map<String, Map<String, dynamic>> ratings,
  ) async {
    final box = GStorage.localCache;
    final key = _ratingsKey(accountId);
    final merged = _mergeRatings(
      _sanitizeRatings(box.get(key)),
      _sanitizeRatings(ratings),
    );
    await box.put(key, merged);

    // A local rating may have been written between the read above and this
    // put. Re-read and repair once so a concurrent local result is never
    // replaced by the older merged view.
    final after = _sanitizeRatings(box.get(key));
    final repaired = _mergeRatings(after, merged);
    if (!_ratingsEqual(after, repaired)) {
      await box.put(key, repaired);
    }
  }

  static Map<String, Map<String, dynamic>> _mergeRatings(
    Map<String, Map<String, dynamic>> first,
    Map<String, Map<String, dynamic>> second,
  ) {
    final left = _sanitizeRatings(first);
    final right = _sanitizeRatings(second);
    final result = <String, Map<String, dynamic>>{};
    for (final key in {...left.keys, ...right.keys}) {
      final firstRating = left[key];
      final secondRating = right[key];
      if (firstRating == null) {
        result[key] = _copyRating(secondRating!);
        continue;
      }
      if (secondRating == null) {
        result[key] = _copyRating(firstRating);
        continue;
      }
      final firstUpdated = firstRating['updated']! as int;
      final secondUpdated = secondRating['updated']! as int;
      // Sanitization fixes field order. Equal timestamps must converge even
      // when the devices take turns writing the same BV.
      if (firstUpdated > secondUpdated ||
          (firstUpdated == secondUpdated &&
              jsonEncode(firstRating).compareTo(jsonEncode(secondRating)) <= 0)) {
        result[key] = _copyRating(firstRating);
      } else {
        result[key] = _copyRating(secondRating);
      }
    }
    return result;
  }

  static _PreferencePlan _planPreferences({
    required Map<String, dynamic> local,
    required Map<String, dynamic> remote,
    required Map<String, dynamic>? base,
  }) {
    final applyLocal = <String, dynamic>{};
    final deleteLocal = <String>{};
    final nextRemote = <String, dynamic>{};
    final nextBase = <String, dynamic>{};
    final keys = <String>{
      ...local.keys,
      ...remote.keys,
      ...?base?.keys,
    };

    for (final key in keys) {
      final localHas = local.containsKey(key);
      final remoteHas = remote.containsKey(key);
      final localValue = local[key];
      final remoteValue = remote[key];

      if (base == null) {
        if (localHas && remoteHas) {
          if (_deepEquals(localValue, remoteValue)) {
            nextRemote[key] = _copyValue(localValue);
            nextBase[key] = _copyValue(localValue);
          } else {
            // First automatic sync with two different values: keep both sides
            // intact rather than choosing a silent winner.
            nextRemote[key] = _copyValue(remoteValue);
          }
        } else if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        } else if (remoteHas) {
          applyLocal[key] = _copyValue(remoteValue);
          nextRemote[key] = _copyValue(remoteValue);
          nextBase[key] = _copyValue(remoteValue);
        }
        continue;
      }

      final baseHas = base.containsKey(key);
      final baseValue = base[key];
      final localChanged =
          localHas != baseHas ||
          (localHas && !_deepEquals(localValue, baseValue));
      final remoteChanged =
          remoteHas != baseHas ||
          (remoteHas && !_deepEquals(remoteValue, baseValue));

      if (!localChanged && !remoteChanged) {
        if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        }
        continue;
      }

      if (!localChanged && remoteChanged) {
        if (remoteHas) {
          applyLocal[key] = _copyValue(remoteValue);
          nextRemote[key] = _copyValue(remoteValue);
          nextBase[key] = _copyValue(remoteValue);
        } else {
          deleteLocal.add(key);
        }
        continue;
      }

      if (localChanged && !remoteChanged) {
        if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        }
        continue;
      }

      if (localHas && remoteHas && _deepEquals(localValue, remoteValue)) {
        nextRemote[key] = _copyValue(localValue);
        nextBase[key] = _copyValue(localValue);
      } else if (!localHas && !remoteHas) {
        // Both sides removed the value.
      } else {
        // Both sides changed differently. Keep the remote value remotely and
        // the local value locally; a deliberate backup or restore resolves it.
        if (remoteHas) nextRemote[key] = _copyValue(remoteValue);
      }
    }

    return _PreferencePlan(
      applyLocal: _sanitizePreferences(applyLocal),
      deleteLocal: {
        for (final key in deleteLocal)
          if (Preferences.whitelist.contains(key)) key,
      },
      remote: _sanitizePreferences(nextRemote),
      base: _sanitizePreferences(nextBase),
    );
  }

  static _ConfigPlan _planConfig({
    required Map<String, dynamic> local,
    required Map<String, dynamic> remote,
    required Map<String, dynamic>? base,
  }) {
    final applyLocal = <String, dynamic>{};
    final deleteLocal = <String>{};
    final nextRemote = <String, dynamic>{};
    final nextBase = <String, dynamic>{};
    final keys = <String>{
      ...local.keys,
      ...remote.keys,
      ...?base?.keys,
    };

    for (final key in keys) {
      final localHas = local.containsKey(key);
      final remoteHas = remote.containsKey(key);
      final localValue = local[key];
      final remoteValue = remote[key];

      if (base == null) {
        if (localHas && remoteHas) {
          if (_deepEquals(localValue, remoteValue)) {
            nextRemote[key] = _copyValue(localValue);
            nextBase[key] = _copyValue(localValue);
          } else {
            nextRemote[key] = _copyValue(remoteValue);
          }
        } else if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        } else if (remoteHas) {
          applyLocal[key] = _copyValue(remoteValue);
          nextRemote[key] = _copyValue(remoteValue);
          nextBase[key] = _copyValue(remoteValue);
        }
        continue;
      }

      final baseHas = base.containsKey(key);
      final baseValue = base[key];
      final localChanged =
          localHas != baseHas ||
          (localHas && !_deepEquals(localValue, baseValue));
      final remoteChanged =
          remoteHas != baseHas ||
          (remoteHas && !_deepEquals(remoteValue, baseValue));

      if (!localChanged && !remoteChanged) {
        if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        }
        continue;
      }

      if (!localChanged && remoteChanged) {
        if (remoteHas) {
          applyLocal[key] = _copyValue(remoteValue);
          nextRemote[key] = _copyValue(remoteValue);
          nextBase[key] = _copyValue(remoteValue);
        } else if (localHas) {
          // An older client or a partial document may omit config keys. Do
          // not treat that as a deletion that wipes the local prompt or
          // threshold; keep the local value and republish it.
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        }
        continue;
      }

      if (localChanged && !remoteChanged) {
        if (localHas) {
          nextRemote[key] = _copyValue(localValue);
          nextBase[key] = _copyValue(localValue);
        }
        continue;
      }

      if (localHas && remoteHas && _deepEquals(localValue, remoteValue)) {
        nextRemote[key] = _copyValue(localValue);
        nextBase[key] = _copyValue(localValue);
      } else if (!localHas && !remoteHas) {
        // Both sides removed the value.
      } else {
        // Both sides changed differently. Keep the remote value remotely and
        // the local value locally; a deliberate backup or restore resolves it.
        if (remoteHas) nextRemote[key] = _copyValue(remoteValue);
      }
    }

    return _ConfigPlan(
      applyLocal: _sanitizeConfig(applyLocal),
      deleteLocal: {
        for (final key in deleteLocal)
          if (_portableKeys.contains(key)) key,
      },
      remote: _sanitizeConfig(nextRemote),
      base: _sanitizeConfig(nextBase),
    );
  }

  static Future<void> _saveBaseState(
    String accountId,
    String deviceId,
    Map<String, dynamic> preferences, [
    Map<String, dynamic>? config,
  ]) async {
    await GStorage.localCache.put(_baseKey(accountId, deviceId), {
      'preferences': _sanitizePreferences(preferences),
      if (config != null) 'config': _sanitizeConfig(config),
    });
  }

  static Future<void> _clearBaseState(
    String accountId,
    String deviceId,
  ) async {
    await GStorage.localCache.delete(_baseKey(accountId, deviceId));
  }

  static _BaseState? _readBaseState(String accountId, String deviceId) {
    final raw = GStorage.localCache.get(_baseKey(accountId, deviceId));
    if (raw is! Map) return null;
    final preferences = raw['preferences'];
    final config = raw['config'];
    if (preferences is! Map && config is! Map) return null;
    return _BaseState(
      preferences: preferences is Map
          ? _sanitizePreferences(preferences)
          : <String, dynamic>{},
      config: config is Map ? _sanitizeConfig(config) : null,
    );
  }

  static Map<String, Map<String, dynamic>> _sanitizeRatings(Object? raw) {
    if (raw is! Map) return {};
    final result = <String, Map<String, dynamic>>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty) continue;
      final rating = _sanitizeRating(key, entry.value);
      if (rating != null) result[key] = rating;
    }
    return result;
  }

  static Map<String, dynamic>? _sanitizeRating(String key, Object? raw) {
    final map = _asStringMap(raw);
    if (map == null || map.isEmpty) return null;
    final bvid = map['bvid'];
    final title = map['title'];
    final uid = map['uid'];
    final quality = map['quality'];
    final interest = map['interest'];
    final reason = map['reason'];
    final updated = map['updated'];
    final profileHash = map['profileHash'];

    if (bvid is! String || bvid.isEmpty || bvid != key) return null;
    if (title is! String) return null;
    if (uid is! int) return null;
    if (quality is! num || !quality.isFinite || quality < 0 || quality > 100) {
      return null;
    }
    if (interest is! num ||
        !interest.isFinite ||
        interest < 0 ||
        interest > 100) {
      return null;
    }
    if (reason is! String) return null;
    if (updated is! int || updated < 0) return null;
    if (profileHash is! String) return null;

    return <String, dynamic>{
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

  static const _thresholds = {'threshold', 'interestThreshold'};
  static const _portableKeys = {'prompt', ..._thresholds};

  static Map<String, dynamic> _sanitizeConfig(Object? raw) {
    final map = _asStringMap(raw);
    if (map == null) return <String, dynamic>{};
    final result = <String, dynamic>{};
    final prompt = map['prompt'];
    if (prompt is String && prompt.length <= 20000) {
      result['prompt'] = prompt;
    }
    for (final key in _thresholds) {
      final value = map[key];
      if (value is num && value >= 0 && value <= 100 && value == value.toInt()) {
        result[key] = value.toInt();
      }
    }
    return result;
  }

  static Map<String, dynamic> _sanitizePreferences(Object? raw) {
    if (raw is! Map) return {};
    final result = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String || !Preferences.whitelist.contains(key)) continue;
      final copied = _copyValue(entry.value);
      if (!identical(copied, _invalid)) result[key] = copied;
    }
    return result;
  }

  static Map<String, dynamic>? _asStringMap(Object? raw) {
    if (raw is! Map) return null;
    final result = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) continue;
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  static Map<String, dynamic> _stringMap(Map raw) {
    final result = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is String) result[entry.key as String] = entry.value;
    }
    return result;
  }

  static const Object _invalid = Object();

  static Object? _copyValue(Object? value) {
    if (value == null || value is bool || value is num || value is String) {
      return value;
    }
    if (value is List) {
      final result = <dynamic>[];
      for (final item in value) {
        final copied = _copyValue(item);
        if (identical(copied, _invalid)) return _invalid;
        result.add(copied);
      }
      return result;
    }
    if (value is Set) {
      final result = <dynamic>[];
      for (final item in value) {
        final copied = _copyValue(item);
        if (identical(copied, _invalid)) return _invalid;
        result.add(copied);
      }
      return result;
    }
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) return _invalid;
        final copied = _copyValue(entry.value);
        if (identical(copied, _invalid)) return _invalid;
        result[entry.key as String] = copied;
      }
      return result;
    }
    return _invalid;
  }

  static Map<String, dynamic> _copyRating(Map<String, dynamic> rating) {
    return _sanitizeRating(rating['bvid']! as String, rating) ??
        <String, dynamic>{};
  }

  static bool _ratingsEqual(
    Map<String, Map<String, dynamic>> first,
    Map<String, Map<String, dynamic>> second,
  ) {
    return _deepEquals(first, second);
  }

  static bool _deepEquals(Object? first, Object? second) {
    if (identical(first, second)) return true;
    if (first is num && second is num) return first == second;
    if (first is List && second is List) {
      if (first.length != second.length) return false;
      for (var i = 0; i < first.length; i++) {
        if (!_deepEquals(first[i], second[i])) return false;
      }
      return true;
    }
    if (first is Map && second is Map) {
      if (first.length != second.length) return false;
      for (final entry in first.entries) {
        if (!second.containsKey(entry.key)) return false;
        if (!_deepEquals(entry.value, second[entry.key])) return false;
      }
      return true;
    }
    return first == second;
  }

  static int _nextTimestamp(_RemoteData remote) {
    final now = DateTime.now().millisecondsSinceEpoch;
    var latest = 0;
    for (final snapshots in remote.devices.values) {
      for (final snapshot in snapshots) {
        if (snapshot.createdAt > latest) latest = snapshot.createdAt;
      }
    }
    return now > latest ? now : latest + 1;
  }

  static String _newSnapshotId(Iterable<String> existing, int now) {
    final used = existing.toSet();
    var candidate = '$now-${_snapshotSequence++}';
    while (used.contains(candidate)) {
      candidate = '$now-${_snapshotSequence++}';
    }
    return candidate;
  }
}

class _PreferencePlan {
  const _PreferencePlan({
    required this.applyLocal,
    required this.deleteLocal,
    required this.remote,
    required this.base,
  });

  final Map<String, dynamic> applyLocal;
  final Set<String> deleteLocal;
  final Map<String, dynamic> remote;
  final Map<String, dynamic> base;
}

class _ConfigPlan {
  const _ConfigPlan({
    required this.applyLocal,
    required this.deleteLocal,
    required this.remote,
    required this.base,
  });

  final Map<String, dynamic> applyLocal;
  final Set<String> deleteLocal;
  final Map<String, dynamic> remote;
  final Map<String, dynamic> base;
}

class _BaseState {
  const _BaseState({required this.preferences, required this.config});

  final Map<String, dynamic> preferences;
  final Map<String, dynamic>? config;
}

class _RemoteData {
  _RemoteData({
    required this.account,
    required this.preferences,
    required this.ratings,
    required this.config,
    required this.devices,
    required this.updatedAt,
  });

  factory _RemoteData.empty() {
    return _RemoteData(
      account: null,
      preferences: {},
      ratings: {},
      config: {},
      devices: {},
      updatedAt: null,
    );
  }

  factory _RemoteData.fromMap(
    Map<String, dynamic>? raw, {
    required String accountId,
    required String deviceId,
  }) {
    if (raw == null) return _RemoteData.empty();
    if ((raw['preferences'] ?? raw['settings']) is! Map ||
        raw['ratings'] is! Map) {
      throw const FormatException('Incomplete screening backup');
    }

    final versionRaw = raw['version'];
    if (versionRaw != null &&
        (versionRaw is! int || versionRaw < 1 || versionRaw > 1)) {
      throw FormatException('Unsupported cloud document version: $versionRaw.');
    }

    final preferencesRaw = raw['preferences'] is Map
        ? raw['preferences']
        : raw['settings'];
    final preferences = ScreenSync._sanitizePreferences(preferencesRaw);
    final ratings = ScreenSync._sanitizeRatings(raw['ratings']);
    final config = ScreenSync._sanitizeConfig(raw['config']);
    final devices = <String, List<_Snapshot>>{};

    void putDevice(String id, Object? value) {
      if (id.isEmpty) return;
      final snapshots = _readSnapshots(value);
      if (snapshots.isNotEmpty) devices[id] = snapshots;
    }

    final devicesRaw = raw['devices'];
    if (devicesRaw is Map) {
      for (final entry in devicesRaw.entries) {
        if (entry.key is String) {
          putDevice(entry.key as String, entry.value);
        }
      }
    }

    final snapshotsRaw = raw['snapshots'];
    if (snapshotsRaw is Map) {
      for (final entry in snapshotsRaw.entries) {
        if (entry.key is String && !devices.containsKey(entry.key)) {
          putDevice(entry.key as String, entry.value);
        }
      }
    } else if (snapshotsRaw is List && !devices.containsKey(deviceId)) {
      putDevice(deviceId, snapshotsRaw);
    }

    final accountValue = raw['account'] ?? raw['accountId'];
    if (accountValue is! String || accountValue.trim().isEmpty) {
      throw const FormatException('Cloud document has no account identifier.');
    }
    final account = accountValue.trim();
    final updatedValue = raw['updatedAt'];
    final updatedAt = updatedValue is int && updatedValue >= 0
        ? updatedValue
        : null;

    return _RemoteData(
      account: account,
      preferences: preferences,
      ratings: ratings,
      config: config,
      devices: devices,
      updatedAt: updatedAt,
    );
  }

  String? account;
  Map<String, dynamic> preferences;
  Map<String, Map<String, dynamic>> ratings;
  Map<String, dynamic> config;
  final Map<String, List<_Snapshot>> devices;
  int? updatedAt;

  Iterable<String> snapshotIds(String deviceId) {
    return (devices[deviceId] ?? const <_Snapshot>[]).map(
      (snapshot) => snapshot.id,
    );
  }

  Iterable<String> allSnapshotIds() sync* {
    for (final snapshots in devices.values) {
      for (final snapshot in snapshots) {
        yield snapshot.id;
      }
    }
  }

  void addSnapshot(String deviceId, _Snapshot snapshot) {
    devices[deviceId] = _newestById([
      snapshot,
      ...?devices[deviceId],
    ]).values
        .take(ScreenSync.maxSnapshotsPerDevice)
        .toList(growable: false);
  }

  Map<String, dynamic> toMap({required String accountId}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final deviceMap = <String, dynamic>{};
    for (final entry in devices.entries) {
      final snapshots = [...entry.value]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      deviceMap[entry.key] = {
        'snapshots': snapshots
            .take(ScreenSync.maxSnapshotsPerDevice)
            .map((snapshot) => snapshot.toMap())
            .toList(growable: false),
      };
    }
    return <String, dynamic>{
      'version': 1,
      'account': accountId,
      'updatedAt': updatedAt ?? now,
      'preferences': ScreenSync._sanitizePreferences(preferences),
      'ratings': ScreenSync._sanitizeRatings(ratings),
      'config': ScreenSync._sanitizeConfig(config),
      'devices': deviceMap,
    };
  }

  Map<String, _Snapshot> get orderedSnapshots =>
      _newestById(devices.values.expand((entries) => entries));

  static Map<String, _Snapshot> _newestById(Iterable<_Snapshot> entries) {
    final sorted = entries.toList()
      ..sort((a, b) {
        final time = b.createdAt.compareTo(a.createdAt);
        if (time != 0) return time;
        final id = a.id.compareTo(b.id);
        if (id != 0) return id;
        return jsonEncode(a.toMap()).compareTo(jsonEncode(b.toMap()));
      });
    final unique = <String, _Snapshot>{};
    for (final entry in sorted) {
      unique.putIfAbsent(entry.id, () => entry);
    }
    return unique;
  }

  static List<_Snapshot> _readSnapshots(Object? raw) {
    Object? list = raw;
    if (raw is Map) list = raw['snapshots'];
    if (list is! List) return const [];
    final entries = list.map(_Snapshot.fromJson).whereType<_Snapshot>();
    return _newestById(entries).values
        .take(ScreenSync.maxSnapshotsPerDevice)
        .toList(growable: false);
  }
}

class _Snapshot {
  _Snapshot({
    this.hasConfig = true,
    required this.id,
    required this.createdAt,
    required this.preferences,
    required this.ratings,
    required this.config,
  });

  static _Snapshot? fromJson(Object? raw) {
    final map = ScreenSync._asStringMap(raw);
    if (map == null) return null;
    final id = map['id'];
    final createdAt = map['createdAt'];
    if (id is! String || id.isEmpty) return null;
    if ((map['preferences'] ?? map['settings']) is! Map ||
        map['ratings'] is! Map) {
      return null;
    }
    if (createdAt != null && (createdAt is! int || createdAt < 0)) {
      return null;
    }
    final preferencesRaw = map['preferences'] is Map
        ? map['preferences']
        : map['settings'];
    return _Snapshot(
      id: id,
      createdAt: createdAt is int ? createdAt : 0,
      preferences: ScreenSync._sanitizePreferences(preferencesRaw),
      ratings: ScreenSync._sanitizeRatings(map['ratings']),
      config: ScreenSync._sanitizeConfig(map['config']),
      hasConfig: map['config'] is Map,
    );
  }

  final String id;
  final int createdAt;
  final bool hasConfig;
  final Map<String, dynamic> preferences;
  final Map<String, Map<String, dynamic>> ratings;
  final Map<String, dynamic> config;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'createdAt': createdAt,
      'preferences': ScreenSync._sanitizePreferences(preferences),
      'ratings': ScreenSync._sanitizeRatings(ratings),
      if (hasConfig) 'config': ScreenSync._sanitizeConfig(config),
    };
  }
}
