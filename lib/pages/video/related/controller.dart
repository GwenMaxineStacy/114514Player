import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:get/get.dart';

class RelatedController
    extends CommonListController<List<HotVideoItemModel>?, HotVideoItemModel> {
  RelatedController({this.autoQuery = true});
  String bvid = Get.arguments['bvid'];
  final bool autoQuery;
  Future<void>? _request;
  String? _requestedBvid;

  // The sidebar and autoplay can request the same list concurrently.
  @override
  Future<void> queryData([bool isRefresh = true]) {
    final current = _request;
    if (current != null && _requestedBvid == bvid) return current;
    final target = bvid;
    _requestedBvid = target;
    isLoading = true;
    late final Future<void> result;
    result = Future.sync(customGetData)
        .catchError((Object error) => Error(error.toString()))
        .then<void>((state) {
          if (!identical(_request, result)) return;
          isLoading = false;
          _request = null;
          if (!isClosed && bvid == target) loadingState.value = state;
        });
    _request = result;
    loadingState.value = LoadingState<List<HotVideoItemModel>?>.loading();
    return result;
  }

  @override
  void onInit() {
    super.onInit();
    if (autoQuery) {
      queryData();
    }
  }

  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() =>
      VideoHttp.relatedVideoList(bvid: bvid);
}
