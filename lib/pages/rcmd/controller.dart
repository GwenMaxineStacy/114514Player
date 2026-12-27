import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/services/screening/screening.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource rcmdSource = Pref.rcmdSource;

  int? lastRefreshAt;
  int _screeningRevision = Screening.revision;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    Screening.changes.addListener(_filterVisible);
    page = 0;
    queryData();
  }

  void _filterVisible() {
    if (loadingState.value case Success(:final response?)) {
      final count = response.length;
      final rulesChanged = _screeningRevision != Screening.revision;
      _screeningRevision = Screening.revision;
      Screening.apply(response, enqueue: rulesChanged);
      if (rulesChanged || count != response.length) {
        lastRefreshAt = null;
        loadingState.refresh();
      }
    }
  }

  @override
  void onClose() {
    Screening.changes.removeListener(_filterVisible);
    super.onClose();
  }

  @override
  Future<LoadingState> customGetData() {
    return switch (rcmdSource) {
      RcmdSource.app => VideoHttp.rcmdVideoListApp(freshIdx: page),
      // 桌面端：与官方 Windows 客户端一致，每次请求 30 条
      RcmdSource.desktop => VideoHttp.rcmdVideoList(
        freshIdx: page,
        ps: 30,
        desktop: true,
      ),
      RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: page, ps: 20),
    };
  }

  @override
  bool handleError(String? errMsg) {
    return enableSaveLastData;
  }

  @override
  void handleListResponse(List dataList) {
    final seen = <String>{};
    Screening.apply(dataList, seen: seen);
    _screeningRevision = Screening.revision;
    if (page == 0) lastRefreshAt = null;
    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          final previous = response.take(200).toList();
          Screening.apply(previous, enqueue: false, seen: seen);
          if (savedRcmdTip && previous.isNotEmpty) {
            lastRefreshAt = dataList.length;
          }
          if (response.length > 200) {
            dataList.addAll(previous.take(50));
          } else {
            dataList.addAll(previous);
          }
        }
      }
    }
  }

  @override
  Future<void> onRefresh() {
    page = 0;
    isEnd = false;
    return queryData();
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
