import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/http/sponsor_block_servers.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  static final _dio = Dio(
    BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 5),
      sendTimeout: const Duration(seconds: 5),
      validateStatus: (_) => true,
    ),
  );
  static final _servers = SponsorBlockServers(_dio, GStorage.localCache);

  @visibleForTesting
  static set adapter(HttpClientAdapter adapter) =>
      _dio.httpClientAdapter = adapter;

  static Future<LoadingState<T>> _request<T>(
    String endpoint, {
    required T Function(dynamic data) decode,
    bool publicRead = false,
    bool post = false,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? data,
  }) async {
    final preferred = SponsorBlockServers.normalize(Pref.blockServer);
    if (preferred == null)
      return Error(trUi('空降助手服务器地址无效', 'Invalid SponsorBlock server address'));
    // https://github.com/hanydd/BilibiliSponsorBlock/wiki/API#1-%E5%85%AC%E7%94%A8%E5%8F%82%E6%95%B0
    final options = Options(
      method: post ? 'POST' : 'GET',
      headers: kDebugMode
          ? null
          : {
              'origin': Constants.appName,
              'x-ext-version': BuildConfig.versionName,
            },
    );
    Future<LoadingState<T>> send(String server) async {
      final cancel = CancelToken();
      final timer = Timer(
        Duration(seconds: publicRead ? 4 : 10),
        cancel.cancel,
      );
      try {
        final response = await _dio.request(
          '$server/api/$endpoint',
          queryParameters: queryParameters,
          data: data,
          options: options,
          cancelToken: cancel,
        );
        if (response.statusCode != 200) return getErrMsg(response);
        return Success<T>(decode(response.data));
      } on DioException {
        return Error(trUi('空降助手请求失败', 'SponsorBlock request failed'), code: -1);
      } catch (_) {
        return Error(
          trUi('空降助手响应格式错误', 'Invalid SponsorBlock response'),
          code: 200,
        );
      } finally {
        timer.cancel();
      }
    }

    if (publicRead) return _servers.read(preferred, send);
    return send(preferred);
  }

  static Error getErrMsg(Response res) {
    String statusMessage = switch (res.statusCode) {
      200 => trUi('意料之外的响应', 'Unexpected response'),
      400 => trUi('参数错误', 'Invalid parameters'),
      403 => trUi('被自动审核机制拒绝', 'Rejected by automated moderation'),
      404 => trUi('未找到数据', 'No data found'),
      409 => trUi('重复提交', 'Already submitted'),
      429 => trUi('提交太快（触发速率控制）', 'Too many submissions. Try again later.'),
      500 => trUi('服务器无法获取信息', 'Server could not retrieve the data'),
      _ => res.statusMessage ?? res.statusCode.toString(),
    };
    if (res.statusCode != null && res.statusCode != -1) {
      final data = res.data;
      if (res.statusCode == 200 ||
          (data is String && data.isNotEmpty && data.length < 200)) {
        statusMessage = '$statusMessage：$data';
      }
    }
    return Error(statusMessage, code: res.statusCode);
  }

  static List<SegmentItemModel> _segments(dynamic data) {
    final list = data is String ? jsonDecode(data) : data;
    return (list as List).map((item) {
      final model = SegmentItemModel.fromJson(item);
      if (model.segment.length != 2 ||
          model.segment.first < 0 ||
          model.segment.last < model.segment.first) {
        throw const FormatException();
      }
      return model;
    }).toList();
  }

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
  }) => _request(
    SponsorBlockApi.skipSegments,
    publicRead: true,
    queryParameters: {'videoID': bvid, 'cid': cid},
    decode: _segments,
  );

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) {
    assert((type == null) != (category == null));
    return _request<void>(
      SponsorBlockApi.voteOnSponsorTime,
      post: true,
      queryParameters: {
        'UUID': uuid,
        'type': ?type,
        'category': ?category?.name,
        'userID': Pref.blockUserID,
      },
      decode: (_) {},
    );
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) =>
      _request<void>(
        SponsorBlockApi.viewedVideoSponsorTime,
        post: true,
        data: {'UUID': uuid},
        decode: (_) {},
      );

  static Future<LoadingState<void>> uptimeStatus() => _request<void>(
    SponsorBlockApi.uptimeStatus,
    publicRead: true,
    decode: (data) {
      final seconds = num.tryParse(data.toString());
      if (seconds == null || !seconds.isFinite || seconds < 0) {
        throw const FormatException();
      }
    },
  );

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) => _request(
    SponsorBlockApi.userInfo,
    queryParameters: {
      'userID': userId ?? Pref.blockUserID,
      'values': jsonEncode(query),
    },
    decode: (data) => UserInfo.fromJson(data),
  );

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) => _request(
    SponsorBlockApi.skipSegments,
    post: true,
    data: {
      'videoID': bvid,
      'cid': cid.toString(),
      'userID': Pref.blockUserID,
      'userAgent': kDebugMode
          ? Constants.userAgent
          : '${Constants.appName}/${BuildConfig.versionName}',
      'videoDuration': videoDuration,
      'segments': segments
          .map(
            (item) => {
              'segment': [item.segment.first, item.segment.second],
              'category': item.category.name,
              'actionType': item.actionType.name,
            },
          )
          .toList(),
    },
    decode: _segments,
  );

  /// {
  ///   "bvID": string,     // B站视频BVID
  ///   "cid": string,      // 视频CID
  ///   "ytbID": string,    // YouTube视频ID
  ///   "UUID": string,     // 绑定记录的UUID（不是视频中片段的UUID，是绑定记录本身的UUID）
  ///   "votes": int,       // 绑定记录的投票数
  ///   "locked": int,      // 绑定记录是否锁定
  /// }
  /// TODO: show port video info dialog
  static Future<LoadingState<String>> getPortVideo({
    required String bvid,
    required int cid,
  }) => _request<String>(
    SponsorBlockApi.portVideo,
    queryParameters: {
      'videoID': bvid,
      'cid': cid.toString(),
    },
    decode: (data) => data['ytbID'] as String,
  );

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) => _request<String>(
    SponsorBlockApi.portVideo,
    post: true,
    data: {
      'bvID': bvid,
      'cid': cid.toString(),
      'ytbID': ytbId,
      'userID': Pref.blockUserID,
      'biliDuration': videoDuration,
    },
    decode: (data) => data['UUID'] as String,
  );
}
