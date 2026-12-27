import 'dart:collection';
import 'dart:io' show File;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:path/path.dart' as path;

class PlDanmakuController {
  PlDanmakuController(
    this._cid,
    this._plPlayerController,
    this._isFileSource,
  ) : _mergeDanmaku = _plPlayerController.mergeDanmaku;

  final bool _mergeDanmaku;
  final bool _isFileSource;
  late final _isLogin = Accounts.main.isLogin;
  final PlPlayerController _plPlayerController;

  late int _cid;
  late final Set<int> _requestedSeg = HashSet();
  final Set<int> _loadedSeg = {};
  late final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();

  void dispose() {
    _dmSegMap.clear();
    _requestedSeg.clear();
    _loadedSeg.clear();
  }

  void reset(int cid) {
    dispose();
    _cid = cid;
  }

  Future<void> queryDanmaku(int segmentIndex) async {
    if (_isFileSource) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex)) {
      return;
    }
    _requestedSeg.add(segmentIndex);
    final cid = _cid;
    final res = await DmGrpc.dmSegMobile(
      cid: _cid,
      segmentIndex: segmentIndex + 1,
    );

    if (_cid != cid) return;
    if (res case Success(:final response)) {
      if (response.state == 1) {
        _plPlayerController.dmState.add(_cid);
      }
      handleDanmaku(response.elems);
      _loadedSeg.add(segmentIndex);
    } else {
      _requestedSeg.remove(segmentIndex);
    }
  }

  void handleDanmaku(List<DanmakuElem> elems) {
    if (elems.isEmpty) return;
    final uniques = HashMap<String, DanmakuElem>();

    final filters = _plPlayerController.filters;
    final shouldFilter = filters.count != 0;
    for (final element in elems) {
      if (_isLogin) {
        element.isSelf = element.midHash == _plPlayerController.midHash;
      }

      if (!element.isSelf) {
        if (_mergeDanmaku) {
          final elem = uniques[element.content];
          if (elem == null) {
            uniques[element.content] = element..count = 1;
          } else {
            elem.count++;
            continue;
          }
        }

        if (shouldFilter && filters.remove(element)) {
          continue;
        }
      }

      final int pos = element.progress ~/ 100; //每0.1秒存储一次
      (_dmSegMap[pos] ??= []).add(element);
    }
  }

  bool isBucketReady(int progress) {
    if (_isFileSource) {
      initFileDmIfNeeded();
      return _fileDmLoaded;
    }
    final segment = DmUtils.calcSegment(progress);
    if (_loadedSeg.contains(segment)) return true;
    if (!_requestedSeg.contains(segment)) queryDanmaku(segment);
    return false;
  }

  List<DanmakuElem>? getCurrentDanmaku(int progress) =>
      _dmSegMap[progress ~/ 100];

  bool _fileDmRequested = false;
  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_fileDmRequested) return;
    _fileDmRequested = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final file = File(
        path.join(
          (_plPlayerController.dataSource as FileSource).dir,
          PathUtils.danmakuName,
        ),
      );
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final elem = DmSegMobileReply.fromBuffer(bytes).elems;
      handleDanmaku(elem);
    } catch (e, s) {
      Utils.reportError(e, s);
    } finally {
      _fileDmLoaded = true;
    }
  }
}
