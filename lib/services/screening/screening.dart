import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/services/screening/community.dart';
import 'package:PiliPlus/services/screening/evidence.dart';
import 'package:PiliPlus/services/screening/rater.dart';
import 'package:PiliPlus/services/screening/sync.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

typedef _Data = Map<String, dynamic>;

abstract final class Screening {
  static final community = Community(onSettingsChanged: _rulesChanged);
  static void _rulesChanged() {
    _revision++;
    _pending.clear();
    _visible.clear();
    _blocked.clear();
    changes.value++;
  }

  static int get revision => _revision;
  static final changes = ValueNotifier<int>(0);
  static String get _scope => Accounts.main.mid.toString();
  static String get _settings => 'screening.config.$_scope';
  static String get _ratings => 'screening.ratings.$_scope';
  static final _pending = <String, _Data>{};
  static final _visible = <String>{};
  static final _blocked = <String, _Data>{};
  static bool _processing = false;
  static bool _syncing = false;
  static final _writes = Lock();
  static DateTime? _lastSync;
  static int _revision = 0;
  static String? lastError;

  static _Data _read(String key) =>
      _Data.from(GStorage.localCache.get(key) as Map? ?? {});

  static Map<String, dynamic> get config => Map.unmodifiable(<String, dynamic>{
    'ai': false,
    'vision': false,
    'autoSync': false,
    'threshold': 40,
    'interestThreshold': 20,
    'base': '',
    'model': '',
    'key': '',
    'prompt': '',
    'provider': 'github',
    'repo': '',
    'path': '114514Player',
    'url': '',
    'username': '',
    'token': '',
    ..._read(_settings),
  });

  static Future<void> save(Map<String, dynamic> patch) async {
    if (_syncing) throw StateError('云同步进行中');
    final current = config;
    bool changed(String key) =>
        patch.containsKey(key) && patch[key] != current[key];
    await GStorage.localCache.put(_settings, {
      // Keep untouched defaults absent so the first sync can import preferences.
      ..._read(_settings),
      for (final key in current.keys)
        if (patch.containsKey(key)) key: patch[key],
      if (changed('base') && !patch.containsKey('key')) 'key': '',
      if (changed('provider') || changed('url')) ...{
        if (!patch.containsKey('token')) 'token': '',
        if (!patch.containsKey('username')) 'username': '',
      },
      if (['provider', 'url', 'repo', 'path'].any(changed) &&
          !patch.containsKey('autoSync'))
        'autoSync': false,
    });
    _lastSync = null;
    lastError = null;
    _rulesChanged();
  }

  static List<Map<String, dynamic>> get history {
    final records = {..._read(_ratings), if (_account == _scope) ..._blocked};
    return records.values.whereType<Map>().map(_Data.from).toList()
      ..sort((a, b) => (b['updated'] as int).compareTo(a['updated'] as int));
  }

  static Future<void> sync() => _transfer('sync');
  static Future<void> backup() => _transfer('backup');
  static Future<void> restore([String? id]) => _transfer('restore', id);
  static Future<_Data> _cloudConfig() async {
    final options = config;
    const key = 'screening.installId';
    final box = GStorage.localCache;
    if (!box.containsKey(key)) await box.put(key, const Uuid().v4());
    final target = [
      options['provider'],
      options['repo'],
      options['url'],
      options['path'],
    ];
    final suffix = sha256
        .convert(utf8.encode(jsonEncode(target)))
        .toString()
        .substring(0, 12);
    return {...options, 'deviceId': '${box.get(key)}-$suffix'};
  }

  static Future<List<String>> snapshots() async {
    final account = _scope;
    final cloud = await _cloudConfig();
    if (account != _scope) throw StateError('账号已切换，请重新选择快照');
    return ScreenSync.snapshots(cloud, account);
  }

  static Future<void> _transfer(String mode, [String? id]) async {
    if (_syncing) throw StateError('云同步进行中');
    _syncing = true;
    try {
      final account = _scope;
      final cloud = await _cloudConfig();
      await _writes.synchronized(() {
        if (account != _scope) throw StateError('账号已切换，请重新同步');
        return ScreenSync.run(cloud, account, mode, id);
      });
      if (_scope != account) return;
      _lastSync = DateTime.now();
      if (lastError == _syncFailure) lastError = null;
      final updated = config;
      if (mode == 'restore' ||
          cloud['prompt'] != updated['prompt'] ||
          cloud['threshold'] != updated['threshold'] ||
          cloud['interestThreshold'] != updated['interestThreshold']) {
        _rulesChanged();
      } else {
        changes.value++;
      }
    } finally {
      _syncing = false;
    }
  }

