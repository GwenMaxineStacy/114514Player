import 'dart:async';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:dio/dio.dart' show CancelToken, Options;
import 'package:get/get.dart' show Get, Inst;
import 'package:material_ui/material_ui.dart';

HistoryItemModel? latestTvVideo(Iterable<HistoryItemModel> items) {
  for (final item in items) {
    final video = item.history;
    final playable = switch (video.business) {
      'archive' => (video.oid ?? 0) > 0,
      'pgc' => (video.epid ?? 0) > 0,
      'cheese' => hasHistoryCourseLink(item),
      _ => false,
    };
    if (playable) return item;
  }
  return null;
}

Duration resumeDelay(Duration elapsed) {
  const interval = Duration(seconds: 1);
  return elapsed < interval ? interval - elapsed : Duration.zero;
}

Future<HistoryData?> _loadHistory(Account account, CancelToken token) async {
  // historyList().dataOrNull loses the distinction between an expired
  // login and a transport failure. Only the latter can reuse the preview.
  final response = await Request().get(
    Api.historyList,
    queryParameters: {'type': 'all', 'ps': 20, 'max': 0, 'view_at': 0},
    options: Options(extra: {'account': account, 'silentHistoryRefresh': true}),
    cancelToken: token,
  );
  final status = response.statusCode;
  if (status == -1 ||
      status == 408 ||
      status == 429 ||
      (status != null && status >= 500)) {
    return null;
  }
  final body = response.data;
  if (body is Map &&
      body['code'] == 0 &&
      body['data'] is Map<String, dynamic>) {
    return HistoryData.fromJson(body['data']);
  }
  return HistoryData();
}

class TvResumeButton extends StatefulWidget {
  const TvResumeButton({
    super.key,
    this.loadHistory = _loadHistory,
    this.openHistory = onPushHistory,
  });

  final Future<HistoryData?> Function(Account, CancelToken) loadHistory;
  final Future<void> Function(HistoryItemModel) openHistory;

  @override
  State<TvResumeButton> createState() => _TvResumeButtonState();
}

class _TvResumeButtonState extends State<TvResumeButton>
    with WidgetsBindingObserver {
  late final StreamSubscription<bool> _login;
  Timer? _timer;
  CancelToken? _session;
  String _message = trUi('正在获取最近观看…', 'Loading watch history…');
  Account? _owner;
  HistoryItemModel? _item;
  final _preview = OverlayPortalController();
  Future<void>? _pending;
  bool _focused = false;
  CancelToken? _opening;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _login = Get.find<AccountService>().isLogin.listen((_) => _restart());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) == true;
    if (_visible == visible) return;
    _visible = visible;
    _restart();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _restart();

  void _focusChanged(bool focused) {
    _focused = focused;
    if (focused) {
      _preview.show();
    } else {
      _preview.hide();
    }
    _restart();
  }

  void _stop() {
    _timer?.cancel();
    _session?.cancel();
    _session = null;
    _opening = null;
    _pending = null;
  }

  void _restart() {
    _stop();
    final account = Accounts.history;
    setState(() {
      _owner = account.isLogin ? account : null;
      _item = null;
      _message = trUi('正在获取最近观看…', 'Loading watch history…');
    });
    if (_owner != null &&
        _focused &&
        _visible &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      final token = _session = CancelToken();
      _request(token);
    }
  }

  bool _isCurrent(CancelToken token) {
    if (token.isCancelled || token != _session) return false;
    if (identical(_owner, Accounts.history)) return true;
    _restart();
    return false;
  }

  void _request(CancelToken token) {
    if (!_isCurrent(token)) return;
    final elapsed = Stopwatch()..start();
    _pending =
        Future<HistoryData?>.sync(() => widget.loadHistory(_owner!, token))
            .catchError((Object error) => null)
            .then<void>((data) {
              if (!_isCurrent(token)) return;
              setState(() {
                if (data != null) _item = latestTvVideo(data.list ?? const []);
                _message = data?.list == null
                    ? trUi('获取失败，正在重试', 'Could not load history. Retrying…')
                    : trUi('暂无可续播的视频', 'No videos to resume');
              });
            })
            .whenComplete(() {
              if (token.isCancelled) return;
              _pending = null;
              _timer = Timer(
                resumeDelay(elapsed.elapsed),
                () => _request(token),
              );
            });
  }

  Future<void> _open() async {
    final session = _session;
    if (session == null || !_isCurrent(session) || _opening == session) return;
    _opening = session;
    try {
      // Progress can change on another device between two polling ticks.
      if (_pending == null && _item != null) {
        _timer?.cancel();
        _request(session);
      }
      await _pending;
      final item = _item;
      if (!_isCurrent(session) || !_focused || item == null) return;
      await widget.openHistory(item);
    } finally {
      if (_opening == session) _opening = null;
    }
  }

  @override
  void dispose() {
    _stop();
    _login.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    if (_owner == null) return const SizedBox.shrink();
    final replay = item?.progress == -1;
    final label = replay ? trUi('重播', 'replay') : trUi('续播', 'resume');
    final progress = replay
        ? trUi('已看完', 'Finished')
        : DurationUtils.formatDuration(item?.progress);
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _preview,
      overlayChildBuilder: (context, info) {
        if (!_visible) return const SizedBox.shrink();
        final anchor = MatrixUtils.transformPoint(
          info.childPaintTransform,
          info.childSize.bottomRight(Offset.zero),
        );
        return Positioned(
          left: anchor.dx + 12,
          bottom: info.overlaySize.height - anchor.dy + 4,
          width: 300,
          child: IgnorePointer(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item == null
                          ? _message
                          : item.title ?? trUi('最近观看', 'Recently watched'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item != null)
                      Text(
                        trUi(
                          '$progress · 按确定键$label',
                          '$progress · Press OK to $label',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      child: TextButton(
        onPressed: _open,
        onFocusChange: _focusChanged,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(replay ? Icons.replay : Icons.play_circle_outline),
            Text(label),
          ],
        ),
      ),
    );
  }
}
