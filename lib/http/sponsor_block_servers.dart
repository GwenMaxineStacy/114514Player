import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:dio/dio.dart';
import 'package:hive_ce/hive.dart';

class SponsorBlockServers {
  static const catalogUrl =
      'https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json';
  static const cacheKey = 'sponsorBlockServers.v1';
  static const bundled = [
    HttpString.sponsorBlockBaseUrl,
    'https://eo.bsb.9612306.xyz',
    'https://bili.vps-hz2-ali.wzjer.com',
    'https://bsb.konfan.cn',
    'https://120-25-171-215.sslip.io',
    'https://bsb.mugendaimewtype.com',
    'https://bsb.958008.xyz',
    'https://bsb.nekoha149.dpdns.org',
    'https://bsbvc.nekoha149.dpdns.org',
    'https://bsb.yqu.moe',
    'https://bsb.9612306.xyz',
    'https://bsb.0doo.dev',
    'https://bsb.wuyuan.dev',
    'https://bsb.zengjt.com',
    'https://bsb.rhinelab.top',
    'https://bsb.nkbe.top',
    'https://bsb.moemc.eu.org',
  ];

  final Dio _dio;
  final Box _cache;
  List<String> _servers = bundled;
  DateTime _refreshAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _refreshing;
  final _retryAfter = <String, DateTime>{};

  SponsorBlockServers(this._dio, this._cache) {
    if (_cache.get(cacheKey) case {'time': int time, 'servers': List urls}) {
      final servers = _validate(urls);
      final now = DateTime.now();
      if (servers.isNotEmpty &&
          time >= 0 &&
          time <= now.millisecondsSinceEpoch) {
        _servers = servers;
        _refreshAt = DateTime.fromMillisecondsSinceEpoch(time)
            .add(const Duration(hours: 24));
      }
    }
  }

  static String? normalize(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static List<String> _validate(Iterable urls) {
    final servers = <String>{};
    for (final value in urls.whereType<String>()) {
      final server = normalize(value);
      if (server == null || !server.startsWith('https://')) continue;
      final host = Uri.parse(server).host;
      if (!host.contains('.') ||
          host.endsWith('.localhost') ||
          host.endsWith('.local') ||
          !RegExp(r'^[a-z0-9.-]+\.[a-z]+$').hasMatch(host)) {
        continue;
      }
      servers.add(server);
    }
    return servers.toList();
  }

  Future<void> refreshIfNeeded() {
    if (_refreshing case final pending?) return pending;
    if (DateTime.now().isBefore(_refreshAt)) return Future.value();
    _refreshAt = DateTime.now().add(const Duration(minutes: 10));
    return _refreshing = _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    try {
      final response = await _dio.get<String>(
        catalogUrl,
        options: Options(responseType: ResponseType.plain),
      );
      if (response.statusCode != 200) return;
      final catalog = jsonDecode(response.data!);
      if (catalog case {'servers': List entries}) {
        final servers = _validate(
          entries.whereType<Map>().map((entry) => entry['url']),
        );
        if (servers.isEmpty) return;
        _servers = servers;
        final now = DateTime.now();
        _refreshAt = now.add(const Duration(hours: 24));
        await _cache.put(cacheKey, {
          'time': now.millisecondsSinceEpoch,
          'servers': servers,
        });
      }
    } catch (_) {
      return;
    }
  }

  Future<LoadingState<T>> read<T>(
    String preferred,
    Future<LoadingState<T>> Function(String server) request,
  ) async {
    final now = DateTime.now();
    unawaited(refreshIfNeeded());
    _retryAfter.removeWhere((_, until) => !now.isBefore(until));
    final candidates = {preferred, ..._servers};
    final ordered = [
      ...candidates.where((url) => !_retryAfter.containsKey(url)),
      ...candidates.where(_retryAfter.containsKey),
    ];
    Error? failure;
    for (final server in ordered.take(3)) {
      final result = await request(server);
      if (result is! Error) {
        _retryAfter.remove(server);
        return result;
      }
      if (result.code == 400) return result;
      _retryAfter[server] = DateTime.now().add(const Duration(minutes: 2));
      failure = result;
    }
    return failure!;
  }
}
