import 'dart:convert';

import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:hive_ce/hive.dart';

const String kCommunityDefaultBaseUrl = 'https://bilibili-blocker.guoyunhe.me';

final RegExp _categoryCodeRegExp = RegExp(
  r'^[a-z0-9_-]+$',
  caseSensitive: false,
);

Map<String, dynamic>? _toStringMap(Object? value) {
  if (value is! Map) return null;
  final result = <String, dynamic>{};
  for (final entry in value.entries) {
    if (entry.key is String) {
      result[entry.key as String] = entry.value;
    }
  }
  return result;
}

Set<int> _readIntSet(Object? value) {
  if (value is! Iterable) return <int>{};
  return {
    for (final item in value)
      if (item is int && item >= 0) item,
  };
}

DateTime? _readDateTime(Object? value) {
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  return null;
}

String _normalizeSubscriptionUrl(String raw) {
  final value = raw.trim();
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty) {
    throw ArgumentError.value(raw, 'url', '订阅地址必须是有效的 http(s) URL');
  }
  return value;
}

String? _tryNormalizeSubscriptionUrl(String raw) {
  try {
    return _normalizeSubscriptionUrl(raw);
  } on ArgumentError {
    return null;
  }
}

Dio _createDio() {
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 15),
    ),
  );
}

/// A built-in or remote category published by Bilibili Blocker.
class CommunityCategory {
  const CommunityCategory({
    required this.code,
    required this.name,
    this.description = '',
    this.recommended = false,
    this.uidCount,
  });

  final String code;
  final String name;
  final String description;
  final bool recommended;
  final int? uidCount;

  static CommunityCategory? fromJson(Object? value) {
    final map = _toStringMap(value);
    if (map == null) return null;
    final code = map['code'];
    final name = map['name'];
    final description = map['description'];
    final recommended = map['recommended'];
    final uidCount = map['uidCount'];
    if (code is! String ||
        !_categoryCodeRegExp.hasMatch(code) ||
        name is! String ||
        name.trim().isEmpty ||
        description is! String ||
        recommended is! bool) {
      return null;
    }
    return CommunityCategory(
      code: code,
      name: name.trim(),
      description: description.trim(),
      recommended: recommended,
      uidCount: uidCount is int && uidCount >= 0 ? uidCount : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'code': code,
      'name': name,
      'description': description,
      'recommended': recommended,
      'uidCount': uidCount,
    };
  }
}

/// A user-supplied text subscription containing one UID per line.
class CommunitySubscription {
  const CommunitySubscription({
    required this.url,
    this.name = '',
    this.enabled = true,
  });

  final String url;
  final String name;
  final bool enabled;

  String get displayName {
    final trimmed = name.trim();
    return trimmed.isEmpty ? url : trimmed;
  }

  CommunitySubscription copyWith({String? name, bool? enabled}) {
    return CommunitySubscription(
      url: url,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
    );
  }

  static CommunitySubscription? fromJson(Object? value) {
    final map = _toStringMap(value);
    if (map == null) return null;
    final rawUrl = map['url'];
    if (rawUrl is! String) return null;
    final url = _tryNormalizeSubscriptionUrl(rawUrl);
    if (url == null) return null;
    final rawName = map['name'];
    final name = rawName is String ? rawName.trim() : '';
    final rawEnabled = map['enabled'];
    final enabled = rawEnabled is bool ? rawEnabled : true;
    return CommunitySubscription(url: url, name: name, enabled: enabled);
  }

  Map<String, dynamic> toJson() {
    return {'url': url, 'name': name, 'enabled': enabled};
  }
}

enum CommunityMatchType { blacklist, category, customSubscription }

class CommunityMatch {
  const CommunityMatch({
    required this.type,
    required this.reason,
    this.code,
    this.name,
    this.url,
  });

  final CommunityMatchType type;
  final String reason;
  final String? code;
  final String? name;
  final String? url;
}

class Community {
  Community({
    this.onSettingsChanged,
    Dio? dio,
    Box? cache,
    String baseUrl = kCommunityDefaultBaseUrl,
    bool Function(int uid)? isFollowed,
    DateTime Function()? now,
  }) : _dio = dio ?? _createDio(),
       _storageBox = cache,
       _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _followedCheck = isFollowed,
       _now = now ?? DateTime.now {
    _ensureLoaded();
  }

