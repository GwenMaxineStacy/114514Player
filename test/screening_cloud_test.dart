import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/services/screening/cloud.dart';
import 'package:PiliPlus/services/screening/sync.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Adapter adapter) => Dio()..httpClientAdapter = adapter;

ResponseBody _json(
  Object body, [
  int status = 200,
  Map<String, List<String>> headers = const {},
]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...headers,
  },
);

ResponseBody _text(
  String body, [
  int status = 200,
  Map<String, List<String>> headers = const {},
]) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    ...headers,
  },
);

ResponseBody _empty([int status = 204]) => ResponseBody.fromString('', status);

String? _header(RequestOptions request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      final value = entry.value;
      return value?.toString();
    }
  }
  return null;
}

Map<String, dynamic> _bodyJson(RequestOptions request) {
  final data = request.data;
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data is String) {
    final decoded = jsonDecode(data);
    return Map<String, dynamic>.from(decoded as Map);
  }
  if (data is List<int>) {
    final decoded = jsonDecode(utf8.decode(data));
    return Map<String, dynamic>.from(decoded as Map);
  }
  throw StateError('Unsupported request body: ${data.runtimeType}');
}

String _bodyText(RequestOptions request) {
  final data = request.data;
  if (data is String) return data;
  if (data is List<int>) return utf8.decode(data);
  throw StateError('Unsupported request body: ${data.runtimeType}');
}

Map<String, dynamic> _doc(int value) => {
  'value': value,
  'nested': {
    'ok': true,
  },
};

String _encodedDoc(int value) =>
    base64Encode(utf8.encode(jsonEncode(_doc(value))));

String _gitBlobSha(List<int> bytes) {
  final header = utf8.encode('blob ${bytes.length}\u0000');
  return sha1.convert([...header, ...bytes]).toString();
}

bool _samePath(RequestOptions request, String path) => request.uri.path == path;

bool _isRepoRequest(RequestOptions request) =>
    request.method == 'GET' && _samePath(request, '/repos/owner/repo');

// Opt-in integration transport. gh keeps credentials outside the test process.
// Only the synthetic fixture below can use this disposable directory.
const _privateRepo = String.fromEnvironment('test.syncRepo');
const _githubCli = String.fromEnvironment('test.gh', defaultValue: 'gh');

Future<ResponseBody> _githubRequest(
  RequestOptions request, [
  Map<String, dynamic>? body,
]) async {
  final path = request.uri.path;
  final result = await Process.run(_githubCli, [
    'api',
    '--hostname', 'github.com',
    '--include',
    for (final name in ['accept', 'x-github-api-version'])
      if (_header(request, name) case final String value)
        ...['-H', '$name: $value'],
    path.substring(1),
    if (body != null) ...[
      '--method', 'PUT',
      for (final entry in body.entries) ...['-f', '${entry.key}=${entry.value}'],
    ],
  ], stdoutEncoding: utf8, stderrEncoding: null).onError<ProcessException>(
    (error, stack) => throw DioException.connectionError(
      requestOptions: request,
      reason: 'GitHub CLI launch error ${error.errorCode}',
    ),
  );
  return _githubResponse(request, result.stdout as String, result.exitCode);
}