  static const _syncFailure = '自动同步失败，请检查云端设置';

  static Future<void> _automaticSync({bool upload = false}) async {
    if (_syncing || config['autoSync'] != true) return;
    if (!upload &&
        _lastSync != null &&
        DateTime.now().difference(_lastSync!) < const Duration(minutes: 10)) {
      return;
    }
    final account = _scope;
    final revision = _revision;
    try {
      await sync();
    } catch (_) {
      if (account == _scope && revision == _revision) {
        lastError = _syncFailure;
        changes.value++;
      }
    }
  }

  static String _hash(_Data options) => sha256
      .convert(
        utf8.encode(jsonEncode(['v1', options['prompt']])),
      )
      .toString();

  static _Data _video(BaseRcmdVideoItemModel item) => {
    'bvid': item.bvid,
    'uid': _count(item.owner.mid),
    'author': _label(item.owner.name),
    'title': item.title,
    'cover': item.cover ?? '',
    'category': (item.category?.length ?? 0) > 100
        ? 'unknown'
        : _label(item.category),
    'duration': item.duration < 0 ? 0 : item.duration,
    'pubdate': _count(item.pubdate),
    'view': _count(item.stat.view),
    'like': _count(item.stat.like),
    'coin': _count(item.coin),
    'favorite': _count(item.favorite),
    'reply': _count(item.reply),
  };

  static int _count(int? value) => value == null || value < 0 ? 0 : value;

  static String _label(String? value) =>
      value == null || value.trim().isEmpty ? 'unknown' : value;

  static String? _account;
  static bool get hasPendingReviews => _pending.isNotEmpty;

  /// Only move existing work forward. Scrolling never starts a new review.
  static void prioritize(Iterable<String> visible) {
    _visible.clear();
    if (_pending.isEmpty || _account != _scope) return;
    _visible.addAll(visible.where(_pending.containsKey));
  }

  static void apply(List items, {bool enqueue = true, Set<String>? seen}) {
    if (_account != _scope) {
      _account = _scope;
      _revision++;
      _blocked.clear();
      _pending.clear();
      _visible.clear();
      _lastSync = null;
      lastError = null;
    }
    final options = config;
    if (enqueue &&
        community.enabled &&
        (community.lastRefreshAt == null ||
            DateTime.now().difference(community.lastRefreshAt!) >
                (community.lastRefreshErrors.isEmpty
                    ? const Duration(days: 1)
                    : const Duration(minutes: 10)))) {
      final revision = _revision;
      unawaited(
        community
            .refresh()
            .then((_) {
              changes.value++;
            })
            .catchError((Object _) {
              if (revision != _revision || _account != _scope) return;
              lastError = '社区规则更新失败';
              changes.value++;
            }),
      );
    }
    final ai = options['ai'] == true;
    final cached = ai ? _read(_ratings) : <String, dynamic>{};
    final hash = _hash(options);
    final scores = <Object, double>{};
    final candidates = <BaseRcmdVideoItemModel, _Data>{};
    final white = community.whitelist;
    final black = community.blacklist;
    final videos = seen ?? <String>{};
    items.removeWhere((item) {
      if (item is! BaseRcmdVideoItemModel ||
          item.bvid == null ||
          item.goto == 'bangumi') {
        return false;
      }
      final uid = item.owner.mid ?? 0;
      final bv = item.bvid!;
      if (bv.startsWith('BV') && !videos.add(bv)) return true;
      if (uid > 0 && white.contains(uid)) return false;
      if (item.isFollowed && community.exemptFollowed && !black.contains(uid)) {
        return false;
      }
      final reason = uid > 0 ? community.reason(uid) : null;
      if (reason != null) {
        _blocked[bv] = {
          'bvid': bv,
          'title': item.title,
          'uid': uid,
          'reason': reason,
          'quality': 0,
          'interest': 0,
          'updated': DateTime.now().millisecondsSinceEpoch,
        };
        if (_blocked.length > 200) _blocked.remove(_blocked.keys.first);
        return true;
      }
      if (!ai) return false;
      final record = cached[bv];
      if (record is Map && record['profileHash'] == hash) {
        final interest = record['interest'] as num;
        final score = (record['quality'] as num) * 0.65 + interest * 0.35;
        scores[item] = score;
        return interest < options['interestThreshold'] ||
            score < options['threshold'];
      }
      if (enqueue && bv.startsWith('BV') && bv.length <= 64) {
        candidates[item] = _video(item);
      }
      return false;
    });
    if (!enqueue) return;
    final peers = candidates.values.toList();
    for (final entry in candidates.entries) {
      final video = entry.value;
      final local = entry.key.stat.like == null
          ? 50.0
          : Rater.local(video, peers);
      final published = video['pubdate'] as int;
      final isNew =
          published > 0 &&
          DateTime.now().millisecondsSinceEpoch ~/ 1000 - published < 86400;
      scores[entry.key] = isNew ? (local + 50) / 2 : local;
      video['local'] = local;
    }
    if (scores.isNotEmpty) {
      final original = items.asMap().map((i, item) => MapEntry(item, i));
      items.sort((a, b) {
        final order = (scores[b] ?? 50).compareTo(scores[a] ?? 50);
        return order != 0 ? order : original[a]!.compareTo(original[b]!);
      });
      for (final item in items) {
        final video = candidates[item];
        if (video == null) continue;
        _pending[video['bvid']] = video;
        if (_pending.length > 100) _pending.remove(_pending.keys.first);
      }
    }
    unawaited(_drain());
  }