  static const String _settingsKey = 'communityScreening.settings.v1';
  static const String _metaKey = 'communityScreening.meta.v1';
  static const String _ruleKeyPrefix = 'communityScreening.rule.v1.';
  static const String _customKeyPrefix = 'communityScreening.custom.v1.';

  final Dio _dio;
  final void Function()? onSettingsChanged;
  final Box? _storageBox;
  final String _baseUrl;
  final bool Function(int uid)? _followedCheck;
  final DateTime Function() _now;

  bool _loaded = false;
  bool _enabled = true;
  bool _exemptFollowed = true;
  final List<CommunityCategory> _categories = [];
  final Map<String, CommunityCategory> _categoryByCode = {};
  final Map<String, bool> _categoryOverrides = {};
  final Map<String, Set<int>> _ruleUids = {};
  final List<CommunitySubscription> _subscriptions = [];
  final Map<String, Set<int>> _customRuleUids = {};
  final Set<int> _blacklist = {};
  final Set<int> _whitelist = {};
  final Set<int> _followedUids = {};
  DateTime? _definitionsUpdatedAt;
  DateTime? _lastRefreshAt;
  List<String> _lastRefreshErrors = const [];
  Future<void>? _refreshing;

  Box? get _store {
    final provided = _storageBox;
    if (provided != null) return provided;
    try {
      return GStorage.localCache;
    } catch (_) {
      return null;
    }
  }

  bool get enabled {
    _ensureLoaded();
    return _enabled;
  }

  bool get exemptFollowed {
    _ensureLoaded();
    return _exemptFollowed;
  }

  List<CommunityCategory> get categories {
    _ensureLoaded();
    return List.unmodifiable(_categories);
  }

  List<CommunitySubscription> get subscriptions {
    _ensureLoaded();
    return List.unmodifiable(_subscriptions);
  }

  Set<int> get blacklist {
    _ensureLoaded();
    return Set.unmodifiable(_blacklist);
  }

  Set<int> get whitelist {
    _ensureLoaded();
    return Set.unmodifiable(_whitelist);
  }

  Set<int> get followedUids {
    _ensureLoaded();
    return Set.unmodifiable(_followedUids);
  }

  DateTime? get lastRefreshAt {
    _ensureLoaded();
    return _lastRefreshAt;
  }

  DateTime? get definitionsUpdatedAt {
    _ensureLoaded();
    return _definitionsUpdatedAt;
  }

  List<String> get lastRefreshErrors {
    _ensureLoaded();
    return List.unmodifiable(_lastRefreshErrors);
  }

  bool isCategoryEnabled(String code) {
    _ensureLoaded();
    return _isCategoryEnabledLoaded(code);
  }

  bool _isCategoryEnabledLoaded(String code) {
    final override = _categoryOverrides[code];
    if (override != null) return override;
    return _categoryByCode[code]?.recommended ?? false;
  }

  bool isSubscriptionEnabled(String url) {
    _ensureLoaded();
    final target = url.trim();
    for (final subscription in _subscriptions) {
      if (subscription.url == target) return subscription.enabled;
    }
    return false;
  }

  Future<void> setEnabled(bool value) async {
    _ensureLoaded();
    _enabled = value;
    await _writeSettings();
  }

  Future<void> setExemptFollowed(bool value) async {
    _ensureLoaded();
    _exemptFollowed = value;
    await _writeSettings();
  }

  Future<void> setCategoryEnabled(String code, bool value) async {
    _ensureLoaded();
    _categoryOverrides[code] = value;
    await _writeSettings();
  }

  Future<void> setBlacklist(Iterable<int> uids) async {
    _ensureLoaded();
    _blacklist
      ..clear()
      ..addAll(uids.where((uid) => uid >= 0));
    await _writeSettings();
  }

  Future<void> addBlacklist(int uid) async {
    if (uid < 0) throw ArgumentError.value(uid, 'uid');
    _ensureLoaded();
    _blacklist.add(uid);
    await _writeSettings();
  }