ResponseBody _githubResponse(RequestOptions request, String response, int exitCode) {
  final status = RegExp(r'^HTTP/\S+ (\d{3})\b').firstMatch(response);
  final separator = RegExp(r'\r?\n\r?\n').firstMatch(response);
  if (status == null || separator == null) {
    throw DioException.connectionError(
      requestOptions: request,
      reason: 'Missing GitHub HTTP response (exit $exitCode)',
    );
  }
  final code = int.parse(status[1]!);
  final headers = <String, List<String>>{};
  final head = response.substring(0, separator.start);
  for (final line in const LineSplitter().convert(head)) {
    final colon = line.indexOf(':');
    if (colon <= 0 || line.startsWith('HTTP/')) continue;
    final name = line.substring(0, colon).toLowerCase();
    (headers[name] ??= []).add(line.substring(colon + 1).trim());
  }
  stdout.writeln('GitHub ${request.method} $code');
  return ResponseBody.fromString(
    response.substring(separator.end),
    code,
    headers: headers,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('GitHub CLI keeps conflict status, headers and raw data', () async {
    final request = RequestOptions(path: '/fixture');
    const body = 'first\r\nsecond';
    final response = _githubResponse(
      request,
      'HTTP/2.0 409 Conflict\r\nETag: "old"\r\n\r\n$body',
      1,
    );
    expect(response.statusCode, 409);
    expect(response.headers['etag'], ['"old"']);
    expect(await utf8.decoder.bind(response.stream).join(), body);
    expect(() => _githubResponse(request, '', 1), throwsA(isA<DioException>()));
  });

  test('GitHub restore and stale writes converge across device stores', () async {
    final directory = await Directory.systemTemp.createTemp('cloud_devices_');
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('settings');
    GStorage.localCache = await Hive.openBox('cache');
    // GStorage owns final boxes. Swap their contents between device runs.
    final cache = GStorage.localCache;
    final settings = GStorage.setting;
    const key = '${ScreenSync.ratingsKeyPrefix}42';
    const configKey = 'screening.config.42';
    Map<String, dynamic> score(String id, int time) => {
      'bvid': id,
      'title': id,
      'uid': 7,
      'quality': 70,
      'interest': 80,
      'reason': 'fixture',
      'profileHash': 'test',
      'updated': time,
    };

    Map<String, dynamic>? document;
    var writes = 0;
    var conflicts = 0;
    var offline = false;
    const live = _privateRepo != '';
    final path = live ? 'acceptance/${DateTime.now().microsecondsSinceEpoch}' : 'test';
    const repo = live ? _privateRepo : 'owner/repo';
    const root = '/repos/$repo';
    final file = '$root/contents/$path/screening.json';
    if (live) {
      expect(repo, matches(RegExp(r'^[a-zA-Z0-9-]+/[a-zA-Z0-9._-]+$')));
    }
    var privateVerified = false;
    var needsFreshRead = false;
    final adapter = _Adapter((request) {
      if (offline) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      }
      if (request.uri.path == root) {
        expect(request.method, 'GET');
        privateVerified = true;
        return live ? _githubRequest(request) : _json({'private': true});
      }
      expect(privateVerified, isTrue);
      privateVerified = false;
      expect(request.uri.path, file);
      final bytes = utf8.encode(jsonEncode(document));
      final revision = document == null ? null : _gitBlobSha(bytes);
      if (request.method == 'GET') {
        needsFreshRead = false;
        if (live) return _githubRequest(request);
        if (document == null) return _empty(404);
        return _json({'sha': revision, 'content': base64Encode(bytes)});
      }
      expect(request.method, 'PUT');
      expect(needsFreshRead, isFalse, reason: 'Retry requires a fresh GET');
      final body = _bodyJson(request);
      expect(body['sha'], revision);
      final payload = utf8.decode(base64Decode(body['content'] as String));
      expect(payload, isNot(contains('local-secret')));
      if (writes == 0) expect(body.containsKey('sha'), isFalse);
      if (writes == 1 && conflicts == 0) {
        // Another client committed after the read. Retrying the stale body
        // would lose its new video and the newer score for the same BV.
        final ratings = document!['ratings'] as Map;
        ratings['BV1'] = score('BV1', 3);
        ratings['BV3'] = score('BV3', 1);
        conflicts++;
        needsFreshRead = true;
        if (live) {
          return _githubRequest(request, {
            ...body,
            'content': base64Encode(utf8.encode(jsonEncode(document))),
          }).then((response) async {
            expect(response.statusCode, 200);
            final stale = await _githubRequest(request, body);
            expect(stale.statusCode, 409);
            return stale;
          });
        }
        return _empty(409);
      }
      document = jsonDecode(payload) as Map<String, dynamic>;
      writes++;
      if (live) return _githubRequest(request, body);
      return _json({});
    });
    final client = _dio(adapter);
    addTearDown(() => client.close(force: true));
    Future<void> run(String device, String mode) => ScreenSync.run({
      'provider': 'github',
      'repo': repo,
      'path': path,
      'token': 'local-secret-token',
      'deviceId': device,
      'dio': client,
    }, '42', mode);

    await cache.put(key, {'BV1': score('BV1', 1)});
    await cache.put(configKey, {'threshold': 45, 'key': 'local-secret-a'});
    await run('a', 'backup');
    final savedCache = cache.toMap();
    final savedSettings = settings.toMap();
    await cache.clear();
    await settings.clear();
    await cache.put(configKey, {'key': 'local-secret-b'});
    await run('b', 'restore');
    expect(cache.get(configKey)['threshold'], 45);
    expect(cache.get(configKey)['key'], 'local-secret-b');
    expect(cache.get(key)['BV1']['updated'], 1);
    await cache.put(key, {'BV1': score('BV1', 2), 'BV2': score('BV2', 2)});
    offline = true;
    await expectLater(run('b', 'sync'), throwsA(isA<CloudException>()));
    expect(cache.get(key)['BV1']['updated'], 2);
    offline = false;
    await run('b', 'sync');
    expect(conflicts, 1);
    expect(cache.get(key)['BV1']['updated'], 3);
    final merged = cache.get(key) as Map;
    expect(merged.keys, unorderedEquals(['BV1', 'BV2', 'BV3']));
    await cache.clear();
    await settings.clear();
    await cache.putAll(savedCache);
    await settings.putAll(savedSettings);
    await run('a', 'sync');
    expect(cache.get(key), merged);
    expect(cache.get(configKey)['key'], 'local-secret-a');
    await run('a', 'sync');
    expect(writes, 2);
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('configuration', () {
    test('rejects unsupported providers and invalid configuration', () {
      expect(
        () => Cloud({'provider': 's3'}),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => Cloud({'provider': 'github', 'repo': 'owner', 'token': 't'}),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => Cloud({'provider': 'github', 'repo': 'owner/repo'}),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => Cloud({
          'provider': 'webdav',
          'url': 'ftp://example.test',
          'token': 't',
        }),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => Cloud({
          'provider': 'github',
          'repo': 'owner/repo',
          'path': '../escape',
          'token': 't',
        }),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('GitHub Contents API', () {
    test(
      'reads a private repository document and writes with its sha',
      () async {
        final adapter = _Adapter((request) {
          if (_isRepoRequest(request)) return _json({'private': true});
          if (request.method == 'GET' &&
              _samePath(
                request,
                '/repos/owner/repo/contents/backups/2026/screening.json',
              )) {
            return _json(
              {
                'type': 'file',
                'encoding': 'base64',
                'sha': _gitBlobSha(base64Decode(_encodedDoc(1))),
                'content': '${_encodedDoc(1)}\n',
              },
              200,
              {
                'etag': ['"contents-etag"'],
              },
            );
          }
          if (request.method == 'PUT' &&
              _samePath(
                request,
                '/repos/owner/repo/contents/backups/2026/screening.json',
              )) {
            return _json({
              'content': {'sha': 'sha-two'},
            });
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.uri}',
          );
        });
        final cloud = Cloud({
          'provider': 'github',
          'repo': 'owner/repo',
          'path': '/backups/2026/',
          'token': 'github-token',
        }, dio: _dio(adapter));

        expect(await cloud.read(), _doc(1));
        expect(adapter.requests, hasLength(2));
        final contentsRequest = adapter.requests[1];
        expect(contentsRequest.method, 'GET');
        expect(
          contentsRequest.uri.toString(),
          'https://api.github.com/repos/owner/repo/contents/backups/2026/screening.json',
        );
        expect(contentsRequest.followRedirects, isFalse);
        expect(
          _header(contentsRequest, 'authorization'),
          'Bearer github-token',
        );
        expect(
          _header(contentsRequest, 'accept'),
          'application/vnd.github+json',
        );
        expect(_header(contentsRequest, 'x-github-api-version'), '2022-11-28');

        await cloud.write(_doc(2));
        expect(adapter.requests, hasLength(4));
        expect(adapter.requests[2].method, 'GET');
        expect(adapter.requests[3].method, 'PUT');
        final body = _bodyJson(adapter.requests[3]);
        expect(body['sha'], _gitBlobSha(base64Decode(_encodedDoc(1))));
        expect(body['message'], isNotEmpty);
        expect(
          utf8.decode(base64Decode(body['content'] as String)),
          jsonEncode(_doc(2)),
        );

        // A write consumes the read snapshot.
        await expectLater(cloud.write(_doc(3)), throwsStateError);
        expect(adapter.requests, hasLength(4));
      },
    );

    test(
      'returns null for a missing document and creates without sha',
      () async {
        final adapter = _Adapter((request) {
          if (_isRepoRequest(request)) return _json({'private': true});
          if (request.method == 'GET') return _text('', 404);
          if (request.method == 'PUT') {
            return _json({
              'content': {'sha': 'new'},
            });
          }
          throw StateError('Unexpected request: ${request.method}');
        });
        final cloud = Cloud({
          'provider': 'github',
          'repo': 'owner/repo',
          'token': 'github-token',
        }, dio: _dio(adapter));

        expect(await cloud.read(), isNull);
        await cloud.write({'created': true});

        final put = adapter.requests.last;
        expect(put.method, 'PUT');
        expect(_bodyJson(put).containsKey('sha'), isFalse);
        expect(
          utf8.decode(base64Decode(_bodyJson(put)['content'] as String)),
          jsonEncode({'created': true}),
        );
      },
    );

    test('blocks upload if the repository became public after read', () async {
      var private = true;
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': private});
        return _empty(404);
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), isNull);
      private = false;
      await expectLater(cloud.write(_doc(2)), throwsA(isA<CloudException>()));
      expect(adapter.requests.where(_isRepoRequest), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      await expectLater(cloud.write(_doc(2)), throwsStateError);
    });

    test('rejects public repositories before touching contents', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': false});
        throw StateError('Contents must not be requested');
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
      expect(adapter.requests, hasLength(1));
    });

    test('rejects redirects without following them', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) {
          return _text(
            '',
            302,
            {
              'location': ['https://evil.example.test/steal'],
            },
          );
        }
        throw StateError('Redirect must not be followed');
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(
        cloud.read(),
        throwsA(
          isA<CloudException>().having(
            (error) => error.statusCode,
            'statusCode',
            302,
          ),
        ),
      );
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.followRedirects, isFalse);
    });

    test('rejects a contents redirect after the private check', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': true});
        return _text(
          '',
          307,
          {
            'location': ['https://evil.example.test/steal'],
          },
        );
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(
        cloud.read(),
        throwsA(
          isA<CloudException>().having(
            (error) => error.statusCode,
            'statusCode',
            307,
          ),
        ),
      );
      expect(adapter.requests, hasLength(2));
    });

    test('only a missing SHA on concurrent create is a 422 conflict', () async {
      for (final conflict in [false, true]) {
        final adapter = _Adapter((request) {
          if (_isRepoRequest(request)) return _json({'private': true});
          if (request.method == 'GET') return _empty(404);
          return _json({
            'message': conflict ? '"sha" was not supplied' : 'Invalid path',
          }, 422);
        });
        final cloud = Cloud({
          'provider': 'github',
          'repo': 'owner/repo',
          'token': 'test',
        }, dio: _dio(adapter));
        expect(await cloud.read(), isNull);
        await expectLater(
          cloud.write(_doc(2)),
          throwsA(isA<CloudException>()
              .having((e) => e.statusCode, 'status', 422)
              .having((e) => e is CloudConflictException, 'conflict', conflict)),
        );
      }
    });

    test('raises a conflict instead of retrying with a newer sha', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': true});
        if (request.method == 'GET') {
          return _json({
            'type': 'file',
            'encoding': 'base64',
            'sha': _gitBlobSha(base64Decode(_encodedDoc(1))),
            'content': _encodedDoc(1),
          });
        }
        if (request.method == 'PUT') {
          return _json({'message': 'sha does not match'}, 409);
        }
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await cloud.read();
      await expectLater(
        cloud.write(_doc(2)),
        throwsA(isA<CloudConflictException>()),
      );
      final puts = adapter.requests.where((request) => request.method == 'PUT');
      expect(puts, hasLength(1));
      expect(_bodyJson(puts.single)['sha'], _gitBlobSha(base64Decode(_encodedDoc(1))));
      await expectLater(cloud.write(_doc(3)), throwsStateError);
    });

    test('requires a successful read before writing', () async {
      final adapter = _Adapter((request) {
        throw StateError('No request expected');
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.write({'value': 1}), throwsStateError);
      expect(adapter.requests, isEmpty);
    });

    test('a mismatched inline blob cannot authorize a write', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': true});
        return _json({
          'type': 'file',
          'sha': _gitBlobSha(base64Decode(_encodedDoc(2))),
          'content': _encodedDoc(1),
        });
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));
      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
      await expectLater(cloud.write(_doc(3)), throwsStateError);
    });

    test('rejects malformed contents without a sha', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': true});
        return _json({
          'type': 'file',
          'encoding': 'base64',
          'content': _encodedDoc(1),
        });
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
    });

    test(
      'reads documents over 1MB through the raw endpoint and verifies the git blob sha',
      () async {
        final rawBytes = utf8.encode(jsonEncode(_doc(1)));
        final sha = _gitBlobSha(rawBytes);
        final adapter = _Adapter((request) {
          if (_isRepoRequest(request)) return _json({'private': true});
          if (request.method == 'GET' &&
              _samePath(
                request,
                '/repos/owner/repo/contents/screening.json',
              )) {
            if (_header(request, 'accept') ==
                'application/vnd.github.raw+json') {
              return ResponseBody.fromBytes(
                rawBytes,
                200,
                headers: {
                  Headers.contentTypeHeader: ['application/json'],
                },
              );
            }
            return _json({
              'type': 'file',
              'encoding': 'none',
              'size': 1000001,
              'sha': sha,
              'content': '',
            });
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.uri}',
          );
        });
        final cloud = Cloud({
          'provider': 'github',
          'repo': 'owner/repo',
          'token': 'github-token',
        }, dio: _dio(adapter));

        expect(await cloud.read(), _doc(1));
        expect(adapter.requests, hasLength(3));
        final raw = adapter.requests.last;
        expect(raw.method, 'GET');
        expect(
          _header(raw, 'accept'),
          'application/vnd.github.raw+json',
        );
        expect(raw.followRedirects, isFalse);
      },
    );

    test('rejects a raw document whose git blob sha does not match', () async {
      final adapter = _Adapter((request) {
        if (_isRepoRequest(request)) return _json({'private': true});
        if (request.method == 'GET' &&
            _samePath(
              request,
              '/repos/owner/repo/contents/screening.json',
            )) {
          if (_header(request, 'accept') ==
              'application/vnd.github.raw+json') {
            return _text(jsonEncode(_doc(2)));
          }
          return _json({
            'type': 'file',
            'encoding': 'none',
            'size': 1000001,
            'sha': _gitBlobSha(utf8.encode(jsonEncode(_doc(1)))),
            'content': '',
          });
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'github',
        'repo': 'owner/repo',
        'token': 'github-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
      await expectLater(cloud.write(_doc(3)), throwsStateError);
      expect(
        adapter.requests.where((request) => request.method == 'PUT'),
        isEmpty,
      );
    });
  });

  group('WebDAV', () {
    test('reads JSON and writes with the ETag returned by the read', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') {
          return _text(
            jsonEncode(_doc(1)),
            200,
            {
              'etag': ['"dav-v1"'],
              'last-modified': ['Wed, 17 Dec 2026 12:00:00 GMT'],
            },
          );
        }
        if (request.method == 'PUT') return _empty(204);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/remote.php/dav/files/alice/',
        'path': '/backups/',
        'username': 'alice',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      final get = adapter.requests.single;
      expect(
        get.uri.toString(),
        'https://dav.example.test/remote.php/dav/files/alice/backups/screening.json',
      );
      expect(
        _header(get, 'authorization'),
        'Basic ${base64Encode(utf8.encode('alice:dav-token'))}',
      );
      expect(get.followRedirects, isFalse);

      await cloud.write(_doc(2));
      final put = adapter.requests.last;
      expect(put.method, 'PUT');
      expect(_header(put, 'if-match'), '"dav-v1"');
      expect(_header(put, 'content-type'), contains('application/json'));
      expect(_bodyJson(put), _doc(2));
      await expectLater(cloud.write(_doc(3)), throwsStateError);
    });

    test('uses bearer auth when no username is supplied', () async {
      final adapter = _Adapter((request) {
        return _text(jsonEncode(_doc(1)));
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'token': 'bearer-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      expect(
        _header(adapter.requests.single, 'authorization'),
        'Bearer bearer-token',
      );
    });

    test('creates a missing document with If-None-Match', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') return _text('', 404);
        if (request.method == 'PUT') return _empty(201);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'path': 'nested/path',
        'username': 'alice',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), isNull);
      await cloud.write(_doc(1));
      final put = adapter.requests.last;
      expect(_header(put, 'if-none-match'), '*');
      expect(
        put.uri.toString(),
        'https://dav.example.test/files/nested/path/screening.json',
      );
    });

    test('creates missing collections after a 409 and then retries', () async {
      var puts = 0;
      final adapter = _Adapter((request) {
        if (request.method == 'GET') return _text('', 404);
        if (request.method == 'PUT') {
          puts++;
          return puts == 1 ? _empty(409) : _empty(201);
        }
        if (request.method == 'MKCOL') return _empty(201);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'path': 'backups/2026',
        'username': 'alice',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      await cloud.read();
      await cloud.write(_doc(1));
      expect(puts, 2);
      final collections = adapter.requests
          .where((request) => request.method == 'MKCOL')
          .map((request) => request.uri.path)
          .toList();
      expect(collections, [
        '/files/backups',
        '/files/backups/2026',
      ]);
    });

    test('raises a conflict for a failed If-Match', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') {
          return _text(jsonEncode(_doc(1)), 200, {
            'etag': ['"dav-v1"'],
          });
        }
        if (request.method == 'PUT') return _empty(412);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      await cloud.read();
      await expectLater(
        cloud.write(_doc(2)),
        throwsA(isA<CloudConflictException>()),
      );
    });

    test(
      'refuses to overwrite without ETag or Last-Modified',
      () async {
        final adapter = _Adapter((request) {
          if (request.method == 'GET') return _text(jsonEncode(_doc(1)));
          throw StateError('PUT must not be sent without a validator');
        });
        final cloud = Cloud({
          'provider': 'webdav',
          'url': 'https://dav.example.test/files',
          'token': 'dav-token',
        }, dio: _dio(adapter));

        expect(await cloud.read(), _doc(1));
        await expectLater(
          cloud.write(_doc(2)),
          throwsA(isA<CloudConflictException>()),
        );
        expect(
          adapter.requests.where((request) => request.method == 'PUT'),
          isEmpty,
        );
      },
    );

    test('falls back to If-Unmodified-Since when ETag is absent', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') {
          return _text(jsonEncode(_doc(1)), 200, {
            'last-modified': ['Wed, 17 Dec 2026 12:00:00 GMT'],
          });
        }
        if (request.method == 'PUT') return _empty(204);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      await cloud.write(_doc(2));
      final put = adapter.requests.last;
      expect(
        _header(put, 'if-unmodified-since'),
        'Wed, 17 Dec 2026 12:00:00 GMT',
      );
      expect(_header(put, 'if-match'), isNull);
    });

    test('rejects WebDAV redirects', () async {
      final adapter = _Adapter((request) {
        return _text('', 302, {
          'location': ['https://evil.example.test'],
        });
      });
      final cloud = Cloud({
        'provider': 'webdav',
        'url': 'https://dav.example.test/files',
        'token': 'dav-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
      expect(adapter.requests, hasLength(1));
    });
  });

  group('Google Drive', () {
    test('finds the folder path, reads the file and updates it', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' && _samePath(request, '/drive/v3/files')) {
          final query = request.uri.queryParameters['q'] ?? '';
          if (query.contains("name = 'PiliPlus'")) {
            return _json({
              'files': [
                {'id': 'folder-one', 'name': 'PiliPlus'},
              ],
            });
          }
          if (query.contains("name = 'Screening'")) {
            return _json({
              'files': [
                {'id': 'folder-two', 'name': 'Screening'},
              ],
            });
          }
          if (query.contains("name = 'screening.json'")) {
            return _json({
              'files': [
                {
                  'id': 'file-one',
                  'name': 'screening.json',
                  'version': '7',
                  'modifiedTime': '2026-12-17T12:00:00Z',
                  'md5Checksum': 'md5-one',
                },
              ],
            });
          }
        }
        if (request.method == 'GET' &&
            _samePath(request, '/drive/v3/files/file-one') &&
            request.uri.queryParameters['alt'] == 'media') {
          return _text(jsonEncode(_doc(1)));
        }
        if (request.method == 'GET' &&
            _samePath(request, '/drive/v3/files/file-one')) {
          return _json({
            'id': 'file-one',
            'name': 'screening.json',
            'version': '7',
            'modifiedTime': '2026-12-17T12:00:00Z',
            'md5Checksum': 'md5-one',
          });
        }
        if (request.method == 'PATCH' &&
            _samePath(request, '/upload/drive/v3/files/file-one')) {
          return _json({
            'id': 'file-one',
            'version': '8',
          });
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'google',
        'path': 'PiliPlus/Screening',
        'token': 'google-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      expect(
        _header(adapter.requests.first, 'authorization'),
        'Bearer google-token',
      );
      expect(adapter.requests.first.followRedirects, isFalse);

      final requestsBeforeWrite = adapter.requests.length;
      await cloud.write(_doc(2));
      final newRequests = adapter.requests.sublist(requestsBeforeWrite);
      expect(newRequests, hasLength(2));
      expect(newRequests[0].method, 'GET');
      expect(newRequests[0].uri.path, '/drive/v3/files/file-one');
      expect(newRequests[0].uri.queryParameters['fields'], contains('version'));
      expect(newRequests[1].method, 'PATCH');
      expect(
        newRequests[1].uri.path,
        '/upload/drive/v3/files/file-one',
      );
      expect(_bodyJson(newRequests[1]), _doc(2));
      await expectLater(cloud.write(_doc(3)), throwsStateError);
    });

    test(
      'raises a conflict when the file version changed after read',
      () async {
        final adapter = _Adapter((request) {
          if (request.method == 'GET' &&
              _samePath(request, '/drive/v3/files')) {
            final query = request.uri.queryParameters['q'] ?? '';
            if (query.contains("name = 'folder'")) {
              return _json({
                'files': [
                  {'id': 'folder-one', 'name': 'folder'},
                ],
              });
            }
            return _json({
              'files': [
                {
                  'id': 'file-one',
                  'name': 'screening.json',
                  'version': '7',
                  'modifiedTime': '2026-12-17T12:00:00Z',
                },
              ],
            });
          }
          if (request.method == 'GET' &&
              request.uri.path == '/drive/v3/files/file-one') {
            if (request.uri.queryParameters['alt'] == 'media') {
              return _text(jsonEncode(_doc(1)));
            }
            return _json({
              'id': 'file-one',
              'version': '8',
              'modifiedTime': '2026-12-17T12:01:00Z',
            });
          }
          if (request.method == 'PATCH') {
            throw StateError('Must not write after a conflict');
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.uri}',
          );
        });
        final cloud = Cloud({
          'provider': 'google',
          'path': 'folder',
          'token': 'google-token',
        }, dio: _dio(adapter));

        await cloud.read();
        await expectLater(
          cloud.write(_doc(2)),
          throwsA(isA<CloudConflictException>()),
        );
        expect(
          adapter.requests.where((request) => request.method == 'PATCH'),
          isEmpty,
        );
        await expectLater(cloud.write(_doc(3)), throwsStateError);
      },
    );

    test('creates missing folders and a missing document', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' && _samePath(request, '/drive/v3/files')) {
          final query = request.uri.queryParameters['q'] ?? '';
          if (query.contains("name = 'PiliPlus'")) {
            return _json({'files': const []});
          }
          if (query.contains("name = 'Screening'")) {
            return _json({'files': const []});
          }
          if (query.contains("name = 'screening.json'")) {
            return _json({'files': const []});
          }
        }
        if (request.method == 'POST' && _samePath(request, '/drive/v3/files')) {
          final body = _bodyJson(request);
          return _json({
            'id': body['name'] == 'PiliPlus'
                ? 'new-folder-one'
                : 'new-folder-two',
          });
        }
        if (request.method == 'POST' &&
            _samePath(request, '/upload/drive/v3/files')) {
          final body = _bodyText(request);
          expect(body, contains('"name":"screening.json"'));
          expect(body, contains('"parents":["new-folder-two"]'));
          expect(
            body,
            contains(utf8.decode(utf8.encode(jsonEncode(_doc(1))))),
          );
          return _json({'id': 'new-file'});
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'google',
        'path': 'PiliPlus/Screening',
        'token': 'google-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), isNull);
      await cloud.write(_doc(1));

      final upload = adapter.requests.singleWhere(
        (request) => request.uri.path == '/upload/drive/v3/files',
      );
      expect(
        _header(upload, 'content-type'),
        startsWith('multipart/related; boundary='),
      );
    });

    test('refuses to write an existing file without revision metadata', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' &&
            _samePath(request, '/drive/v3/files')) {
          final query = request.uri.queryParameters['q'] ?? '';
          if (query.contains("name = 'folder'")) {
            return _json({
              'files': [
                {'id': 'folder-one', 'name': 'folder'},
              ],
            });
          }
          return _json({
            'files': [
              {'id': 'file-one', 'name': 'screening.json'},
            ],
          });
        }
        if (request.method == 'GET' &&
            request.uri.path == '/drive/v3/files/file-one' &&
            request.uri.queryParameters['alt'] == 'media') {
          return _text(jsonEncode(_doc(1)));
        }
        if (request.method == 'PATCH') {
          throw StateError('PATCH must not be sent without a revision');
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'google',
        'path': 'folder',
        'token': 'google-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      await expectLater(
        cloud.write(_doc(2)),
        throwsA(isA<CloudConflictException>()),
      );
      expect(
        adapter.requests.where((request) => request.method == 'PATCH'),
        isEmpty,
      );
    });

    test(
      'sends If-Match from the revision check and rejects a version jump',
      () async {
        var writeCount = 0;
        final adapter = _Adapter((request) {
          if (request.method == 'GET' &&
              _samePath(request, '/drive/v3/files')) {
            final query = request.uri.queryParameters['q'] ?? '';
            if (query.contains("name = 'folder'")) {
              return _json({
                'files': [
                  {'id': 'folder-one', 'name': 'folder'},
                ],
              });
            }
            return _json({
              'files': [
                {
                  'id': 'file-one',
                  'name': 'screening.json',
                  'version': '7',
                  'modifiedTime': '2026-12-17T12:00:00Z',
                },
              ],
            });
          }
          if (request.method == 'GET' &&
              request.uri.path == '/drive/v3/files/file-one') {
            if (request.uri.queryParameters['alt'] == 'media') {
              return _text(jsonEncode(_doc(1)));
            }
            return _json(
              {
                'id': 'file-one',
                'version': '7',
                'modifiedTime': '2026-12-17T12:00:00Z',
              },
              200,
              {
                'etag': ['"drive-v7"'],
              },
            );
          }
          if (request.method == 'PATCH' &&
              request.uri.path == '/upload/drive/v3/files/file-one') {
            writeCount++;
            expect(_header(request, 'if-match'), '"drive-v7"');
            return _json({
              'id': 'file-one',
              'version': writeCount == 1 ? '8' : '9',
            });
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.uri}',
          );
        });
        final cloud = Cloud({
          'provider': 'google',
          'path': 'folder',
          'token': 'google-token',
        }, dio: _dio(adapter));

        expect(await cloud.read(), _doc(1));
        await cloud.write(_doc(2));
        expect(writeCount, 1);

        expect(await cloud.read(), _doc(1));
        await expectLater(
          cloud.write(_doc(3)),
          throwsA(isA<CloudConflictException>()),
        );
      },
    );

    test('rejects duplicate documents instead of choosing one', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' && _samePath(request, '/drive/v3/files')) {
          return _json({
            'files': [
              {'id': 'file-one', 'name': 'screening.json'},
              {'id': 'file-two', 'name': 'screening.json'},
            ],
          });
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'google',
        'token': 'google-token',
      }, dio: _dio(adapter));

      await expectLater(cloud.read(), throwsA(isA<CloudException>()));
    });
  });

  group('OneDrive', () {
    test('reads metadata, downloads without the token and writes with eTag', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' &&
            _samePath(
              request,
              '/v1.0/me/drive/root:/Backups/Screening/screening.json',
            )) {
          return _json({
            'id': 'item-one',
            'eTag': '"od-v1"',
            '@microsoft.graph.downloadUrl': 'https://download.example.test/x',
          });
        }
        if (request.method == 'GET' &&
            request.uri.host == 'download.example.test') {
          expect(_header(request, 'authorization'), isNull);
          return _text(jsonEncode(_doc(1)));
        }
        if (request.method == 'PUT' &&
            request.uri.path ==
                '/v1.0/me/drive/root:/Backups/Screening/screening.json:/content') {
          return _json({'id': 'item-one', 'eTag': '"od-v2"'});
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'onedrive',
        'path': 'Backups/Screening',
        'token': 'onedrive-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      expect(
        _header(adapter.requests.first, 'authorization'),
        'Bearer onedrive-token',
      );
      expect(adapter.requests.first.followRedirects, isFalse);

      await cloud.write(_doc(2));
      final put = adapter.requests.last;
      expect(put.method, 'PUT');
      expect(_header(put, 'if-match'), '"od-v1"');
      expect(_bodyJson(put), _doc(2));
      expect(
        _header(put, 'authorization'),
        'Bearer onedrive-token',
      );
      await expectLater(cloud.write(_doc(3)), throwsStateError);
    });

    test('falls back to the authenticated content endpoint', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' &&
            request.uri.path.endsWith('/screening.json')) {
          return _json({'id': 'item-one', 'eTag': '"od-v1"'});
        }
        if (request.method == 'GET' &&
            request.uri.path.endsWith('/screening.json:/content')) {
          return _text(jsonEncode(_doc(1)));
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'onedrive',
        'token': 'onedrive-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      expect(
        _header(adapter.requests.last, 'authorization'),
        'Bearer onedrive-token',
      );
    });

    test('creates a missing document with If-None-Match', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') return _text('', 404);
        if (request.method == 'PUT') return _json({'id': 'new-item'}, 201);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'onedrive',
        'token': 'onedrive-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), isNull);
      await cloud.write(_doc(1));
      final put = adapter.requests.last;
      expect(put.method, 'PUT');
      expect(_header(put, 'if-none-match'), '*');
      expect(
        put.uri.path,
        '/v1.0/me/drive/root:/screening.json:/content',
      );
    });

    test('raises a conflict for a failed If-Match', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET') {
          return _json({
            'id': 'item-one',
            'eTag': '"od-v1"',
            '@microsoft.graph.downloadUrl': 'https://download.example.test/x',
          });
        }
        if (request.method == 'GET' &&
            request.uri.host == 'download.example.test') {
          return _text(jsonEncode(_doc(1)));
        }
        if (request.method == 'PUT') return _empty(412);
        throw StateError('Unexpected request: ${request.method}');
      });
      final cloud = Cloud({
        'provider': 'onedrive',
        'token': 'onedrive-token',
      }, dio: _dio(adapter));

      await cloud.read();
      await expectLater(
        cloud.write(_doc(2)),
        throwsA(isA<CloudConflictException>()),
      );
    });

    test('refuses to overwrite an existing document without eTag', () async {
      final adapter = _Adapter((request) {
        if (request.method == 'GET' &&
            request.uri.path.endsWith('/screening.json')) {
          return _json({
            'id': 'item-one',
            '@microsoft.graph.downloadUrl':
                'https://download.example.test/x',
          });
        }
        if (request.method == 'GET' &&
            request.uri.host == 'download.example.test') {
          return _text(jsonEncode(_doc(1)));
        }
        if (request.method == 'PUT') {
          throw StateError('PUT must not be sent without an eTag');
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.uri}',
        );
      });
      final cloud = Cloud({
        'provider': 'onedrive',
        'token': 'onedrive-token',
      }, dio: _dio(adapter));

      expect(await cloud.read(), _doc(1));
      await expectLater(
        cloud.write(_doc(2)),
        throwsA(isA<CloudConflictException>()),
      );
      expect(
        adapter.requests.where((request) => request.method == 'PUT'),
        isEmpty,
      );
    });
  });
}