  static Future<void> _drain() async {
    if (_processing) return;
    _processing = true;
    final revision = _revision;
    final account = _scope;
    bool active() => revision == _revision && account == _scope;
    try {
      await _automaticSync();
      if (!active() || _pending.isEmpty) return;
      final options = config;
      final hash = _hash(options);
      final rater = Rater({
        ...options,
        if ((options['prompt'] as String).trim().isEmpty)
          'prompt': '优先推荐原创、可信、信息丰富的内容。',
      });
      final profile = await Evidence.profile();
      final reviewing = <String>{};
      var consecutiveFailures = 0;
      var rated = false;
      var stopped = false;

      Future<void> reviewNext() async {
        while (active() && !stopped && _pending.isNotEmpty) {
          final bv =
              _visible.where(_pending.containsKey).firstOrNull ??
              _pending.keys.first;
          _visible.remove(bv);
          final video = _pending.remove(bv)!;
          if (reviewing.contains(bv)) continue;
          if (_read(_ratings)[bv]?['profileHash'] == hash) continue;
          final uid = video['uid'] as int;
          if (community.whitelist.contains(uid) ||
              community.reason(uid) != null) {
            continue;
          }
          reviewing.add(bv);
          try {
            final evidence = await Evidence.video(bvid: bv, uid: video['uid']);
            if (!active() || stopped || _hash(config) != hash) break;
            if (_read(_ratings)[bv]?['profileHash'] == hash) continue;
            final result = await rater.rate(video, evidence, profile);
            consecutiveFailures = 0;
            if (!active()) break;
            await _writes.synchronized(() async {
              if (!active() || _hash(config) != hash) return;
              final records = _read(_ratings);
              if (records[bv]?['profileHash'] == hash) return;
              records[bv] = {
                'bvid': bv,
                'title': video['title'],
                'uid': video['uid'],
                ...result,
                'updated': DateTime.now().millisecondsSinceEpoch,
                'profileHash': hash,
              };
              await GStorage.localCache.put(_ratings, records);
              rated = true;
            });
            if (!active()) return;
            if (!stopped && lastError != _syncFailure) lastError = null;
            changes.value++;
          } catch (error) {
            if (!active()) return;
            lastError = switch (error) {
              SocketException() => 'AI 服务连接失败，保留原推荐',
              TimeoutException() => 'AI 评分超时，保留原推荐',
              FormatException() => 'AI 评分格式错误，保留原推荐',
              RaterException(:final statusCode?) =>
                'AI 服务返回 HTTP $statusCode，保留原推荐',
              _ => '视频评价失败，保留原推荐',
            };
            if (error is SocketException ||
                error is TimeoutException ||
                ++consecutiveFailures >= 3) {
              stopped = true;
              _pending.clear();
            }
            changes.value++;
          } finally {
            reviewing.remove(bv);
          }
        }
      }

      // Bound both evidence fetching and model requests. Writes and the
      // final sync stay serialized even when responses arrive out of order.
      await Future.wait([reviewNext(), reviewNext()]);
      if (active() && rated) await _automaticSync(upload: true);
    } catch (_) {
      if (!active()) return;
      lastError = '请检查 AI 或云同步设置';
      _pending.clear();
      changes.value++;
    } finally {
      _processing = false;
      if (_pending.isNotEmpty && _account == _scope) unawaited(_drain());
    }
  }
}