  Future<void> removeBlacklist(int uid) async {
    _ensureLoaded();
    _blacklist.remove(uid);
    await _writeSettings();
  }

  Future<void> setWhitelist(Iterable<int> uids) async {
    _ensureLoaded();
    _whitelist
      ..clear()
      ..addAll(uids.where((uid) => uid >= 0));
    await _writeSettings();
  }

  Future<void> addWhitelist(int uid) async {
    if (uid < 0) throw ArgumentError.value(uid, 'uid');
    _ensureLoaded();
    _whitelist.add(uid);
    await _writeSettings();
  }

  Future<void> removeWhitelist(int uid) async {
    _ensureLoaded();
    _whitelist.remove(uid);
    await _writeSettings();
  }

  Future<void> setFollowedUids(Iterable<int> uids) async {
    _ensureLoaded();
    _followedUids
      ..clear()
      ..addAll(uids.where((uid) => uid >= 0));
    await _writeSettings();
  }

  Future<void> setFollowed(int uid, bool followed) async {
    if (uid < 0) throw ArgumentError.value(uid, 'uid');
    _ensureLoaded();
    if (followed) {
      _followedUids.add(uid);
    } else {
      _followedUids.remove(uid);
    }
    await _writeSettings();
  }

  Future<void> addSubscription({
    required String url,
    String? name,
    bool enabled = true,
  }) async {
    _ensureLoaded();
    final normalized = _normalizeSubscriptionUrl(url);
    final trimmedName = name?.trim() ?? '';
    final subscription = CommunitySubscription(
      url: normalized,
      name: trimmedName,
      enabled: enabled,
    );
    final index = _subscriptions.indexWhere(
      (item) => item.url == normalized,
    );
    if (index >= 0) {
      _subscriptions[index] = subscription;
    } else {
      _subscriptions.add(subscription);
    }
    await _writeSettings();
  }

  Future<void> removeSubscription(String url) async {
    _ensureLoaded();
    final target = url.trim();
    _subscriptions.removeWhere((item) => item.url == target);
    _customRuleUids.remove(target);
    final box = _store;
    if (box != null) {
      await box.delete(_customKey(target));
    }
    await _writeSettings();
  }

  Future<void> setSubscriptionEnabled(String url, bool enabled) async {
    _ensureLoaded();
    final target = url.trim();
    final index = _subscriptions.indexWhere((item) => item.url == target);
    if (index < 0) return;
    _subscriptions[index] = _subscriptions[index].copyWith(enabled: enabled);
    await _writeSettings();
  }

  CommunityMatch? match(int uid) {
    _ensureLoaded();
    if (!_enabled || uid < 0) return null;
    if (_whitelist.contains(uid)) return null;
    if (_blacklist.contains(uid)) {
      return const CommunityMatch(
        type: CommunityMatchType.blacklist,
        reason: '黑名单',
      );
    }
    if (_exemptFollowed && _isFollowed(uid)) return null;
    for (final category in _categories) {
      if (!_isCategoryEnabledLoaded(category.code)) continue;
      if (_ruleUids[category.code]?.contains(uid) ?? false) {
        return CommunityMatch(
          type: CommunityMatchType.category,
          reason: category.name,
          code: category.code,
          name: category.name,
        );
      }
    }
    for (final subscription in _subscriptions) {
      if (!subscription.enabled) continue;
      if (_customRuleUids[subscription.url]?.contains(uid) ?? false) {
        final displayName = subscription.displayName;
        return CommunityMatch(
          type: CommunityMatchType.customSubscription,
          reason: '自定义订阅：$displayName',
          name: displayName,
          url: subscription.url,
        );
      }
    }
    return null;
  }

  String? reason(int uid) => match(uid)?.reason;

  Future<void> refresh() {
    _ensureLoaded();
    final existing = _refreshing;
    if (existing != null) return existing;
    late final Future<void> tracked;
    tracked = _performRefresh().whenComplete(() {
      if (identical(_refreshing, tracked)) {
        _refreshing = null;
      }
    });
    _refreshing = tracked;
    return tracked;
  }

