import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_ce/hive.dart';

/// Supplies pluggable, already-collected profile inputs for tests or callers.
///
/// Every loader returns a raw-shaped map. Only aggregate values are ever
/// computed from those maps; raw entries are never written to disk or returned
/// by [Evidence.profile].
class EvidenceProfileLoaders {
  const EvidenceProfileLoaders({
    this.history,
    this.favorites,
    this.follows,
    this.likes,
    this.coins,
  });

  final Future<Map<String, dynamic>> Function()? history;
  final Future<Map<String, dynamic>> Function()? favorites;
  final Future<Map<String, dynamic>> Function()? follows;
  final Future<Map<String, dynamic>> Function()? likes;
  final Future<Map<String, dynamic>> Function()? coins;
}

/// On-device evidence collection used by the screening pipeline.
///
/// All network calls are read-only public Bilibili/SponsorBlock endpoints (or
/// the signed-in user's own Bilibili endpoints for [profile]) and every source
/// has an independent timeout. A failed source degrades to an empty value and
/// is reported in `degradedSources` instead of throwing.
abstract final class Evidence {
  static const Duration defaultSourceTimeout = Duration(seconds: 4);

  /// History items watched for less than this fraction count as quick exits.
  static const double shortWatchRatioThreshold = 0.2;

  static const String _profileCacheKeyPrefix =
      'screening.evidence.profileCache.v2.';
  static const String _apiBaseUrl = 'https://api.bilibili.com';
  static const String _sponsorBaseUrl = 'https://bsb.prts.cc';
  static const int _maxSubtitleSegments = 30;
  static const int _maxSubtitleChars = 2000;
  static const int _maxPreferenceItems = 20;
  static const List<String> _allowedSubtitleHosts = [
    'hdslb.com',
    'bilibili.com',
  ];
  static const Set<String> _keywordStopWords = {
    'the',
    'and',
    'for',
    'with',
    'video',
    '视频',
    '一个',
    '这个',
    '那个',
    '什么',
    '怎么',
    '如何',
    '我们',
    '你们',
  };
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const List<int> _wbiMixinKeyEncTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
  ];
  static final RegExp _wbiFilter = RegExp(r"[!'()*]");

  static Dio _dio = _createDio();

  /// Per-source timeout. Tests may shorten this before calling [video] or
  /// [profile].
  @visibleForTesting
  static Duration sourceTimeout = defaultSourceTimeout;

  /// Optional profile input override; when null the default on-device
  /// collectors are used.
  @visibleForTesting
  static EvidenceProfileLoaders? debugProfileLoaders;

  /// Overrides the account scope used for profile loaders and cache keys.
  @visibleForTesting
  static int? debugCurrentUid;

  static String? _wbiMixinKey;
  static DateTime? _wbiKeyFetchedAt;
  static Future<String?>? _wbiKeyFuture;

  static Dio _createDio() {
    return Dio(
      BaseOptions(
        baseUrl: _apiBaseUrl,
        connectTimeout: defaultSourceTimeout,
        receiveTimeout: defaultSourceTimeout,
        sendTimeout: defaultSourceTimeout,
        headers: {
          'User-Agent': _userAgent,
          'Referer': 'https://www.bilibili.com/',
          'Accept': 'application/json',
        },
      ),
    );
  }

  /// Replaces the HTTP adapter used by [video]. Intended for tests.
  @visibleForTesting
  static set httpClientAdapter(HttpClientAdapter adapter) =>
      _dio.httpClientAdapter = adapter;

  /// Resets mutable test hooks. The HTTP adapter can be set separately with
  /// [httpClientAdapter].
  @visibleForTesting
  static void resetForTesting() {
    _dio = _createDio();
    sourceTimeout = defaultSourceTimeout;
    debugProfileLoaders = null;
    debugCurrentUid = null;
    _wbiMixinKey = null;
    _wbiKeyFetchedAt = null;
    _wbiKeyFuture = null;
  }

  /// Collects public evidence for one video.
  ///
  /// [uid] is the uploader UID used for "UP主其他投稿" when the video detail
  /// cannot provide the owner mid. All fields are dynamic JSON-friendly values;
  /// source failures and timeouts are reported through `degradedSources`,
  /// `degraded`, and `sources`, and never throw.
  static Future<Map<String, dynamic>> video({
    required String bvid,
    required int uid,
  }) async {
    final normalizedBvid = bvid.trim();
    final sourceStatus = <String, dynamic>{};
    final degradedSources = <String>[];

    if (normalizedBvid.isEmpty) {
      return <String, dynamic>{
        'bvid': normalizedBvid,
        'uid': uid,
        'ok': false,
        'degraded': true,
        'degradedSources': const ['bvid'],
        'sources': const {
          'bvid': {'ok': false, 'error': 'empty bvid'},
        },
        'aid': null,
        'cid': null,
        'title': '',
        'desc': '',
        'cover': const {'url': '', 'available': false},
        'duration': 0,
        'category': '',
        'owner': const {'mid': 0, 'name': ''},
        'stats': const <String, dynamic>{},
        'comments': const <Map<String, dynamic>>[],
        'commentCount': 0,
        'upVideos': const <Map<String, dynamic>>[],
        'subtitle': const {
          'available': false,
          'count': 0,
          'languages': <String>[],
          'names': <String>[],
          'language': '',
          'segments': <Map<String, dynamic>>[],
          'text': '',
          'bonus': 0,
        },
        'subtitleBonus': false,
        'sponsorSegments': const <Map<String, dynamic>>[],
      };
    }

    final basic = await _fetchSource(
      'basic',
      () => _fetchBasic(normalizedBvid),
      sourceStatus,
      degradedSources,
    );

    final aid = basic == null ? null : _asInt(basic['aid']);
    final cid = basic == null ? null : _asInt(basic['cid']);
    final owner = basic == null
        ? const <String, dynamic>{}
        : _asMap(basic['owner']) ?? const <String, dynamic>{};
    final ownerMid = _asInt(owner['mid']) ?? 0;
    final upUid = ownerMid > 0 ? ownerMid : uid;

    final results = await Future.wait([
      _fetchSource(
        'comments',
        () => _fetchComments(aid),
        sourceStatus,
        degradedSources,
      ),
      _fetchSource(
        'upVideos',
        () => _fetchUpVideos(upUid, normalizedBvid),
        sourceStatus,
        degradedSources,
      ),
      _fetchSource(
        'subtitle',
        () => _fetchSubtitle(
          aid: aid,
          cid: cid,
          bvid: normalizedBvid,
        ),
        sourceStatus,
        degradedSources,
      ),
      _fetchSource(
        'sponsor',
        () => _fetchSponsorSegments(normalizedBvid, cid),
        sourceStatus,
        degradedSources,
      ),
    ]);

    final comments = results[0] ?? const <String, dynamic>{};
    final upVideos = results[1] ?? const <String, dynamic>{};
    final subtitle = results[2] ?? const <String, dynamic>{};
    final sponsor = results[3] ?? const <String, dynamic>{};

    final desc = basic == null ? '' : basic['desc'] as String? ?? '';
    final coverUrl = basic == null ? '' : basic['cover'] as String? ?? '';
    if (basic == null) {
      sourceStatus['cover'] = {'ok': false, 'error': 'unavailable'};
      degradedSources.add('cover');
    } else {
      sourceStatus['cover'] = {'ok': true};
    }

    final languages = _asStringList(subtitle['languages']);
    final subtitleSegments = _asStringMapList(subtitle['segments']);
    final subtitleText = subtitle['text'] is String
        ? subtitle['text'] as String
        : '';
    final hasSubtitle =
        subtitleText.trim().isNotEmpty && subtitleSegments.isNotEmpty;
    final stat = basic == null
        ? const <String, dynamic>{}
        : _asMap(basic['stats']) ?? const <String, dynamic>{};
    final commentCount =
        _asInt(stat['reply']) ??
        _asInt(comments['total']) ??
        _asInt(comments['count']) ??
        _asStringMapList(comments['items']).length;

    return <String, dynamic>{
      'bvid': normalizedBvid,
      'uid': upUid,
      'ok': basic != null,
      'degraded': degradedSources.isNotEmpty,
      'degradedSources': List<String>.unmodifiable(degradedSources),
      'sources': sourceStatus,
      'aid': aid,
      'cid': cid,
      'title': basic == null ? '' : basic['title'] as String? ?? '',
      'desc': desc,
      'cover': {
        'url': coverUrl,
        'available': coverUrl.isNotEmpty,
      },
      'duration': basic == null ? 0 : _asInt(basic['duration']) ?? 0,
      'category': basic == null ? '' : basic['category'] as String? ?? '',
      'owner': {
        'mid': ownerMid,
        'name': owner['name'] as String? ?? '',
      },
      'stats': stat,
      'comments': _asStringMapList(comments['items']),
      'commentCount': commentCount,
      'upVideos': _asStringMapList(upVideos['items']),
      'subtitle': {
        'available': hasSubtitle,
        'count': languages.length,
        'languages': languages,
        'names': _asStringList(subtitle['names']),
        'language': subtitle['language'] is String
            ? subtitle['language'] as String
            : '',
        'segments': subtitleSegments,
        'text': subtitleText,
        'bonus': hasSubtitle ? 1 : 0,
      },
      'subtitleBonus': hasSubtitle,
      'sponsorSegments': _asStringMapList(sponsor['items']),
    };
  }

  /// Builds a local, aggregate-only user profile.
  ///
  /// Aggregates history completion, quick-exit ratio (short watches in the
  /// history), favorites (including real folder contents when fetched),
  /// follows, likes and coins into normalized tag, keyword and uploader
  /// preferences. Raw titles, IDs, URLs, comments and account identifiers are
  /// never returned or persisted; only aggregate counts, rates and normalized
  /// preference weights are kept. Caches are isolated per account and a
  /// timed-out source falls back to that account's cached aggregate.
  static Future<Map<String, dynamic>> profile() async {
    final uid = _currentUid();
    final cacheKey = _profileCacheKeyFor(uid);
    final loaders = debugProfileLoaders ?? _defaultProfileLoaders();
    final previous = _readProfileCache(cacheKey);
    final sourceStatus = <String, dynamic>{};
    final degradedSources = <String>[];

    final results = await Future.wait([
      _fetchSource('history', loaders.history, sourceStatus, degradedSources),
      _fetchSource(
        'favorites',
        loaders.favorites,
        sourceStatus,
        degradedSources,
      ),
      _fetchSource('follows', loaders.follows, sourceStatus, degradedSources),
      _fetchSource('likes', loaders.likes, sourceStatus, degradedSources),
      _fetchSource('coins', loaders.coins, sourceStatus, degradedSources),
    ]);

    final previousHistory = previous == null
        ? null
        : _asMap(previous['history']);
    final previousFavorites = previous == null
        ? null
        : _asMap(previous['favorites']);
    final previousFollows = previous == null
        ? null
        : _asMap(previous['follows']);
    final previousLikes = previous == null ? null : _asMap(previous['likes']);
    final previousCoins = previous == null ? null : _asMap(previous['coins']);

    final historyAgg = results[0] != null
        ? _aggregateHistory(results[0]!)
        : (previousHistory != null
              ? _historyFromCache(previousHistory)
              : _emptyHistoryAggregate());
    if (results[0] == null && previousHistory != null) {
      _markCached(sourceStatus, 'history');
    }
    final favoritesAgg = results[1] != null
        ? _aggregateFavorites(results[1]!)
        : (previousFavorites != null
              ? _favoritesFromCache(previousFavorites)
              : _emptyItemAggregate());
    if (results[1] == null && previousFavorites != null) {
      _markCached(sourceStatus, 'favorites');
    }
    final followsAgg = results[2] != null
        ? _aggregateItemSource(results[2]!)
        : (previousFollows != null
              ? _itemSourceFromCache(previousFollows)
              : _emptyItemAggregate());
    if (results[2] == null && previousFollows != null) {
      _markCached(sourceStatus, 'follows');
    }
    final likesAgg = results[3] != null
        ? _aggregateItemSource(results[3]!)
        : (previousLikes != null
              ? _itemSourceFromCache(previousLikes)
              : _emptyItemAggregate());
    if (results[3] == null && previousLikes != null) {
      _markCached(sourceStatus, 'likes');
    }
    final coinsAgg = results[4] != null
        ? _aggregateItemSource(results[4]!)
        : (previousCoins != null
              ? _itemSourceFromCache(previousCoins)
              : _emptyItemAggregate());
    if (results[4] == null && previousCoins != null) {
      _markCached(sourceStatus, 'coins');
    }

    final historyCount = _asNonNegativeInt(historyAgg['count']);
    final completedCount = _asNonNegativeInt(historyAgg['completed']);
    final quickExitCount = _asNonNegativeInt(historyAgg['quickExit']);
    final favoriteCount = _asNonNegativeInt(favoritesAgg['videos']);
    final favoriteFolderCount = _asNonNegativeInt(favoritesAgg['folders']);
    final followCount = _asNonNegativeInt(followsAgg['count']);
    final likeCount = _asNonNegativeInt(likesAgg['count']);
    final coinCount = _asNonNegativeInt(coinsAgg['count']);

    final completionRate = historyCount <= 0
        ? 0.0
        : _round4(completedCount / historyCount);
    final quickExitRate = historyCount <= 0
        ? 0.0
        : _round4(quickExitCount / historyCount);

    final interestTags = _normalizeCounts(
      _readCountMap(historyAgg['tags']),
      _maxPreferenceItems,
    );
    final keywordCounts = <String, int>{};
    _mergeCountMaps(keywordCounts, historyAgg['keywords']);
    _mergeCountMaps(keywordCounts, favoritesAgg['keywords']);
    _mergeCountMaps(keywordCounts, followsAgg['keywords']);
    _mergeCountMaps(keywordCounts, likesAgg['keywords']);
    _mergeCountMaps(keywordCounts, coinsAgg['keywords']);
    final preferredKeywords = _normalizeCounts(keywordCounts, 30);
    final uploaderCounts = <String, int>{};
    _mergeCountMaps(uploaderCounts, historyAgg['uploaders']);
    _mergeCountMaps(uploaderCounts, favoritesAgg['uploaders']);
    _mergeCountMaps(uploaderCounts, followsAgg['uploaders']);
    _mergeCountMaps(uploaderCounts, likesAgg['uploaders']);
    _mergeCountMaps(uploaderCounts, coinsAgg['uploaders']);
    final preferredUploaders = _normalizeCounts(
      uploaderCounts,
      _maxPreferenceItems,
    );
    final now = DateTime.now().millisecondsSinceEpoch;

    final result = <String, dynamic>{
      'localOnly': true,
      'rawDataIncluded': false,
      'historyCount': historyCount,
      'completedCount': completedCount,
      'completionRate': completionRate,
      'quickExitCount': quickExitCount,
      'quickExitRate': quickExitRate,
      'rewindCount': quickExitCount,
      'rewindRate': quickExitRate,
      'favoriteCount': favoriteCount,
      'favoriteFolderCount': favoriteFolderCount,
      'followCount': followCount,
      'likeCount': likeCount,
      'coinCount': coinCount,
      'interestTags': interestTags,
      'preferredKeywords': preferredKeywords,
      'preferredUploaders': preferredUploaders,
      'degraded': degradedSources.isNotEmpty,
      'degradedSources': List<String>.unmodifiable(degradedSources),
      'sources': sourceStatus,
      'updatedAt': now,
    };

    await _writeProfileCache(cacheKey, <String, dynamic>{
      'history': historyAgg,
      'favorites': favoritesAgg,
      'follows': followsAgg,
      'likes': likesAgg,
      'coins': coinsAgg,
      'updatedAt': now,
    });
    return result;
  }

  static Future<Map<String, dynamic>?> _fetchSource(
    String name,
    Future<Map<String, dynamic>> Function()? action,
    Map<String, dynamic> sourceStatus,
    List<String> degradedSources,
  ) async {
    if (action == null) {
      sourceStatus[name] = {'ok': true, 'skipped': true};
      return const <String, dynamic>{};
    }
    try {
      final result = await action().timeout(sourceTimeout);
      sourceStatus[name] = {'ok': true};
      return result;
    } catch (error) {
      sourceStatus[name] = {'ok': false, 'error': _describeError(error)};
      degradedSources.add(name);
      return null;
    }
  }

  static Future<Map<String, dynamic>> _fetchBasic(String bvid) async {
    final response = await _dio.get<dynamic>(
      '/x/web-interface/view',
      queryParameters: {'bvid': bvid},
    );
    final data = _extractApiData(response.data);
    final owner = _asMap(data['owner']);
    final stat = _asMap(data['stat']);
    return <String, dynamic>{
      'aid': _asInt(data['aid']),
      'cid': _asInt(data['cid']),
      'title': data['title'] is String ? data['title'] as String : '',
      'desc': data['desc'] is String ? data['desc'] as String : '',
      'cover': _normalizeUrl(data['pic']),
      'duration': _asInt(data['duration']) ?? 0,
      'category': data['tname'] is String ? data['tname'] as String : '',
      'owner': <String, dynamic>{
        'mid': _asInt(owner?['mid']) ?? 0,
        'name': owner?['name'] is String ? owner!['name'] as String : '',
      },
      'stats': <String, dynamic>{
        if (stat != null) ...{
          'view': _asInt(stat['view']) ?? 0,
          'like': _asInt(stat['like']) ?? 0,
          'coin': _asInt(stat['coin']) ?? 0,
          'favorite': _asInt(stat['favorite']) ?? 0,
          'share': _asInt(stat['share']) ?? 0,
          'reply': _asInt(stat['reply']) ?? 0,
          'danmaku': _asInt(stat['danmaku']) ?? 0,
        },
      },
    };
  }

  static Future<Map<String, dynamic>> _fetchComments(int? aid) async {
    if (aid == null || aid <= 0) {
      throw const FormatException('missing aid');
    }
    final response = await _dio.get<dynamic>(
      '/x/v2/reply',
      queryParameters: {
        'type': 1,
        'oid': aid,
        'sort': 2,
        'ps': 20,
        'pn': 1,
      },
    );
    final data = _extractApiData(response.data);
    final rawReplies = data['replies'];
    final replies = rawReplies is List ? rawReplies : const <dynamic>[];
    final items = <Map<String, dynamic>>[];
    for (final raw in replies) {
      final reply = _asMap(raw);
      if (reply == null) continue;
      final content = _asMap(reply['content']);
      final message = content?['message'];
      if (message is! String || message.trim().isEmpty) continue;
      items.add(<String, dynamic>{
        'text': _truncate(message.trim(), 500),
        'like': _asInt(reply['like']) ?? 0,
        'replyCount': _asInt(reply['rcount']) ?? 0,
        'createdAt': _asInt(reply['ctime']) ?? 0,
      });
      if (items.length >= 20) break;
    }
    return <String, dynamic>{
      'items': items,
      'count': _asInt(data['page']?['count']) ?? items.length,
    };
  }

  static Future<Map<String, dynamic>> _fetchUpVideos(
    int upUid,
    String currentBvid,
  ) async {
    if (upUid <= 0) {
      throw const FormatException('missing uploader uid');
    }
    final baseParams = <String, Object>{
      'mid': upUid,
      'ps': 10,
      'pn': 1,
      'tid': 0,
      'order': 'pubdate',
      'platform': 'web',
      'web_location': 1550101,
      'order_avoided': true,
    };
    final mixinKey = await _getWbiMixinKey();
    final path = mixinKey == null
        ? '/x/space/arc/search'
        : '/x/space/wbi/arc/search';
    final params = mixinKey == null
        ? baseParams
        : _signWbiParams(baseParams, mixinKey);
    final response = await _dio.get<dynamic>(
      path,
      queryParameters: params,
    );
    final data = _extractApiData(response.data);
    final listRoot = _asMap(data['list']);
    final rawItems = listRoot?['vlist'] ?? data['item'] ?? data['archives'];
    if (rawItems is! List) {
      throw const FormatException('invalid archive list');
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in rawItems) {
      final item = _asMap(raw);
      if (item == null) continue;
      final videoBvid = item['bvid'] is String ? item['bvid'] as String : '';
      if (videoBvid.isEmpty || videoBvid == currentBvid) continue;
      items.add(<String, dynamic>{
        'bvid': videoBvid,
        'title': item['title'] is String ? item['title'] as String : '',
        'duration': item['duration'] ?? item['length'] ?? 0,
        'play': _asInt(item['play']) ?? 0,
        'commentCount': _asInt(item['video_review']) ?? 0,
        'createdAt': _asInt(item['created'] ?? item['pubdate']) ?? 0,
      });
      if (items.length >= 10) break;
    }
    return <String, dynamic>{
      'items': items,
      'count': _asInt(data['page']?['count']) ?? items.length,
    };
  }

  static Future<Map<String, dynamic>> _fetchSubtitle({
    required int? aid,
    required int? cid,
    required String bvid,
  }) async {
    if (aid == null || aid <= 0 || cid == null || cid <= 0) {
      throw const FormatException('missing aid or cid');
    }
    final baseParams = <String, Object>{
      'aid': aid,
      'bvid': bvid,
      'cid': cid,
    };
    final mixinKey = await _getWbiMixinKey();
    final path = mixinKey == null ? '/x/player/v2' : '/x/player/wbi/v2';
    final params = mixinKey == null
        ? baseParams
        : _signWbiParams(baseParams, mixinKey);
    final response = await _dio.get<dynamic>(
      path,
      queryParameters: params,
    );
    final data = _extractApiData(response.data);
    final subtitle = _asMap(data['subtitle']);
    final rawList = subtitle?['subtitles'];
    final list = rawList is List ? rawList : const <dynamic>[];
    final languages = <String>[];
    final names = <String>[];
    final candidates = <Map<String, String>>[];
    for (final raw in list) {
      final item = _asMap(raw);
      if (item == null) continue;
      final lan = item['lan'];
      if (lan is! String || lan.isEmpty) continue;
      final name = item['lan_doc'] is String ? item['lan_doc'] as String : lan;
      if (!languages.contains(lan)) {
        languages.add(lan);
        names.add(name);
      }
      final url = _normalizeSubtitleUrl(item['subtitle_url']);
      if (url != null) {
        candidates.add({'lan': lan, 'name': name, 'url': url});
      }
    }
    if (list.isEmpty) {
      return <String, dynamic>{
        'available': false,
        'count': 0,
        'languages': const <String>[],
        'names': const <String>[],
        'language': '',
        'segments': const <Map<String, dynamic>>[],
        'text': '',
        'bonus': 0,
      };
    }
    if (candidates.isEmpty) {
      throw const FormatException('no allowed subtitle url');
    }
    candidates.sort((a, b) {
      final priority = _subtitlePriority(
        a['lan']!,
      ).compareTo(_subtitlePriority(b['lan']!));
      if (priority != 0) return priority;
      return a['lan']!.compareTo(b['lan']!);
    });
    for (final candidate in candidates) {
      try {
        final subtitleResponse = await _dio.get<dynamic>(candidate['url']!);
        final parsed = _parseSubtitlePayload(subtitleResponse.data);
        final segments = _asStringMapList(parsed['segments']);
        final text = parsed['text'] is String ? parsed['text'] as String : '';
        if (segments.isEmpty || text.trim().isEmpty) continue;
        return <String, dynamic>{
          'available': true,
          'count': languages.length,
          'languages': languages,
          'names': names,
          'language': candidate['lan']!,
          'segments': segments,
          'text': text,
          'bonus': 1,
        };
      } catch (_) {
        // Try the next subtitle language before degrading.
      }
    }
    throw const FormatException('subtitle content unavailable');
  }

  static int _subtitlePriority(String lan) {
    final normalized = lan.toLowerCase();
    if (normalized == 'zh-cn' ||
        normalized == 'zh-hans' ||
        normalized == 'ai-zh') {
      return 0;
    }
    if (normalized.startsWith('zh')) return 1;
    if (normalized.startsWith('ai-')) return 2;
    if (normalized.startsWith('en')) return 3;
    return 4;
  }

  static String? _normalizeSubtitleUrl(Object? value) {
    var url = value is String ? value.trim() : '';
    if (url.startsWith('//')) url = 'https:$url';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    final host = uri.host.toLowerCase();
    final allowed = _allowedSubtitleHosts.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
    if (!allowed) return null;
    return uri.toString();
  }

  static Map<String, dynamic> _parseSubtitlePayload(Object? payload) {
    dynamic decoded = payload;
    if (decoded is String) decoded = jsonDecode(decoded);
    final map = _asMap(decoded);
    if (map == null) throw const FormatException('invalid subtitle json');
    var body = map['body'];
    if (body == null) {
      final data = _asMap(map['data']);
      body = data?['body'];
    }
    if (body is! List) throw const FormatException('invalid subtitle body');
    final segments = <Map<String, dynamic>>[];
    var remaining = _maxSubtitleChars;
    for (final raw in body) {
      final item = _asMap(raw);
      if (item == null) continue;
      final content = item['content'];
      if (content is! String || content.trim().isEmpty) continue;
      final separator = segments.isEmpty ? 0 : 1;
      if (remaining <= separator) break;
      var text = content.trim();
      final maxLength = remaining - separator;
      if (text.length > maxLength) text = text.substring(0, maxLength);
      if (text.isEmpty) continue;
      final from = _asDouble(item['from']) ?? 0;
      final to = _asDouble(item['to']) ?? from;
      segments.add(<String, dynamic>{
        'from': from,
        'to': to < from ? from : to,
        'text': text,
      });
      remaining -= text.length + separator;
      if (segments.length >= _maxSubtitleSegments) break;
    }
    if (segments.isEmpty) {
      throw const FormatException('empty subtitle content');
    }
    return <String, dynamic>{
      'segments': segments,
      'text': segments.map((item) => item['text']).join(' '),
    };
  }

  static Future<Map<String, dynamic>> _fetchSponsorSegments(
    String bvid,
    int? cid,
  ) async {
    if (cid == null || cid <= 0) {
      throw const FormatException('missing cid');
    }
    final response = await _dio.get<dynamic>(
      '$_sponsorBaseUrl/api/skipSegments',
      queryParameters: {'videoID': bvid, 'cid': cid},
      options: Options(
        validateStatus: (status) =>
            status != null && (status == 200 || status == 404),
      ),
    );
    if (response.statusCode == 404) {
      return <String, dynamic>{'items': const <Map<String, dynamic>>[]};
    }
    final decoded = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (decoded is! List) {
      throw const FormatException('invalid sponsor segments');
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in decoded) {
      final item = _asMap(raw);
      if (item == null) continue;
      final segment = item['segment'];
      if (segment is! List || segment.length < 2) continue;
      final start = _asDouble(segment[0]);
      final end = _asDouble(segment[1]);
      if (start == null || end == null || start < 0 || end < start) continue;
      items.add(<String, dynamic>{
        'start': start,
        'end': end,
        'startMs': (start * 1000).round(),
        'endMs': (end * 1000).round(),
        'category': item['category'] is String
            ? item['category'] as String
            : 'sponsor',
        'actionType': item['actionType'] is String
            ? item['actionType'] as String
            : 'skip',
      });
      if (items.length >= 100) break;
    }
    items.sort((a, b) {
      final startCompare = (a['startMs'] as int).compareTo(b['startMs'] as int);
      if (startCompare != 0) return startCompare;
      return (a['endMs'] as int).compareTo(b['endMs'] as int);
    });
    return <String, dynamic>{'items': items};
  }

  static Future<String?> _getWbiMixinKey() {
    final fetchedAt = _wbiKeyFetchedAt;
    final now = DateTime.now();
    if (_wbiMixinKey != null &&
        fetchedAt != null &&
        fetchedAt.year == now.year &&
        fetchedAt.month == now.month &&
        fetchedAt.day == now.day) {
      return Future<String?>.value(_wbiMixinKey);
    }
    final existing = _wbiKeyFuture;
    if (existing != null) return existing;
    late final Future<String?> tracked;
    tracked = _fetchWbiMixinKey()
        .then((key) {
          if (key != null) {
            _wbiMixinKey = key;
            _wbiKeyFetchedAt = DateTime.now();
          }
          return key;
        })
        .catchError((_) => null)
        .whenComplete(() {
          if (identical(_wbiKeyFuture, tracked)) {
            _wbiKeyFuture = null;
          }
        });
    _wbiKeyFuture = tracked;
    return tracked;
  }

  static Future<String?> _fetchWbiMixinKey() async {
    final response = await _dio.get<dynamic>('/x/web-interface/nav');
    final data = _extractApiData(response.data);
    final wbiImg = _asMap(data['wbi_img']);
    final imgUrl = wbiImg?['img_url'];
    final subUrl = wbiImg?['sub_url'];
    if (imgUrl is! String || subUrl is! String) {
      throw const FormatException('missing wbi keys');
    }
    final imgKey = _wbiFileKey(imgUrl);
    final subKey = _wbiFileKey(subUrl);
    final orig = '$imgKey$subKey';
    if (orig.length < 32) {
      throw const FormatException('invalid wbi keys');
    }
    return String.fromCharCodes(_wbiMixinKeyEncTab.map(orig.codeUnitAt));
  }

  static String _wbiFileKey(String url) {
    final uri = Uri.tryParse(url);
    final segment = uri == null || uri.pathSegments.isEmpty
        ? url.split('/').last
        : uri.pathSegments.last;
    final dot = segment.indexOf('.');
    return dot < 0 ? segment : segment.substring(0, dot);
  }

  static Map<String, Object> _signWbiParams(
    Map<String, Object> params,
    String mixinKey,
  ) {
    final signed = Map<String, Object>.from(params);
    signed['wts'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final keys = signed.keys.toList()..sort();
    final query = keys
        .map((key) {
          final value = signed[key]!.toString().replaceAll(_wbiFilter, '');
          return '${Uri.encodeComponent(key)}=${Uri.encodeComponent(value)}';
        })
        .join('&');
    signed['w_rid'] = md5.convert(utf8.encode('$query$mixinKey')).toString();
    return signed;
  }

  static Map<String, dynamic> _extractApiData(Object? payload) {
    final map = _decodeJsonMap(payload);
    final code = _asInt(map['code']);
    if (code != null && code != 0) {
      final message = map['message'];
      throw FormatException(
        'bilibili api code $code${message is String ? ': $message' : ''}',
      );
    }
    final data = map['data'];
    if (data is! Map) {
      throw const FormatException('invalid bilibili response data');
    }
    return _asMap(data) ?? <String, dynamic>{};
  }

  static Map<String, dynamic> _decodeJsonMap(Object? payload) {
    if (payload is Map) return _asMap(payload) ?? <String, dynamic>{};
    if (payload is String && payload.trim().isNotEmpty) {
      final decoded = jsonDecode(payload);
      if (decoded is Map) return _asMap(decoded) ?? <String, dynamic>{};
    }
    throw const FormatException('invalid json response');
  }

  static EvidenceProfileLoaders _defaultProfileLoaders() {
    return const EvidenceProfileLoaders(
      history: _defaultHistoryLoader,
      favorites: _defaultFavoritesLoader,
      follows: _defaultFollowsLoader,
      likes: _defaultLikesLoader,
      coins: _defaultCoinsLoader,
    );
  }

  static Future<Map<String, dynamic>> _defaultHistoryLoader() async {
    final uid = _currentUid();
    if (uid == null) {
      return <String, dynamic>{
        'items': const <Map<String, dynamic>>[],
        'localHistoryCount': _localWatchCount(),
      };
    }
    final result = await UserHttp.historyList(type: 'all', ps: 50);
    final data = result.dataOrNull;
    if (data == null) {
      throw Exception(result.toString());
    }
    final list = data.list ?? const [];
    final items = <Map<String, dynamic>>[];
    for (final item in list) {
      items.add(<String, dynamic>{
        'progress': item.progress,
        'duration': item.duration,
        'tag': item.tagName,
        'title': item.title,
        'uploader': item.authorName,
      });
    }
    return <String, dynamic>{
      'items': items,
      'localHistoryCount': _localWatchCount(),
    };
  }

  static Future<Map<String, dynamic>> _defaultFavoritesLoader() async {
    final uid = _currentUid();
    if (uid == null) {
      return <String, dynamic>{
        'folders': const <Map<String, dynamic>>[],
        'count': 0,
      };
    }
    final result = await FavHttp.userfavFolder(pn: 1, ps: 50, mid: uid);
    final data = result.dataOrNull;
    if (data == null) {
      throw Exception(result.toString());
    }
    final folders = data.list ?? const [];
    var totalVideos = 0;
    for (final folder in folders) {
      totalVideos += folder.mediaCount < 0 ? 0 : folder.mediaCount;
    }
    final selected = folders.where((folder) => folder.id > 0).take(5);
    var attempted = 0;
    final fetched = await Future.wait(
      selected.map((folder) async {
        attempted++;
        try {
          final detail = await FavHttp.userFavFolderDetail(
            mediaId: folder.id,
            pn: 1,
            ps: 20,
          );
          final detailData = detail.dataOrNull;
          if (detailData == null) return null;
          final medias = detailData.medias ?? const [];
          return <String, dynamic>{
            'mediaCount': folder.mediaCount,
            'items': [
              for (final media in medias.take(20))
                <String, dynamic>{
                  'title': media.title,
                  'uploader': media.upper?.name,
                },
            ],
          };
        } catch (_) {
          return null;
        }
      }),
    );
    final loaded = fetched.whereType<Map<String, dynamic>>().toList();
    if (attempted > 0 && loaded.isEmpty) {
      throw Exception('favorite folder content unavailable');
    }
    return <String, dynamic>{
      'count': data.count ?? folders.length,
      'videoCount': totalVideos,
      'folders': loaded,
    };
  }

  static Future<Map<String, dynamic>> _defaultFollowsLoader() async {
    final uid = _currentUid();
    if (uid == null) {
      return <String, dynamic>{'total': 0, 'items': const <dynamic>[]};
    }
    final result = await FollowHttp.followings(vmid: uid, pn: 1, ps: 50);
    final data = result.dataOrNull;
    if (data == null) {
      throw Exception(result.toString());
    }
    final list = data.list ?? const [];
    return <String, dynamic>{
      'total': data.total ?? list.length,
      'items': [
        for (final item in list.take(50))
          <String, dynamic>{
            'name': item.uname,
            if (item.officialVerify?.desc?.trim().isNotEmpty ?? false)
              'tags': [item.officialVerify!.desc!.trim()],
          },
      ],
    };
  }

  static Future<Map<String, dynamic>> _defaultLikesLoader() async {
    final uid = _currentUid();
    if (uid == null) {
      return <String, dynamic>{'total': 0, 'items': const <dynamic>[]};
    }
    final result = await MemberHttp.likeArc(mid: uid, page: 1);
    final data = result.dataOrNull;
    if (data == null) {
      throw Exception(result.toString());
    }
    final items = data.item ?? const [];
    return <String, dynamic>{
      'total': data.count ?? items.length,
      'items': [
        for (final item in items.take(30))
          <String, dynamic>{'title': item.title},
      ],
    };
  }

  static Future<Map<String, dynamic>> _defaultCoinsLoader() async {
    final uid = _currentUid();
    if (uid == null) {
      return <String, dynamic>{'total': 0, 'items': const <dynamic>[]};
    }
    final result = await MemberHttp.coinArc(mid: uid, page: 1);
    final data = result.dataOrNull;
    if (data == null) {
      throw Exception(result.toString());
    }
    final items = data.item ?? const [];
    return <String, dynamic>{
      'total': data.count ?? items.length,
      'items': [
        for (final item in items.take(30))
          <String, dynamic>{'title': item.title},
      ],
    };
  }

  static int? _currentUid() {
    if (debugCurrentUid != null) {
      return debugCurrentUid! > 0 ? debugCurrentUid : null;
    }
    try {
      final dynamic raw = GStorage.userInfo.get('userInfoCache');
      if (raw == null) return null;
      final dynamic isLogin;
      final dynamic mid;
      if (raw is Map) {
        isLogin = raw['isLogin'];
        mid = raw['mid'];
      } else {
        isLogin = raw.isLogin;
        mid = raw.mid;
      }
      if (isLogin == false) return null;
      if (mid is int && mid > 0) return mid;
      if (mid is String) {
        final parsed = int.tryParse(mid);
        if (parsed != null && parsed > 0) return parsed;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static int _localWatchCount() {
    try {
      return GStorage.watchProgress.length;
    } catch (_) {
      return 0;
    }
  }

  static Box<dynamic>? _localCacheBox() {
    try {
      return GStorage.localCache;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _emptyItemAggregate() => <String, dynamic>{
    'videos': 0,
    'folders': 0,
    'count': 0,
    'keywords': <String, int>{},
    'uploaders': <String, int>{},
  };

  static Map<String, dynamic> _emptyHistoryAggregate() => <String, dynamic>{
    'count': 0,
    'completed': 0,
    'quickExit': 0,
    'tags': <String, int>{},
    'keywords': <String, int>{},
    'uploaders': <String, int>{},
  };

  static Map<String, dynamic> _aggregateHistory(Map<String, dynamic> raw) {
    final rawItems = raw['items'];
    final items = rawItems is List ? rawItems : const <dynamic>[];
    final collected = <Map<String, dynamic>>[];
    for (final rawItem in items) {
      final item = _asMap(rawItem);
      if (item != null) collected.add(item);
    }
    var count = collected.length;
    if (count == 0) {
      count =
          _asInt(raw['count']) ?? _asNonNegativeInt(raw['localHistoryCount']);
    }
    var completed = 0;
    var quickExit = 0;
    final tagCounts = <String, int>{};
    final keywordCounts = <String, int>{};
    final uploaderCounts = <String, int>{};
    for (final item in collected) {
      final progress = _asInt(item['progress']);
      final duration = _asInt(item['duration']);
      final isComplete =
          progress == -1 ||
          (progress != null &&
              duration != null &&
              duration > 0 &&
              progress / duration >= 0.95);
      if (isComplete) {
        completed++;
      } else if (progress != null &&
          duration != null &&
          duration > 0 &&
          progress >= 0 &&
          progress / duration < shortWatchRatioThreshold) {
        quickExit++;
      }
      final tag = item['tag'];
      if (tag is String && tag.trim().isNotEmpty) {
        _addCount(tagCounts, tag);
      }
      _addItemPreferences(item, keywordCounts, uploaderCounts);
    }
    if (collected.isEmpty) {
      completed = _asNonNegativeInt(
        raw['completed'] ?? raw['completedCount'],
      );
      quickExit = _asNonNegativeInt(raw['quickExit'] ?? raw['quickExitCount']);
    }
    return <String, dynamic>{
      'count': count < 0 ? 0 : count,
      'completed': completed < 0 ? 0 : completed,
      'quickExit': quickExit < 0 ? 0 : quickExit,
      'tags': tagCounts,
      'keywords': keywordCounts,
      'uploaders': uploaderCounts,
    };
  }

  static Map<String, dynamic> _aggregateFavorites(Map<String, dynamic> raw) {
    final rawFolders = raw['folders'];
    final folders = rawFolders is List ? rawFolders : const <dynamic>[];
    final keywordCounts = <String, int>{};
    final uploaderCounts = <String, int>{};
    var folderCount = _asInt(raw['folderCount'] ?? raw['count']);
    var videoCount = _asInt(raw['videoCount'] ?? raw['favoriteCount']);
    var mediaSum = 0;
    var folderEntries = 0;
    for (final rawFolder in folders) {
      final folder = _asMap(rawFolder);
      if (folder == null) continue;
      folderEntries++;
      mediaSum += _asNonNegativeInt(folder['mediaCount']);
      final folderItems = folder['items'];
      if (folderItems is List) {
        for (final rawItem in folderItems) {
          final item = _asMap(rawItem);
          if (item == null) continue;
          _addItemPreferences(item, keywordCounts, uploaderCounts);
        }
      }
    }
    final flatItems = raw['items'];
    if (flatItems is List) {
      for (final rawItem in flatItems) {
        final item = _asMap(rawItem);
        if (item == null) continue;
        _addItemPreferences(item, keywordCounts, uploaderCounts);
      }
    }
    folderCount ??= folderEntries;
    videoCount ??= mediaSum;
    return <String, dynamic>{
      'videos': videoCount < 0 ? 0 : videoCount,
      'folders': folderCount < 0 ? 0 : folderCount,
      'keywords': keywordCounts,
      'uploaders': uploaderCounts,
    };
  }

  static Map<String, dynamic> _aggregateItemSource(
    Map<String, dynamic> raw,
  ) {
    final keywordCounts = <String, int>{};
    final uploaderCounts = <String, int>{};
    final rawItems = raw['items'];
    final items = rawItems is List ? rawItems : const <dynamic>[];
    for (final rawItem in items) {
      final item = _asMap(rawItem);
      if (item == null) continue;
      _addItemPreferences(item, keywordCounts, uploaderCounts);
    }
    final total = _asInt(raw['total'] ?? raw['count']);
    return <String, dynamic>{
      'count': total != null ? (total < 0 ? 0 : total) : items.length,
      'keywords': keywordCounts,
      'uploaders': uploaderCounts,
    };
  }

  static Map<String, dynamic> _historyFromCache(Map<String, dynamic> raw) {
    return <String, dynamic>{
      'count': _asNonNegativeInt(raw['count']),
      'completed': _asNonNegativeInt(raw['completed']),
      'quickExit': _asNonNegativeInt(raw['quickExit']),
      'tags': _readCountMap(raw['tags']),
      'keywords': _readCountMap(raw['keywords']),
      'uploaders': _readCountMap(raw['uploaders']),
    };
  }

  static Map<String, dynamic> _favoritesFromCache(Map<String, dynamic> raw) {
    return <String, dynamic>{
      'videos': _asNonNegativeInt(raw['videos']),
      'folders': _asNonNegativeInt(raw['folders']),
      'keywords': _readCountMap(raw['keywords']),
      'uploaders': _readCountMap(raw['uploaders']),
    };
  }

  static Map<String, dynamic> _itemSourceFromCache(
    Map<String, dynamic> raw,
  ) {
    return <String, dynamic>{
      'count': _asNonNegativeInt(raw['count']),
      'keywords': _readCountMap(raw['keywords']),
      'uploaders': _readCountMap(raw['uploaders']),
    };
  }

  static void _addItemPreferences(
    Map<String, dynamic> item,
    Map<String, int> keywordCounts,
    Map<String, int> uploaderCounts,
  ) {
    _addPreferenceField(item['keywords'], keywordCounts);
    _addPreferenceField(item['tags'], keywordCounts);
    _addPreferenceField(item['tag'], keywordCounts);
    final title = item['title'];
    if (title is String && title.trim().isNotEmpty) {
      for (final token in _extractKeywords(title)) {
        _addCount(keywordCounts, token);
      }
    }
    final uploader =
        item['uploader'] ?? item['author'] ?? item['up'] ?? item['name'];
    if (uploader is String && uploader.trim().isNotEmpty) {
      _addCount(uploaderCounts, uploader);
    }
  }

  static void _addPreferenceField(
    Object? value,
    Map<String, int> counts,
  ) {
    if (value is String) {
      _addCount(counts, value);
      return;
    }
    if (value is List) {
      for (final item in value) {
        if (item is String) _addCount(counts, item);
      }
    }
  }

  static List<String> _extractKeywords(String text) {
    final result = <String>{};
    final ascii = RegExp(r'[A-Za-z][A-Za-z0-9]{1,23}');
    for (final match in ascii.allMatches(text)) {
      final token = match.group(0)!.toLowerCase();
      if (!_keywordStopWords.contains(token)) result.add(token);
      if (result.length >= 12) break;
    }
    final cjk = RegExp(r'[\u4e00-\u9fff]+');
    for (final match in cjk.allMatches(text)) {
      final run = match.group(0)!;
      if (run.length <= 4) {
        if (!_keywordStopWords.contains(run)) result.add(run);
      } else {
        for (var index = 0; index < run.length - 1; index++) {
          final token = run.substring(index, index + 2);
          if (!_keywordStopWords.contains(token)) result.add(token);
          if (result.length >= 12) break;
        }
      }
      if (result.length >= 12) break;
    }
    return result.take(12).toList();
  }

  static void _addCount(Map<String, int> counts, String token) {
    final normalized = token.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) return;
    final key = normalized.length > 40
        ? normalized.substring(0, 40)
        : normalized;
    counts[key] = (counts[key] ?? 0) + 1;
  }

  static Map<String, int> _readCountMap(Object? value) {
    final map = _asMap(value);
    if (map == null) return <String, int>{};
    final result = <String, int>{};
    for (final entry in map.entries) {
      final count = _asInt(entry.value);
      if (count != null && count > 0) result[entry.key] = count;
    }
    return result;
  }

  static void _mergeCountMaps(Map<String, int> target, Object? source) {
    final map = _asMap(source);
    if (map == null) return;
    for (final entry in map.entries) {
      final count = _asInt(entry.value);
      if (count != null && count > 0) {
        target[entry.key] = (target[entry.key] ?? 0) + count;
      }
    }
  }

  static Map<String, double> _normalizeCounts(
    Map<String, int> counts,
    int limit,
  ) {
    if (counts.isEmpty) return <String, double>{};
    final entries = counts.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) {
        final countCompare = b.value.compareTo(a.value);
        if (countCompare != 0) return countCompare;
        return a.key.compareTo(b.key);
      });
    final total = entries.fold<int>(0, (sum, entry) => sum + entry.value);
    if (total <= 0) return <String, double>{};
    final result = <String, double>{};
    for (final entry in entries.take(limit)) {
      result[entry.key] = _round4(entry.value / total);
    }
    return result;
  }

  static String _profileCacheKeyFor(int? uid) {
    final scope = uid == null || uid <= 0 ? 'local' : '$uid';
    return '$_profileCacheKeyPrefix$scope';
  }

  @visibleForTesting
  static String profileCacheKeyForTesting(int? uid) => _profileCacheKeyFor(uid);

  static Map<String, dynamic>? _readProfileCache(String key) {
    try {
      final raw = _localCacheBox()?.get(key);
      if (raw is! Map) return null;
      return _asMap(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeProfileCache(
    String key,
    Map<String, dynamic> payload,
  ) async {
    final box = _localCacheBox();
    if (box == null) return;
    try {
      await box.put(key, payload);
    } catch (_) {
      // Cache failures never break profile generation.
    }
  }

  static void _markCached(Map<String, dynamic> sourceStatus, String name) {
    final status = _asMap(sourceStatus[name]);
    if (status == null) return;
    status['cached'] = true;
    sourceStatus[name] = status;
  }

  static String _describeError(Object error) {
    if (error is TimeoutException) return 'timeout';
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'timeout';
        case DioExceptionType.badResponse:
          final status = error.response?.statusCode;
          return status == null ? 'HTTP error' : 'HTTP $status';
        default:
          return error.type.name;
      }
    }
    if (error is FormatException) return error.message;
    if (error is ArgumentError) {
      return error.message?.toString() ?? 'invalid argument';
    }
    return error.toString();
  }

  static String _normalizeUrl(Object? value) {
    var url = value is String ? value.trim() : '';
    if (url.startsWith('//')) url = 'https:$url';
    if (url.startsWith('http://')) {
      url = 'https://${url.substring('http://'.length)}';
    }
    return url;
  }

  static String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) return value;
    return value.substring(0, maxLength);
  }

  static double _round4(num value) => (value * 10000).roundToDouble() / 10000;

  static Map<String, dynamic>? _asMap(Object? value) {
    if (value is! Map) return null;
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      if (entry.key is String) {
        result[entry.key as String] = entry.value;
      }
    }
    return result;
  }

  static List<Map<String, dynamic>> _asStringMapList(Object? value) {
    if (value is! List) return const <Map<String, dynamic>>[];
    final result = <Map<String, dynamic>>[];
    for (final item in value) {
      final map = _asMap(item);
      if (map != null) result.add(map);
    }
    return result;
  }

  static List<String> _asStringList(Object? value) {
    if (value is! List) return <String>[];
    return [
      for (final item in value)
        if (item is String) item,
    ];
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static int _asNonNegativeInt(Object? value) {
    final parsed = _asInt(value) ?? 0;
    return parsed < 0 ? 0 : parsed;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }
}
