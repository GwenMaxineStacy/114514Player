import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/pages/tv_setting_editor.dart';
import 'package:PiliPlus/services/screening/community.dart';
import 'package:PiliPlus/services/screening/screening.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

const _providerOptions = <String>['github', 'webdav', 'google', 'onedrive'];

const _defaultPath = '114514Player';

const _sensitiveKeys = <String>{'key', 'token'};

class ScreeningPage extends StatefulWidget {
  const ScreeningPage({
    super.key,
    this.showAppBar = true,
    this.autofocus = true,
  });

  /// Shows the page app bar. Set to false when embedding the page in the TV
  /// settings rail.
  final bool showAppBar;

  /// Requests initial focus on the first setting.
  final bool autofocus;

  @override
  State<ScreeningPage> createState() => _ScreeningPageState();
}

class _ScreeningPageState extends State<ScreeningPage> {
  Map<String, dynamic> _config = const {};
  List<Map<String, dynamic>> _history = const [];
  int _visibleHistory = 50;
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;
  String? _lastError;

  Community get _community => Screening.community;
  late (int, int) _displayedContext;
  (int, int) get _editContext => (Accounts.main.mid, Screening.revision);

  bool _stillCurrent((int, int) original) {
    if (!mounted) return false;
    if (original == _editContext) return true;
    _reload();
    _setStatus(
      trUi('账号或设置已变更，请重新选择', 'Account or settings changed. Select again.'),
      error: true,
    );
    return false;
  }

  @override
  void initState() {
    super.initState();
    _reload();
    Screening.changes.addListener(_onScreeningChanged);
  }

  void _onScreeningChanged() {
    setState(_reload);
  }

  @override
  void dispose() {
    Screening.changes.removeListener(_onScreeningChanged);
    super.dispose();
  }

  void _reload() {
    _displayedContext = _editContext;
    _config = _readStringKeyedMap(Screening.config);
    _history = _readHistory();
    _lastError = Screening.lastError;
  }

  static Map<String, dynamic> _readStringKeyedMap(Object? value) {
    final result = <String, dynamic>{};
    if (value is Map) {
      for (final entry in value.entries) {
        if (entry.key is String) {
          result[entry.key as String] = entry.value;
        }
      }
    }
    return result;
  }

  static List<Map<String, dynamic>> _readHistory() {
    final result = <Map<String, dynamic>>[];
    for (final item in Screening.history) {
      result.add(_readStringKeyedMap(item));
    }
    return result;
  }

  bool _boolConfig(String key, {bool fallback = false}) {
    final value = _config[key];
    return value is bool ? value : fallback;
  }

  String _stringConfig(String key, String fallback) {
    final value = _config[key];
    return value is String ? value : fallback;
  }

  String get _provider {
    final value = _stringConfig('provider', 'github');
    return _providerOptions.contains(value) ? value : 'github';
  }

  String get _path => _stringConfig('path', _defaultPath);

  bool _isAllowed(int uid) => _community.whitelist.contains(uid);