  Future<void> _performRefresh() async {
    final errors = <String>[];
    await _refreshDefinitions(errors);
    for (final category in List<CommunityCategory>.of(_categories)) {
      await _refreshBuiltInCategory(category, errors);
    }
    for (final subscription
        in List<CommunitySubscription>.of(_subscriptions)) {
      await _refreshCustomSubscription(subscription, errors);
    }
    _lastRefreshErrors = List.unmodifiable(errors);
    _lastRefreshAt = _now();
    await _writeMeta();
  }

  Future<void> _refreshDefinitions(List<String> errors) async {
    try {
      final response = await _dio.get<String>(
        '$_baseUrl/api/flags',
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Accept': 'application/json'},
        ),
      );
      final decoded = jsonDecode(response.data ?? '');
      final rawData = decoded is Map ? decoded['data'] : null;
      if (rawData is! List || rawData.isEmpty) {
        throw const FormatException('分类列表格式无效');
      }
      final parsed = <CommunityCategory>[];
      final seen = <String>{};
      for (final item in rawData) {
        final category = CommunityCategory.fromJson(item);
        if (category == null) {
          throw const FormatException('分类列表格式无效');
        }
        if (seen.add(category.code)) parsed.add(category);
      }
      _setCategories(parsed);
      _definitionsUpdatedAt = _now();
      await _writeMeta();
    } catch (error) {
      errors.add('分类列表：${_describeError(error)}');
    }
  }

  Future<void> _refreshBuiltInCategory(
    CommunityCategory category,
    List<String> errors,
  ) async {
    final url =
        '$_baseUrl/uploads/rules/${Uri.encodeComponent(category.code)}.txt';
    try {
      final uids = await _fetchUidSet(url);
      _ruleUids[category.code] = uids;
      final box = _store;
      if (box != null) {
        final sorted = uids.toList()..sort();
        await box.put(_ruleKey(category.code), {
          'uids': sorted,
          'updatedAt': _now().millisecondsSinceEpoch,
        });
      }
    } catch (error) {
      errors.add('${category.code}: ${_describeError(error)}');
    }
  }

  Future<void> _refreshCustomSubscription(
    CommunitySubscription subscription,
    List<String> errors,
  ) async {
    try {
      final uids = await _fetchUidSet(subscription.url);
      _customRuleUids[subscription.url] = uids;
      final box = _store;
      if (box != null) {
        final sorted = uids.toList()..sort();
        await box.put(_customKey(subscription.url), {
          'uids': sorted,
          'updatedAt': _now().millisecondsSinceEpoch,
        });
      }
    } catch (error) {
      errors.add('${subscription.displayName}: ${_describeError(error)}');
    }
  }

  Future<Set<int>> _fetchUidSet(String url) async {
    final response = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/plain'},
      ),
    );
    final uids = _parseUids(response.data ?? '');
    if (uids.isEmpty) {
      throw const FormatException('规则内容为空或无效');
    }
    return uids;
  }

  static Set<int> _parseUids(String body) {
    final result = <int>{};
    for (final rawLine in body.split(RegExp(r'\r?\n'))) {
      final line = rawLine.split('#').first.trim();
      if (line.isEmpty) continue;
      for (final token in line.split(RegExp(r'[\s,;]+'))) {
        if (token.isEmpty) continue;
        final uid = int.tryParse(token);
        if (uid != null && uid >= 0) result.add(uid);
      }
    }
    return result;
  }

  static String _describeError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status != null) return 'HTTP $status';
      return error.type.name;
    }
    if (error is FormatException) return error.message;
    if (error is ArgumentError) return error.message?.toString() ?? '参数错误';
    return error.toString();
  }

  bool _isFollowed(int uid) {
    return _followedUids.contains(uid) || (_followedCheck?.call(uid) ?? false);
  }

  void _setCategories(List<CommunityCategory> categories) {
    _categories
      ..clear()
      ..addAll(categories);
    _categoryByCode
      ..clear()
      ..addEntries(
        categories.map((category) => MapEntry(category.code, category)),
      );
  }

  void _ensureLoaded() {
    if (_loaded) return;
    final box = _store;
    if (box == null) return;
    _loaded = true;
    _loadSettings(box);
    _loadMeta(box);
    _loadRules(box);
    _loadCustomRules(box);
  }

  void _loadSettings(Box box) {
    final map = _toStringMap(box.get(_settingsKey));
    if (map == null) return;
    final rawEnabled = map['enabled'];
    if (rawEnabled is bool) _enabled = rawEnabled;
    final rawExempt = map['exemptFollowed'];
    if (rawExempt is bool) _exemptFollowed = rawExempt;
    final rawOverrides = _toStringMap(map['categoryEnabled']);
    if (rawOverrides != null) {
      _categoryOverrides.clear();
      for (final entry in rawOverrides.entries) {
        if (entry.value is bool) {
          _categoryOverrides[entry.key] = entry.value as bool;
        }
      }
    }
    _blacklist
      ..clear()
      ..addAll(_readIntSet(map['blacklist']));
    _whitelist
      ..clear()
      ..addAll(_readIntSet(map['whitelist']));
    _followedUids
      ..clear()
      ..addAll(_readIntSet(map['followedUids']));
    _subscriptions.clear();
    final rawSubscriptions = map['subscriptions'];
    if (rawSubscriptions is List) {
      final seen = <String>{};
      for (final raw in rawSubscriptions) {
        final subscription = CommunitySubscription.fromJson(raw);
        if (subscription != null && seen.add(subscription.url)) {
          _subscriptions.add(subscription);
        }
      }
    }
  }

  void _loadMeta(Box box) {
    final map = _toStringMap(box.get(_metaKey));
    if (map == null) return;
    final rawCategories = map['categories'];
    if (rawCategories is List) {
      final loaded = <CommunityCategory>[];
      final seen = <String>{};
      for (final raw in rawCategories) {
        final category = CommunityCategory.fromJson(raw);
        if (category != null && seen.add(category.code)) {
          loaded.add(category);
        }
      }
      _setCategories(loaded);
    }
    _definitionsUpdatedAt = _readDateTime(map['definitionsUpdatedAt']);
    _lastRefreshAt = _readDateTime(map['lastRefreshAt']);
  }

  void _loadRules(Box box) {
    _ruleUids.clear();
    for (final category in _categories) {
      final map = _toStringMap(box.get(_ruleKey(category.code)));
      if (map == null) continue;
      final uids = _readIntSet(map['uids']);
      if (uids.isNotEmpty) _ruleUids[category.code] = uids;
    }
  }

  void _loadCustomRules(Box box) {
    _customRuleUids.clear();
    for (final subscription in _subscriptions) {
      final map = _toStringMap(box.get(_customKey(subscription.url)));
      if (map == null) continue;
      final uids = _readIntSet(map['uids']);
      if (uids.isNotEmpty) _customRuleUids[subscription.url] = uids;
    }
  }

  Future<void> _writeSettings() async {
    final box = _store;
    if (box == null) return;
    final sortedBlacklist = _blacklist.toList()..sort();
    final sortedWhitelist = _whitelist.toList()..sort();
    final sortedFollowed = _followedUids.toList()..sort();
    await box.put(_settingsKey, {
      'enabled': _enabled,
      'exemptFollowed': _exemptFollowed,
      'categoryEnabled': _categoryOverrides,
      'blacklist': sortedBlacklist,
      'whitelist': sortedWhitelist,
      'followedUids': sortedFollowed,
      'subscriptions': _subscriptions
          .map((subscription) => subscription.toJson())
          .toList(),
    });
    onSettingsChanged?.call();
  }

  Future<void> _writeMeta() async {
    final box = _store;
    if (box == null) return;
    await box.put(_metaKey, {
      'categories': _categories
          .map((category) => category.toJson())
          .toList(),
      'definitionsUpdatedAt': _definitionsUpdatedAt?.millisecondsSinceEpoch,
      'lastRefreshAt': _lastRefreshAt?.millisecondsSinceEpoch,
    });
  }

  static String _ruleKey(String code) => '$_ruleKeyPrefix$code';

  static String _customKey(String url) => '$_customKeyPrefix$url';
}