  static String? _displayText(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String _maskSecret(String value) {
    if (value.isEmpty) {
      return trUi('未设置', 'Not set');
    }
    return trUi('已设置（••••••••）', 'Set (••••••••)');
  }

  static String _summaryValue(String value, {String? fallback}) {
    if (value.isEmpty) {
      return fallback ?? trUi('未设置', 'Not set');
    }
    if (value.length <= 120) return value;
    return '${value.substring(0, 117)}...';
  }

  void _setStatus(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusIsError = error;
    });
  }

  String _describeError(Object error) {
    if (error is ArgumentError) {
      final message = error.message;
      if (message is String && message.isNotEmpty) return message;
      return trUi('参数无效', 'Invalid argument');
    }
    if (error is FormatException) {
      return error.message;
    }
    return error.toString();
  }

  Future<void> _run(
    Future<void> Function() action, {
    required String success,
  }) async {
    if (_busy || !_stillCurrent(_displayedContext)) return;
    setState(() {
      _busy = true;
      _status = null;
      _statusIsError = false;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _reload();
        _status = success;
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _reload();
        _status =
            '${trUi('操作失败：', 'Operation failed: ')}${_describeError(error)}';
        _statusIsError = true;
      });
    }
  }

  Future<void> _saveConfig(Map<String, dynamic> changes, String success) {
    return _run(() => Screening.save(changes), success: success);
  }

  Future<String?> _editText({
    required String title,
    required String initialValue,
    bool sensitive = false,
    int maxLines = 1,
    bool requiredValue = false,
  }) {
    var value = initialValue;
    return TvSettingPage.edit<String>(
      context,
      title: title,
      readValue: () => value,
      clearValue: sensitive ? '' : null,
      fields: TextFormField(
        autofocus: true,
        initialValue: initialValue,
        obscureText: sensitive,
        enableSuggestions: !sensitive,
        autocorrect: !sensitive,
        maxLines: sensitive ? 1 : maxLines,
        keyboardType: maxLines > 1
            ? TextInputType.multiline
            : TextInputType.text,
        decoration: InputDecoration(labelText: title),
        onChanged: (text) => value = text,
        validator: (text) {
          final trimmed = (text ?? value).trim();
          if (requiredValue && trimmed.isEmpty) {
            return trUi('内容不能为空', 'This field is required');
          }
          return null;
        },
      ),
    );
  }

  Future<void> _editConfigString(String key, String title) async {
    if (_busy || !_stillCurrent(_displayedContext)) return;
    final original = _editContext;
    final value = await _editText(
      title: title,
      initialValue: _stringConfig(key, key == 'path' ? _defaultPath : ''),
      sensitive: _sensitiveKeys.contains(key),
      maxLines: key == 'prompt' ? 3 : 1,
    );
    if (!_stillCurrent(original) || value == null) return;
    await _saveConfig(
      {key: value.trim()},
      trUi('已保存', 'Saved'),
    );
  }

  Future<void> _editThreshold(String key, String title) async {
    if (_busy || !_stillCurrent(_displayedContext)) return;
    final original = _editContext;
    final value = await TvSettingPage.number<int>(
      context,
      title: title,
      initialValue: '${_config[key]}',
      maxLength: 3,
      parse: (text) {
        final parsed = int.tryParse(text.trim());
        if (parsed == null || parsed < 0 || parsed > 100) return null;
        return parsed;
      },
    );
    if (!_stillCurrent(original) || value == null) return;
    await _saveConfig(
      {key: value},
      trUi('已保存', 'Saved'),
    );
  }

  Future<void> _chooseProvider() async {
    if (_busy || !_stillCurrent(_displayedContext)) return;
    final original = _editContext;
    final value = await TvSettingPage.choose<String>(
      context,
      title: trUi('同步服务', 'Sync provider'),
      current: _provider,
      options: [for (final provider in _providerOptions) (provider, provider)],
    );
    if (!_stillCurrent(original) || value == null || value == _provider) return;
    await _saveConfig(
      {'provider': value},
      trUi('已保存', 'Saved'),
    );
  }

  Future<void> _toggleEnabled(bool value) async {
    await _run(
      () => _community.setEnabled(value),
      success: value
          ? trUi('已开启社区筛查', 'Community screening enabled')
          : trUi('已关闭社区筛查', 'Community screening disabled'),
    );
  }

  Future<void> _toggleCategory(String code, bool value) async {
    await _run(
      () => _community.setCategoryEnabled(code, value),
      success: trUi('已保存', 'Saved'),
    );
  }

  Future<void> _toggleExemptFollowed(bool value) async {
    await _run(
      () => _community.setExemptFollowed(value),
      success: trUi('已保存', 'Saved'),
    );
  }

  Future<void> _refreshCommunity() async {
    await _run(() async {
      await _community.refresh();
      final errors = _community.lastRefreshErrors;
      if (errors.isNotEmpty) {
        throw FormatException(errors.join('；'));
      }
    }, success: trUi('社区规则已刷新', 'Community rules refreshed'));
  }

  Future<void> _addSubscription() async {
    if (_busy) return;
    final original = _displayedContext;
    final url = await _editText(
      title: trUi('订阅地址', 'Subscription URL'),
      initialValue: '',
      requiredValue: true,
    );
    if (!_stillCurrent(original) || url == null) return;
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      _setStatus(
        trUi(
          '订阅地址必须是有效的 http(s) URL',
          'Subscription URL must be a valid http(s) URL',
        ),
        error: true,
      );
      return;
    }
    await _run(
      () => _community.addSubscription(url: trimmed),
      success: trUi('已保存订阅', 'Subscription saved'),
    );
  }

  Future<void> _removeSubscription(String url) async {
    await _run(
      () => _community.removeSubscription(url),
      success: trUi('已移除订阅', 'Subscription removed'),
    );
  }

  Future<void> _toggleSubscription(String url, bool value) async {
    await _run(
      () => _community.setSubscriptionEnabled(url, value),
      success: trUi('已保存', 'Saved'),
    );
  }

  Future<int?> _editUid(String title) {
    return TvSettingPage.number<int>(
      context,
      title: title,
      maxLength: 12,
      parse: (text) {
        final parsed = int.tryParse(text.trim());
        if (parsed == null || parsed < 0) return null;
        return parsed;
      },
    );
  }

  Future<void> _addBlacklist() async {
    if (_busy) return;
    final original = _displayedContext;
    final uid = await _editUid(trUi('添加到黑名单', 'Add to blocklist'));
    if (!_stillCurrent(original) || uid == null) return;
    await _run(
      () => _community.addBlacklist(uid),
      success: trUi('已添加到黑名单', 'Added to blocklist'),
    );
  }

  Future<void> _addWhitelist() async {
    if (_busy) return;
    final original = _displayedContext;
    final uid = await _editUid(trUi('添加到白名单', 'Add to allowlist'));
    if (!_stillCurrent(original) || uid == null) return;
    await _run(
      () => _community.addWhitelist(uid),
      success: trUi('已添加到白名单', 'Added to allowlist'),
    );
  }

  Future<void> _removeBlacklist(int uid) async {
    await _run(
      () => _community.removeBlacklist(uid),
      success: trUi('已从黑名单移除', 'Removed from blocklist'),
    );
  }

  Future<void> _removeWhitelist(int uid) async {
    await _run(
      () => _community.removeWhitelist(uid),
      success: trUi('已从白名单移除', 'Removed from allowlist'),
    );
  }

  Future<void> _allowFromHistory(int uid) async {
    await _run(
      () => _community.addWhitelist(uid),
      success: trUi('已解除对 UID $uid 的筛查', 'Screening cleared for UID $uid'),
    );
  }

  Future<void> _sync() async {
    await _run(
      Screening.sync,
      success: trUi('已双向同步', 'Two-way sync completed'),
    );
  }

  Future<void> _backup() async {
    await _run(
      Screening.backup,
      success: trUi('已创建云端备份', 'Cloud backup created'),
    );
  }

  Future<void> _restoreLatest() async {
    await _run(
      Screening.restore,
      success: trUi('已从最近备份恢复', 'Restored from the latest backup'),
    );
  }

  Future<void> _restoreSnapshot() async {
    if (_busy || !_stillCurrent(_displayedContext)) return;
    final original = _editContext;
    setState(() {
      _busy = true;
      _status = null;
      _statusIsError = false;
    });
    List<String> snapshots;
    try {
      snapshots = List<String>.from(await Screening.snapshots());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status =
            '${trUi('读取快照失败：', 'Failed to read snapshots: ')}${_describeError(error)}';
        _statusIsError = true;
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!_stillCurrent(original)) return;
    if (snapshots.isEmpty) {
      _setStatus(trUi('暂无可用快照', 'No snapshots available'));
      return;
    }
    final selected = await TvSettingPage.choose<String>(
      context,
      title: trUi('选择历史快照', 'Choose a snapshot'),
      current: snapshots.first,
      options: [for (final snapshot in snapshots) (snapshot, snapshot)],
    );
    if (!_stillCurrent(original) || selected == null) return;
    await _run(
      () => Screening.restore(selected),
      success: trUi('已恢复所选快照', 'Selected snapshot restored'),
    );
  }

  Future<void> _toggleConfigBool(String key, bool value) async {
    await _saveConfig({key: value}, trUi('已保存', 'Saved'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: widget.showAppBar
          ? AppBar(title: Text(trUi('筛查设置', 'Screening settings')))
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.showAppBar)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                      child: Text(
                        trUi('筛查设置', 'Screening settings'),
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(),
                    ),
                  if (_status != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _statusIsError
                            ? theme.colorScheme.errorContainer
                            : theme.colorScheme.secondaryContainer,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(8),
                        ),
                      ),
                      child: Text(
                        _status!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: _statusIsError
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  if (_lastError != null && _lastError!.trim().isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(8),
                        ),
                      ),
                      child: Text(
                        '${trUi('上次筛查错误：', 'Last screening error: ')}${_lastError!.trim()}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  _buildCommunitySection(context),
                  _buildAiSection(context),
                  _buildSyncSection(context),
                  _buildSharingNotice(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCommunitySection(BuildContext context) {
    final community = _community;
    final categories = community.categories;
    final subscriptions = community.subscriptions;
    final blacklist = community.blacklist.toList()..sort();
    final whitelist = community.whitelist.toList()..sort();
    return _section(
      context,
      trUi('社区筛查', 'Community screening'),
      [
        _switchTile(
          key: const ValueKey('screening.enabled'),
          title: trUi('启用社区筛查', 'Enable community screening'),
          subtitle: trUi(
            '总开关，关闭后社区分类、订阅和黑名单都不再生效。',
            'Master switch. Turning this off disables categories, subscriptions and the blocklist.',
          ),
          value: community.enabled,
          autofocus: widget.autofocus,
          onChanged: _toggleEnabled,
        ),
        _actionTile(
          key: const ValueKey('screening.community.refresh'),
          title: trUi('刷新社区规则', 'Refresh community rules'),
          subtitle: _refreshSummary(community),
          leading: const Icon(Icons.refresh),
          onTap: _busy ? null : _refreshCommunity,
        ),
        _subHeader(
          context,
          trUi('社区分类', 'Community categories'),
        ),
        if (categories.isEmpty)
          _emptyTile(
            trUi(
              '暂无分类，刷新后加载社区规则。',
              'No categories. Refresh to load community rules.',
            ),
          )
        else
          for (final category in categories)
            _switchTile(
              key: ValueKey('screening.category.${category.code}'),
              title: category.name,
              subtitle: _categorySubtitle(category),
              value: community.isCategoryEnabled(category.code),
              onChanged: (value) => _toggleCategory(category.code, value),
            ),
        _subHeader(
          context,
          trUi('自定义订阅', 'Custom subscriptions'),
        ),
        _actionTile(
          key: const ValueKey('screening.subscription.add'),
          title: trUi('添加订阅', 'Add subscription'),
          subtitle: trUi(
            '订阅文本每行一个 UID，可带 # 注释。',
            'One UID per line; # comments are allowed.',
          ),
          leading: const Icon(Icons.add_link),
          onTap: _busy ? null : _addSubscription,
        ),
        if (subscriptions.isEmpty)
          _emptyTile(
            trUi('暂无自定义订阅。', 'No custom subscriptions.'),
          )
        else
          for (final subscription in subscriptions)
            ListTile(
              key: ValueKey('screening.subscription.${subscription.url}'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(
                subscription.displayName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(
                subscription.name.trim().isEmpty
                    ? subscription.url
                    : '${subscription.url}\n${subscription.enabled ? trUi('已启用', 'Enabled') : trUi('已停用', 'Disabled')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              onTap: _busy
                  ? null
                  : () => _toggleSubscription(
                      subscription.url,
                      !subscription.enabled,
                    ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeFocus(
                    child: IgnorePointer(
                      child: Switch(
                        value: subscription.enabled,
                        onChanged: (value) =>
                            _toggleSubscription(subscription.url, value),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: trUi('移除订阅', 'Remove subscription'),
                    onPressed: _busy
                        ? null
                        : () => _removeSubscription(subscription.url),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
        _subHeader(
          context,
          trUi('关注豁免', 'Followed creators exemption'),
        ),
        _switchTile(
          key: const ValueKey('screening.exemptFollowed'),
          title: trUi('豁免已关注 UP 主', 'Exempt followed creators'),
          subtitle: trUi(
            '开启后不会筛查已关注的 UP 主。',
            'When enabled, followed creators are not screened.',
          ),
          value: community.exemptFollowed,
          onChanged: _toggleExemptFollowed,
        ),
        _subHeader(
          context,
          trUi('名单', 'Lists'),
        ),
        _actionTile(
          key: const ValueKey('screening.blacklist.add'),
          title: trUi(
            '添加黑名单 UID（${blacklist.length}）',
            'Add blocklist UID (${blacklist.length})',
          ),
          subtitle: trUi(
            '黑名单中的 UID 始终会被筛查。',
            'UIDs on the blocklist are always screened.',
          ),
          leading: const Icon(Icons.block),
          onTap: _busy ? null : _addBlacklist,
        ),
        if (blacklist.isEmpty)
          _emptyTile(trUi('黑名单为空。', 'The blocklist is empty.'))
        else
          for (final uid in blacklist)
            _uidTile(
              key: ValueKey('screening.blacklist.$uid'),
              uid: uid,
              onRemove: () => _removeBlacklist(uid),
            ),
        _actionTile(
          key: const ValueKey('screening.whitelist.add'),
          title: trUi(
            '添加白名单 UID（${whitelist.length}）',
            'Add allowlist UID (${whitelist.length})',
          ),
          subtitle: trUi(
            '白名单中的 UID 不会被筛查。',
            'UIDs on the allowlist are never screened.',
          ),
          leading: const Icon(Icons.verified_user_outlined),
          onTap: _busy ? null : _addWhitelist,
        ),
        if (whitelist.isEmpty)
          _emptyTile(trUi('白名单为空。', 'The allowlist is empty.'))
        else
          for (final uid in whitelist)
            _uidTile(
              key: ValueKey('screening.whitelist.$uid'),
              uid: uid,
              onRemove: () => _removeWhitelist(uid),
            ),
        _subHeader(
          context,
          trUi('筛查历史', 'Screening history'),
        ),
        if (_history.isEmpty)
          _emptyTile(trUi('暂无筛查历史。', 'No screening history.'))
        else
          for (
            var index = 0;
            index < _history.length && index < _visibleHistory;
            index++
          )
            _historyTile(context, index, _history[index]),
        if (_history.length > _visibleHistory)
          ListTile(
            title: Text(trUi('查看更多记录', 'Show more ratings')),
            onTap: () => setState(() => _visibleHistory += 50),
          ),
      ],
    );
  }

  String _refreshSummary(Community community) {
    final errors = community.lastRefreshErrors;
    if (errors.isNotEmpty) {
      return trUi(
        '上次刷新有 ${errors.length} 项失败',
        'Last refresh failed for ${errors.length} item(s)',
      );
    }
    final last = community.lastRefreshAt;
    if (last == null) {
      return trUi(
        '尚未刷新，分类与规则来自本地缓存。',
        'Not refreshed yet; categories and rules come from local cache.',
      );
    }
    final local = last.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final timestamp =
        '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
    return trUi('上次刷新：$timestamp', 'Last refreshed: $timestamp');
  }

  String _categorySubtitle(CommunityCategory category) {
    final parts = <String>[];
    if (category.description.isNotEmpty) parts.add(category.description);
    final count = category.uidCount;
    if (count != null) {
      parts.add(trUi('$count 个 UID', '$count UIDs'));
    }
    if (category.recommended) {
      parts.add(trUi('推荐', 'Recommended'));
    }
    return parts.isEmpty ? category.code : parts.join(' · ');
  }

  Widget _uidTile({
    required Key key,
    required int uid,
    required VoidCallback onRemove,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text('UID $uid', style: theme.textTheme.bodyLarge),
      trailing: TextButton(
        onPressed: _busy ? null : onRemove,
        child: Text(trUi('移除', 'Remove')),
      ),
    );
  }

  Widget _historyTile(
    BuildContext context,
    int index,
    Map<String, dynamic> item,
  ) {
    final theme = Theme.of(context);
    final bvid = _displayText(item['bvid']);
    final title =
        _displayText(item['title']) ?? bvid ?? trUi('未知视频', 'Unknown video');
    final uid = _intValue(item['uid']);
    final quality = _displayText(item['quality']);
    final interest = _displayText(item['interest']);
    final reason = _displayText(item['reason']);
    final details = <String>[
      ?bvid,
      if (uid != null) 'UID $uid',
      if (quality != null) trUi('质量 $quality', 'Quality $quality'),
      if (interest != null) trUi('兴趣 $interest', 'Interest $interest'),
      if (reason != null) trUi('原因：$reason', 'Reason: $reason'),
    ];
    final allowed = uid != null && _isAllowed(uid);
    final canAllow = uid != null && uid >= 0 && !allowed && !_busy;
    return ListTile(
      key: ValueKey('screening.history.$index'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium,
      ),
      subtitle: Text(
        details.isEmpty ? trUi('无详细信息', 'No details') : details.join(' · '),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      onTap: canAllow ? () => _allowFromHistory(uid) : null,
      trailing: Text(
        allowed
            ? trUi('已解除', 'Allowed')
            : canAllow
            ? trUi('解除', 'Allow')
            : trUi('不可解除', 'Unavailable'),
        style: theme.textTheme.labelLarge?.copyWith(
          color: allowed
              ? theme.colorScheme.outline
              : canAllow
              ? theme.colorScheme.primary
              : theme.colorScheme.outline,
        ),
      ),
    );
  }

  Widget _buildAiSection(BuildContext context) {
    final aiEnabled = _boolConfig('ai');
    final prompt = _stringConfig('prompt', '');
    final scoreTitle = trUi('筛查阈值', 'Screening threshold');
    final interestTitle = trUi('最低兴趣分', 'Minimum interest score');
    return _section(
      context,
      trUi('AI 筛查', 'AI screening'),
      [
        _switchTile(
          key: const ValueKey('screening.ai'),
          title: trUi('启用 AI 筛查', 'Enable AI screening'),
          subtitle: trUi(
            '使用 OpenAI 兼容接口评估视频质量与兴趣；启用后会把视频统计、封面链接、评论和聚合兴趣画像发送到配置的接口。',
            'Evaluate video quality and interest through an OpenAI-compatible endpoint; when enabled, video statistics, cover links, comments and the aggregated interest profile are sent to the configured endpoint.',
          ),
          value: aiEnabled,
          onChanged: (value) => _toggleConfigBool('ai', value),
        ),
        _switchTile(
          key: const ValueKey('screening.vision'),
          title: trUi('分析视频封面', 'Analyze cover images'),
          subtitle: trUi(
            '需要支持图片输入的模型，适用于新评价。',
            'Requires a vision model. Applies to new ratings.',
          ),
          value: _boolConfig('vision'),
          onChanged: (value) => _toggleConfigBool('vision', value),
        ),
        _valueTile(
          key: const ValueKey('screening.threshold'),
          title: scoreTitle,
          value: '${_config['threshold']}',
          subtitle: trUi(
            '综合分低于此值时隐藏。质量占 65%，兴趣占 35%（0–100，默认 40）。',
            'Hide videos below this score. Quality counts for 65% and interest for 35% (0–100, default 40).',
          ),
          onTap: _busy ? null : () => _editThreshold('threshold', scoreTitle),
        ),
        _valueTile(
          key: const ValueKey('screening.interestThreshold'),
          title: interestTitle,
          value: '${_config['interestThreshold']}',
          subtitle: trUi(
            '兴趣分低于此值时，即使综合分达标也会隐藏（0–100，默认 20，设为 0 关闭）。',
            'Hide videos below this interest score even if the overall score passes (0–100, default 20). Set to 0 to disable.',
          ),
          onTap: _busy ? null : () => _editThreshold('interestThreshold', interestTitle),
        ),
        _valueTile(
          key: const ValueKey('screening.base'),
          title: trUi('接口地址', 'Endpoint base URL'),
          value: _summaryValue(_stringConfig('base', '')),
          subtitle: trUi(
            '修改接口地址会清除已保存的 API 密钥。',
            'Changing the endpoint clears the saved API key.',
          ),
          onTap: _busy
              ? null
              : () => _editConfigString(
                  'base',
                  trUi('接口地址', 'Endpoint base URL'),
                ),
        ),
        _valueTile(
          key: const ValueKey('screening.model'),
          title: trUi('模型名称', 'Model'),
          value: _summaryValue(_stringConfig('model', '')),
          onTap: _busy
              ? null
              : () => _editConfigString('model', trUi('模型名称', 'Model')),
        ),
        _valueTile(
          key: const ValueKey('screening.key'),
          title: trUi('API 密钥', 'API key'),
          value: _maskSecret(_stringConfig('key', '')),
          subtitle: trUi(
            '敏感信息，界面与状态提示中均不显示明文。',
            'Sensitive value; never shown in clear on screen or in status messages.',
          ),
          onTap: _busy
              ? null
              : () => _editConfigString('key', trUi('API 密钥', 'API key')),
        ),
        _valueTile(
          key: const ValueKey('screening.prompt'),
          title: trUi('系统提示词', 'System prompt'),
          value: _summaryValue(prompt),
          onTap: _busy
              ? null
              : () =>
                    _editConfigString('prompt', trUi('系统提示词', 'System prompt')),
        ),
      ],
    );
  }

  Widget _buildSyncSection(BuildContext context) {
    return _section(
      context,
      trUi('同步与云备份', 'Sync and cloud backup'),
      [
        _switchTile(
          key: const ValueKey('screening.autoSync'),
          title: trUi('自动同步', 'Auto sync'),
          subtitle: trUi(
            '开启后在筛查后同步通用偏好与评分；切换服务配置会关闭自动同步。',
            'When enabled, syncs general preferences and ratings after screening; changing provider settings disables auto sync.',
          ),
          value: _boolConfig('autoSync'),
          onChanged: (value) => _toggleConfigBool('autoSync', value),
        ),
        _valueTile(
          key: const ValueKey('screening.provider'),
          title: trUi('同步服务', 'Sync provider'),
          value: _provider,
          subtitle: trUi(
            '支持 GitHub、WebDAV、Google Drive 和 OneDrive；切换服务或地址会清除旧凭据。',
            'Supports GitHub, WebDAV, Google Drive and OneDrive; changing the provider or URL clears old credentials.',
          ),
          onTap: _busy ? null : _chooseProvider,
        ),
        _valueTile(
          key: const ValueKey('screening.repo'),
          title: trUi('GitHub 仓库', 'GitHub repository'),
          value: _summaryValue(
            _stringConfig('repo', ''),
            fallback: trUi(
              '未设置（需为私有仓库 owner/repo）',
              'Not set (private owner/repo required)',
            ),
          ),
          onTap: _busy
              ? null
              : () => _editConfigString(
                  'repo',
                  trUi('GitHub 仓库', 'GitHub repository'),
                ),
        ),
        _valueTile(
          key: const ValueKey('screening.path'),
          title: trUi('远程目录', 'Remote path'),
          value: _summaryValue(_path),
          onTap: _busy
              ? null
              : () => _editConfigString('path', trUi('远程目录', 'Remote path')),
        ),
        _valueTile(
          key: const ValueKey('screening.url'),
          title: trUi('WebDAV 地址', 'WebDAV URL'),
          value: _summaryValue(_stringConfig('url', '')),
          onTap: _busy
              ? null
              : () => _editConfigString('url', trUi('WebDAV 地址', 'WebDAV URL')),
        ),
        _valueTile(
          key: const ValueKey('screening.username'),
          title: trUi('WebDAV 用户名', 'WebDAV username'),
          value: _summaryValue(_stringConfig('username', '')),
          onTap: _busy
              ? null
              : () => _editConfigString(
                  'username',
                  trUi('WebDAV 用户名', 'WebDAV username'),
                ),
        ),
        _valueTile(
          key: const ValueKey('screening.token'),
          title: trUi('访问令牌', 'Access token'),
          value: _maskSecret(_stringConfig('token', '')),
          subtitle: trUi(
            '敏感信息，仅发送到所选同步服务。',
            'Sensitive value sent only to the selected sync provider.',
          ),
          onTap: _busy
              ? null
              : () => _editConfigString('token', trUi('访问令牌', 'Access token')),
        ),
        _actionTile(
          key: const ValueKey('screening.sync'),
          title: trUi('立即双向同步', 'Sync now (two-way)'),
          subtitle: trUi(
            '合并本机与远端通用偏好和筛查评分（双向）。',
            'Merge local and remote general preferences and screening ratings (two-way).',
          ),
          leading: const Icon(Icons.sync),
          onTap: _busy ? null : _sync,
        ),
        _actionTile(
          key: const ValueKey('screening.backup'),
          title: trUi('备份到云端', 'Cloud backup'),
          subtitle: trUi(
            '将通用偏好与筛查评分保存为远端快照。',
            'Save general preferences and screening ratings as a remote snapshot.',
          ),
          leading: const Icon(Icons.backup_outlined),
          onTap: _busy ? null : _backup,
        ),
        _actionTile(
          key: const ValueKey('screening.restore'),
          title: trUi('恢复最近备份', 'Restore latest backup'),
          subtitle: trUi(
            '从云端恢复最近一次快照（仅通用偏好与筛查评分）。',
            'Restore the latest remote snapshot (general preferences and screening ratings only).',
          ),
          leading: const Icon(Icons.restore),
          onTap: _busy ? null : _restoreLatest,
        ),
        _actionTile(
          key: const ValueKey('screening.snapshots'),
          title: trUi('选择历史快照恢复', 'Restore a historical snapshot'),
          subtitle: trUi(
            '读取远端快照列表并选择要恢复的快照（仅通用偏好与筛查评分）。',
            'List remote snapshots and choose one to restore (general preferences and screening ratings only).',
          ),
          leading: const Icon(Icons.history),
          onTap: _busy ? null : _restoreSnapshot,
        ),
      ],
    );
  }

  Widget _buildSharingNotice(BuildContext context) {
    final theme = Theme.of(context);
    final notes = <String>[
      trUi(
        '社区规则：刷新社区分类或自定义订阅时，只向社区服务地址或你填写的订阅地址请求公开规则，不携带账号 Cookie 或授权头；规则和名单保存在本机。',
        'Community rules: refreshing categories or custom subscriptions only requests public rules from the community service or the subscription URL you entered, without account cookies or authorization headers. Rules and lists stay on this device.',
      ),
      trUi(
        'AI 筛查：启用后会把视频标题、标识、统计信息（播放、点赞、投币、收藏、评论等）、封面链接、评论内容、证据摘要和聚合兴趣画像发送到你配置的接口地址与模型；AI 密钥仅发送到该接口。',
        'AI screening: when enabled, video titles, identifiers, statistics (views, likes, coins, favorites, comments, etc.), cover links, comment content, evidence summaries and the aggregated interest profile are sent to the configured endpoint and model. The AI key is sent only to that endpoint.',
      ),
      trUi(
        '同步与云备份：手动同步、自动同步、备份和恢复会读写所选服务（github / webdav / google / onedrive）远端的 screening.json；云端备份与历史快照保存在远端，文档只包含通用偏好、个人提示词、筛查阈值和视频评分。令牌和用户名只发送到所选服务；GitHub 仅允许私有仓库且不跟随重定向；切换服务或地址会清除旧凭据。',
        'Sync and cloud backup: manual sync, auto sync, backup and restore read and write screening.json on the selected provider (github / webdav / google / onedrive). Cloud backups and historical snapshots are stored remotely; the document contains portable preferences, your prompt, the threshold and video ratings. Tokens and usernames are sent only to the selected provider; GitHub requires a private repository and redirects are not followed; changing the provider or URL clears old credentials.',
      ),
      trUi(
        '敏感字段：API 密钥和访问令牌在页面中遮蔽显示，编辑时默认隐藏输入；请勿在公共屏幕上展示或分享这些凭据。',
        'Sensitive fields: API keys and access tokens are masked on the page and hidden while editing. Do not display or share these credentials on a public screen.',
      ),
    ];
    return _section(
      context,
      trUi('外发与隐私说明', 'External sharing and privacy'),
      [
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              '• $note',
              style: theme.textTheme.bodyMedium,
            ),
          ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _subHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _emptyTile(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        ),
      ),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool autofocus = false,
  }) {
    return ListTile(
      key: key,
      autofocus: autofocus,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
      onTap: _busy ? null : () => onChanged(!value),
      trailing: ExcludeFocus(
        child: IgnorePointer(
          child: Switch(
            value: value,
            onChanged: (next) => onChanged(next),
          ),
        ),
      ),
    );
  }

  Widget _valueTile({
    required Key key,
    required String title,
    required String value,
    String? subtitle,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text(title, style: theme.textTheme.titleMedium),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
        ],
      ),
      onTap: onTap,
      trailing: const Icon(Icons.chevron_right),
    );
  }

  Widget _actionTile({
    required Key key,
    required String title,
    String? subtitle,
    Widget? leading,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: leading,
      title: Text(title, style: theme.textTheme.titleMedium),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
      onTap: onTap,
      trailing: onTap == null
          ? null
          : Icon(
              Icons.chevron_right,
              color: theme.colorScheme.onSurfaceVariant,
            ),
    );
  }
}
