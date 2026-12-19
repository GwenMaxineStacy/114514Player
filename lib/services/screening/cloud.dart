import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:synchronized/synchronized.dart';

/// Raised when a cloud storage request cannot be completed safely.
class CloudException implements Exception {
  const CloudException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() {
    final status = statusCode;
    return status == null
        ? 'CloudException: $message'
        : 'CloudException($status): $message';
  }
}

/// Raised when the remote document changed after the last [Cloud.read].
class CloudConflictException extends CloudException {
  const CloudConflictException(super.message, {super.statusCode});
}

enum _CloudProvider { github, webdav, google, onedrive }

/// Snapshot of the state returned by the most recent successful read.
///
/// A write is only accepted while a snapshot is available. This makes the
/// read-modify-write flow explicit and lets providers send a conditional
/// request (GitHub Contents API `sha`, WebDAV `ETag`, OneDrive `eTag`, ...).
class _ReadSnapshot {
  const _ReadSnapshot({
    required this.exists,
    this.sha,
    this.etag,
    this.lastModified,
    this.fileId,
    this.folderId,
    this.revision,
    this.version,
  });

  final bool exists;
  final String? sha;
  final String? etag;
  final String? lastModified;
  final String? fileId;
  final String? folderId;
  final String? revision;
  final int? version;
}

/// Minimal cloud storage abstraction used by the screening feature.
///
/// The class only handles the remote document. Merging local and remote data
/// belongs to the caller:
///
/// ```dart
/// final remote = await cloud.read();
/// final merged = merge(remote, local);
/// await cloud.write(merged);
/// ```
///
/// Supported providers are selected with the `provider` key:
///
/// * `github` uses a private repository and the GitHub Contents API.
/// * `webdav` uses a WebDAV collection.
/// * `google` uses the Google Drive REST API with a caller supplied token.
/// * `onedrive` uses the Microsoft Graph API with a caller supplied token.
///
/// The document is stored as `screening.json` inside the configured `path`
/// directory. GitHub repositories must be private. Redirects are never
/// followed because forwarding the authorization token to another host would
/// leak it.
class Cloud {
  Cloud(Map<String, dynamic> config, {Dio? dio})
    : _dio = dio ?? _createDio(),
      _provider = _parseProvider(config['provider']),
      _repo = _readConfigString(config, 'repo'),
      _path = _readConfigString(config, 'path'),
      _url = _readConfigString(config, 'url'),
      _username = _readConfigString(config, 'username'),
      _token = _readConfigString(config, 'token') {
    _segments = _normalizePath(_path);
    _repoParts = _provider == _CloudProvider.github
        ? _parseRepo(_repo)
        : const [];
    _validateConfig();
  }

  /// Name of the remote JSON document.
  static const String fileName = 'screening.json';

  static const String _graphApi = 'https://graph.microsoft.com/v1.0';
  static final RegExp _repoSegment = RegExp(r'^[A-Za-z0-9_.-]+$');

  final Dio _dio;
  final _CloudProvider _provider;
  final String _repo;
  final String _path;
  final String _url;
  final String _username;
  final String _token;

  late final List<String> _segments;
  late final List<String> _repoParts;

  /// Serializes reads and writes so a snapshot is never paired with another
  /// request that changed in the meantime.
  final Lock _lock = Lock();

  _ReadSnapshot? _lastRead;

  String get providerName => _provider.name;

  /// Reads the remote JSON document, returning `null` when it does not exist.
  Future<Map<String, dynamic>?> read() {
    return _lock.synchronized(() {
      // A failed read must not leave an older snapshot usable by a write.
      _lastRead = null;
      return switch (_provider) {
        _CloudProvider.github => _readGitHub(),
        _CloudProvider.webdav => _readWebDav(),
        _CloudProvider.google => _readGoogle(),
        _CloudProvider.onedrive => _readOneDrive(),
      };
    });
  }

  /// Writes [data] using the revision observed by the most recent [read].
  ///
  /// A write without a successful read is rejected. The snapshot is consumed
  /// by the write, so a further write must be preceded by a new read. If the
  /// remote document changed in the meantime the provider rejects the
  /// conditional request and a [CloudConflictException] is raised instead of
  /// silently overwriting the other change.
  Future<void> write(Map<String, dynamic> data) {
    return _lock.synchronized(() async {
      final snapshot = _lastRead;
      if (snapshot == null) {
        throw StateError(
          'Cloud.write() requires a successful Cloud.read() on this instance.',
        );
      }

      // Encode before consuming the snapshot so an invalid payload can be
      // corrected and retried without another read.
      final json = jsonEncode(data);
      _lastRead = null;

      switch (_provider) {
        case _CloudProvider.github:
          await _writeGitHub(snapshot, json);
        case _CloudProvider.webdav:
          await _writeWebDav(snapshot, json);
        case _CloudProvider.google:
          await _writeGoogle(snapshot, json);
        case _CloudProvider.onedrive:
          await _writeOneDrive(snapshot, json);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Configuration
  // ---------------------------------------------------------------------------

  static Dio _createDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
      ),
    );
  }

  static String _readConfigString(Map<String, dynamic> config, String key) {
    final value = config[key];
    if (value == null) return '';
    if (value is! String) {
      throw ArgumentError.value(value, key, 'must be a string');
    }
    return value.trim();
  }

  static _CloudProvider _parseProvider(Object? value) {
    if (value is! String) {
      throw ArgumentError.value(value, 'provider', 'must be a string');
    }
    return switch (value.trim().toLowerCase()) {
      'github' => _CloudProvider.github,
      'webdav' => _CloudProvider.webdav,
      'google' => _CloudProvider.google,
      'onedrive' => _CloudProvider.onedrive,
      _ => throw ArgumentError.value(
        value,
        'provider',
        'must be github, webdav, google or onedrive',
      ),
    };
  }

  static List<String> _parseRepo(String repo) {
    final parts = repo.split('/');
    if (parts.length != 2 ||
        parts.any(
          (part) =>
              part.isEmpty ||
              part == '.' ||
              part == '..' ||
              !_repoSegment.hasMatch(part),
        )) {
      throw ArgumentError.value(repo, 'repo', 'must be owner/repo');
    }
    return parts;
  }

  static List<String> _normalizePath(String path) {
    if (path.isEmpty) return const [];
    if (path.contains('\\')) {
      throw ArgumentError.value(path, 'path', r'must use / as separator');
    }
    final result = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty) continue;
      if (part == '.' || part == '..') {
        throw ArgumentError.value(path, 'path', 'must not contain . or ..');
      }
      if (part.contains('\u0000')) {
        throw ArgumentError.value(
          path,
          'path',
          'contains an invalid character',
        );
      }
      result.add(part);
    }
    return result;
  }

  void _validateConfig() {
    switch (_provider) {
      case _CloudProvider.github:
        if (_repoParts.isEmpty) {
          throw ArgumentError.value(_repo, 'repo', 'must be owner/repo');
        }
        _requireToken('github');
      case _CloudProvider.webdav:
        final uri = Uri.tryParse(_url);
        if (uri == null ||
            (uri.scheme != 'http' && uri.scheme != 'https') ||
            uri.host.isEmpty ||
            uri.hasQuery ||
            uri.hasFragment) {
          throw ArgumentError.value(_url, 'url', 'must be an http(s) URL');
        }
        _requireToken('webdav');
      case _CloudProvider.google:
      case _CloudProvider.onedrive:
        _requireToken(_provider.name);
    }
  }

  void _requireToken(String provider) {
    if (_token.isEmpty) {
      throw ArgumentError.value(_token, 'token', 'is required for $provider');
    }
  }

  // ---------------------------------------------------------------------------
  // HTTP helpers
  // ---------------------------------------------------------------------------

  Future<Response<dynamic>> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? data,
    ResponseType responseType = ResponseType.plain,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        uri.toString(),
        data: data,
        options: Options(
          method: method,
          headers: headers,
          responseType: responseType,
          followRedirects: false,
          validateStatus: (_) => true,
          receiveDataWhenStatusError: true,
        ),
      );
    } on DioException catch (error) {
      throw CloudException(
        'Network request failed for ${_provider.name} (${error.type.name})',
        statusCode: error.response?.statusCode,
      );
    }
    final status = response.statusCode;
    if (status != null && status >= 300 && status < 400) {
      throw CloudException(
        'Redirects are not allowed for ${_provider.name}',
        statusCode: status,
      );
    }
    return response;
  }

  static bool _isSuccess(int? status) =>
      status != null && status >= 200 && status < 300;

  CloudException _httpError(String action, Response<dynamic> response) {
    return CloudException(
      '$action failed for ${_provider.name}',
      statusCode: response.statusCode,
    );
  }

  static Map<String, dynamic> _decodeObject(String text, String source) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw CloudException('$source is not valid JSON');
    }
    if (decoded is! Map) {
      throw CloudException('$source must be a JSON object');
    }
    final result = <String, dynamic>{};
    for (final entry in decoded.entries) {
      if (entry.key is! String) {
        throw CloudException('$source must only contain string keys');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  static Map<String, dynamic> _decodePayload(Object? data, String source) {
    if (data is String) return _decodeObject(data, source);
    if (data is List<int>) {
      try {
        return _decodeObject(utf8.decode(data), source);
      } on FormatException {
        throw CloudException('$source is not valid UTF-8');
      }
    }
    throw CloudException('$source has an unsupported response type');
  }

  static Map<String, dynamic> _asObject(Object? value, String source) {
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) {
          throw CloudException('$source must only contain string keys');
        }
        result[entry.key as String] = entry.value;
      }
      return result;
    }
    throw CloudException('$source must be a JSON object');
  }

  static List<Object?> _asList(Object? value, String source) {
    if (value is List) return value;
    throw CloudException('$source must be a JSON array');
  }

  static String? _header(Response<dynamic> response, String name) {
    for (final entry in response.headers.map.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) {
        if (entry.value.isEmpty) return null;
        return entry.value.first;
      }
    }
    return null;
  }

  static Uri _uri(
    String host,
    List<String> pathSegments, [
    Map<String, dynamic>? query,
  ]) {
    return Uri(
      scheme: 'https',
      host: host,
      pathSegments: pathSegments,
      queryParameters: query,
    );
  }

  static Uri _webDavUri(Uri base, List<String> segments) {
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((segment) => segment.isNotEmpty),
        ...segments,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // GitHub Contents API
  // ---------------------------------------------------------------------------

  Uri get _gitHubRepoUri =>
      _uri('api.github.com', ['repos', _repoParts[0], _repoParts[1]]);

  Uri get _gitHubContentUri => _uri('api.github.com', [
    'repos',
    _repoParts[0],
    _repoParts[1],
    'contents',
    ..._segments,
    fileName,
  ]);

  Map<String, String> get _gitHubHeaders => {
    'Authorization': 'Bearer $_token',
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'PiliPlus',
  };

  Future<void> _ensurePrivateRepository() async {
    final response = await _send(
      'GET',
      _gitHubRepoUri,
      headers: _gitHubHeaders,
    );
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('GitHub repository check', response);
    }
    final repository = _decodePayload(
      response.data,
      'GitHub repository response',
    );
    if (repository['private'] != true) {
      throw const CloudException(
        'Only private GitHub repositories are supported',
      );
    }
  }

  static const int _gitHubInlineLimit = 1000000;

  static String _gitBlobSha(List<int> bytes) {
    final header = utf8.encode('blob ${bytes.length}\u0000');
    return sha1.convert([...header, ...bytes]).toString();
  }

  Future<Map<String, dynamic>> _readGitHubRaw(String sha) async {
    final response = await _send(
      'GET',
      _gitHubContentUri,
      headers: {
        ..._gitHubHeaders,
        'Accept': 'application/vnd.github.raw+json',
      },
      responseType: ResponseType.bytes,
    );
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('GitHub raw read', response);
    }
    final data = response.data;
    final List<int> bytes;
    if (data is List<int>) {
      bytes = data;
    } else if (data is String) {
      bytes = utf8.encode(data);
    } else {
      throw const CloudException(
        'GitHub raw document has an unsupported response type',
      );
    }
    if (_gitBlobSha(bytes) != sha.toLowerCase()) {
      throw const CloudConflictException(
        'GitHub raw document does not match the contents sha',
      );
    }
    try {
      return _decodeObject(
        utf8.decode(bytes),
        'GitHub raw document',
      );
    } on FormatException {
      throw const CloudException(
        'GitHub raw document is not valid UTF-8 JSON',
      );
    }
  }

  Future<Map<String, dynamic>?> _readGitHub() async {
    await _ensurePrivateRepository();

    final response = await _send(
      'GET',
      _gitHubContentUri,
      headers: _gitHubHeaders,
    );
    if (response.statusCode == 404) {
      _lastRead = const _ReadSnapshot(exists: false);
      return null;
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('GitHub read', response);
    }

    final content = _decodePayload(response.data, 'GitHub contents response');
    if (content['type'] != null && content['type'] != 'file') {
      throw const CloudException('GitHub contents path is not a file');
    }
    final sha = content['sha'];
    if (sha is! String || sha.isEmpty) {
      throw const CloudException(
        'GitHub contents response did not include sha',
      );
    }

    final encoding = content['encoding'];
    final size = content['size'];
    final requiresRaw =
        encoding == 'none' ||
        (size is num && size.toInt() > _gitHubInlineLimit);
    final Map<String, dynamic> payload;
    if (requiresRaw) {
      payload = await _readGitHubRaw(sha);
    } else {
      if (encoding != null && encoding != 'base64') {
        throw const CloudException(
          'GitHub contents response has an unknown encoding',
        );
      }
      final encoded = content['content'];
      if (encoded is! String) {
        throw const CloudException(
          'GitHub contents response did not include content',
        );
      }

      try {
        final bytes = base64Decode(encoded.replaceAll(RegExp(r'\s+'), ''));
        if (_gitBlobSha(bytes) != sha.toLowerCase()) {
          throw const CloudException('GitHub document SHA mismatch');
        }
        payload = _decodeObject(utf8.decode(bytes), 'GitHub document');
      } on FormatException {
        throw const CloudException(
          'GitHub document is not valid base64 UTF-8 JSON',
        );
      }
    }

    _lastRead = _ReadSnapshot(exists: true, sha: sha);
    return payload;
  }

  Future<void> _writeGitHub(_ReadSnapshot snapshot, String json) async {
    await _ensurePrivateRepository();

    final body = <String, dynamic>{
      'message': 'Update screening settings',
      'content': base64Encode(utf8.encode(json)),
      if (snapshot.exists && snapshot.sha != null) 'sha': snapshot.sha,
    };
    final response = await _send(
      'PUT',
      _gitHubContentUri,
      headers: {..._gitHubHeaders, 'Content-Type': 'application/json'},
      data: jsonEncode(body),
    );

    // A concurrent create can require a SHA where the last read found no file.
    // Other validation failures cannot be fixed by retrying the same write.
    final missingRevision = response.statusCode == 422 &&
        !snapshot.exists &&
        RegExp(r'\bsha\b', caseSensitive: false).hasMatch(response.data.toString());
    if (response.statusCode == 409 ||
        response.statusCode == 412 ||
        missingRevision) {
      throw CloudConflictException(
        'GitHub document changed since the last read',
        statusCode: response.statusCode,
      );
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('GitHub write', response);
    }
    // A successful write creates a new remote revision. The next write must
    // start from a fresh read instead of reusing this now stale snapshot.
    _lastRead = null;
  }

  // ---------------------------------------------------------------------------
  // WebDAV
  // ---------------------------------------------------------------------------

  Uri get _webDavUriBase => Uri.parse(_url);

  Uri get _webDavFileUri =>
      _webDavUri(_webDavUriBase, [..._segments, fileName]);

  Map<String, String> get _webDavHeaders {
    final headers = <String, String>{'Accept': 'application/json'};
    if (_username.isNotEmpty) {
      headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode('$_username:$_token'))}';
    } else {
      headers['Authorization'] = 'Bearer $_token';
    }
    return headers;
  }

  Future<Map<String, dynamic>?> _readWebDav() async {
    final response = await _send(
      'GET',
      _webDavFileUri,
      headers: _webDavHeaders,
    );
    if (response.statusCode == 404) {
      _lastRead = const _ReadSnapshot(exists: false);
      return null;
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('WebDAV read', response);
    }

    final payload = _decodePayload(response.data, 'WebDAV document');
    _lastRead = _ReadSnapshot(
      exists: true,
      // ETag values often contain quotes and must be sent back verbatim.
      etag: _header(response, 'etag') ?? _header(response, 'oc-etag'),
      lastModified: _header(response, 'last-modified'),
    );
    return payload;
  }

  Future<void> _writeWebDav(_ReadSnapshot snapshot, String json) async {
    final headers = <String, String>{
      ..._webDavHeaders,
      'Content-Type': 'application/json; charset=utf-8',
    };
    if (snapshot.exists) {
      final etag = snapshot.etag;
      if (etag != null && etag.isNotEmpty) {
        headers['If-Match'] = etag;
      } else {
        final lastModified = snapshot.lastModified;
        if (lastModified == null || lastModified.isEmpty) {
          throw const CloudConflictException(
            'WebDAV document has no ETag or Last-Modified validator; '
            'refusing an unconditional overwrite',
          );
        }
        headers['If-Unmodified-Since'] = lastModified;
      }
    } else {
      headers['If-None-Match'] = '*';
    }

    var response = await _send(
      'PUT',
      _webDavFileUri,
      headers: headers,
      data: utf8.encode(json),
    );

    // Some servers do not create intermediate collections automatically.
    if (response.statusCode == 409 && _segments.isNotEmpty) {
      await _ensureWebDavCollections();
      response = await _send(
        'PUT',
        _webDavFileUri,
        headers: headers,
        data: utf8.encode(json),
      );
    }

    if (response.statusCode == 409 || response.statusCode == 412) {
      throw CloudConflictException(
        'WebDAV document changed since the last read',
        statusCode: response.statusCode,
      );
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('WebDAV write', response);
    }
    _lastRead = null;
  }

  Future<void> _ensureWebDavCollections() async {
    if (_segments.isEmpty) return;
    final relative = <String>[];
    for (final segment in _segments) {
      relative.add(segment);
      final response = await _send(
        'MKCOL',
        _webDavUri(_webDavUriBase, relative),
        headers: _webDavHeaders,
      );
      // 405 means the collection already exists. Some servers also answer
      // with 301 to add a trailing slash. All of those are harmless here.
      if (_isSuccess(response.statusCode) ||
          response.statusCode == 301 ||
          response.statusCode == 405) {
        continue;
      }
      throw _httpError('WebDAV collection creation', response);
    }
  }

  // ---------------------------------------------------------------------------
  // Google Drive
  // ---------------------------------------------------------------------------

  Map<String, String> get _googleHeaders => {
    'Authorization': 'Bearer $_token',
    'Accept': 'application/json',
    'User-Agent': 'PiliPlus',
  };

  static String _escapeDriveQuery(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  Uri _googleFilesUri([Map<String, String>? query]) =>
      Uri.https('www.googleapis.com', '/drive/v3/files', query);

  Uri _googleFileUri(String fileId, {required bool media}) => Uri.https(
    'www.googleapis.com',
    '/drive/v3/files/$fileId',
    media ? const {'alt': 'media'} : null,
  );

  static const String _driveFileFields =
      'id,name,version,modifiedTime,md5Checksum,headRevisionId';

  Future<String?> _resolveGoogleFolder({required bool createMissing}) async {
    String? parent = 'root';
    for (final segment in _segments) {
      final query = {
        'q':
            "name = '${_escapeDriveQuery(segment)}' and "
            "mimeType = 'application/vnd.google-apps.folder' and "
            "trashed = false and '${parent!}' in parents",
        'fields': 'files(id,name)',
        'pageSize': '20',
      };
      final response = await _send(
        'GET',
        _googleFilesUri(query),
        headers: _googleHeaders,
      );
      if (!_isSuccess(response.statusCode)) {
        throw _httpError('Google Drive folder lookup', response);
      }
      final body = _decodePayload(response.data, 'Google Drive folder list');
      final files = _asList(body['files'] ?? const [], 'Google Drive files');
      Map<String, dynamic>? folder;
      for (final raw in files) {
        if (raw is Map && raw['id'] is String && raw['name'] == segment) {
          folder = _asObject(raw, 'Google Drive folder');
          break;
        }
      }
      if (folder == null) {
        if (!createMissing) return null;
        final createResponse = await _send(
          'POST',
          _googleFilesUri(),
          headers: {..._googleHeaders, 'Content-Type': 'application/json'},
          data: jsonEncode({
            'name': segment,
            'mimeType': 'application/vnd.google-apps.folder',
            'parents': [parent],
          }),
        );
        if (!_isSuccess(createResponse.statusCode)) {
          throw _httpError('Google Drive folder creation', createResponse);
        }
        final created = _decodePayload(
          createResponse.data,
          'Google Drive folder creation response',
        );
        final id = created['id'];
        if (id is! String || id.isEmpty) {
          throw const CloudException(
            'Google Drive folder creation did not return an id',
          );
        }
        parent = id;
      } else {
        parent = folder['id'] as String;
      }
    }
    return parent;
  }

  Future<_GoogleFileMatch?> _findGoogleFile(
    String folderId, {
    required bool failOnMultiple,
  }) async {
    final query = {
      'q':
          "name = '${_escapeDriveQuery(fileName)}' and "
          "trashed = false and '$folderId' in parents",
      'fields': 'files($_driveFileFields)',
      'pageSize': '20',
    };
    final response = await _send(
      'GET',
      _googleFilesUri(query),
      headers: _googleHeaders,
    );
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('Google Drive file lookup', response);
    }
    final body = _decodePayload(response.data, 'Google Drive file list');
    final files = _asList(body['files'] ?? const [], 'Google Drive files');
    _GoogleFileMatch? found;
    for (final raw in files) {
      if (raw is! Map || raw['id'] is! String) continue;
      if (found != null && failOnMultiple) {
        throw const CloudException(
          'Google Drive contains duplicate cloud documents',
        );
      }
      final data = _asObject(raw, 'Google Drive file');
      final etagValue = data['etag'];
      final etag = etagValue is String && etagValue.isNotEmpty
          ? etagValue
          : null;
      found ??= _GoogleFileMatch(data, etag);
    }
    return found;
  }

  static int? _driveVersion(Map<String, dynamic> file) {
    final value = file['version'];
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  String? _driveRevision(Map<String, dynamic> file) {
    final values = <String>[];
    for (final key in const [
      'version',
      'modifiedTime',
      'md5Checksum',
      'headRevisionId',
    ]) {
      final value = file[key];
      if (value != null) values.add('$key=$value');
    }
    return values.isEmpty ? null : values.join('|');
  }

  Future<Map<String, dynamic>?> _readGoogle() async {
    final folderId = await _resolveGoogleFolder(createMissing: false);
    if (folderId == null) {
      _lastRead = const _ReadSnapshot(exists: false);
      return null;
    }

    final file = await _findGoogleFile(folderId, failOnMultiple: true);
    if (file == null) {
      _lastRead = _ReadSnapshot(exists: false, folderId: folderId);
      return null;
    }
    final fileData = file.data;
    final fileId = fileData['id'];
    if (fileId is! String || fileId.isEmpty) {
      throw const CloudException('Google Drive file has no id');
    }

    final response = await _send(
      'GET',
      _googleFileUri(fileId, media: true),
      headers: _googleHeaders,
    );
    if (response.statusCode == 404) {
      _lastRead = _ReadSnapshot(exists: false, folderId: folderId);
      return null;
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('Google Drive read', response);
    }

    final payload = _decodePayload(response.data, 'Google Drive document');
    _lastRead = _ReadSnapshot(
      exists: true,
      etag: file.etag ?? _header(response, 'etag'),
      fileId: fileId,
      folderId: folderId,
      revision: _driveRevision(fileData),
      version: _driveVersion(fileData),
    );
    return payload;
  }

  Future<void> _writeGoogle(_ReadSnapshot snapshot, String json) async {
    if (snapshot.exists) {
      final fileId = snapshot.fileId;
      if (fileId == null) {
        throw const CloudConflictException('Google Drive file id is missing');
      }
      final etag = await _verifyGoogleRevision(snapshot);
      final headers = <String, String>{
        ..._googleHeaders,
        'Content-Type': 'application/json; charset=utf-8',
      };
      if (etag != null && etag.isNotEmpty) headers['If-Match'] = etag;
      final response = await _send(
        'PATCH',
        Uri.https(
          'www.googleapis.com',
          '/upload/drive/v3/files/$fileId',
          const {'uploadType': 'media', 'fields': _driveFileFields},
        ),
        headers: headers,
        data: utf8.encode(json),
      );
      _checkGoogleWriteResponse(response);
      _checkGoogleWriteRace(snapshot, response);
      return;
    }

    final folderId =
        snapshot.folderId ?? await _resolveGoogleFolder(createMissing: true);
    if (folderId == null) {
      throw const CloudException('Google Drive folder path is unavailable');
    }

    // The read said the document did not exist. Re-check before creating so a
    // concurrent creator is not silently doubled or overwritten.
    final existing = await _findGoogleFile(folderId, failOnMultiple: true);
    if (existing != null) {
      throw const CloudConflictException(
        'Google Drive document was created since the last read',
      );
    }

    const boundary = 'piliplus-cloud-boundary-7f3a';
    final metadata = jsonEncode({
      'name': fileName,
      'parents': [folderId],
    });
    final body =
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$json\r\n'
        '--$boundary--\r\n';
    final response = await _send(
      'POST',
      Uri.https(
        'www.googleapis.com',
        '/upload/drive/v3/files',
        const {'uploadType': 'multipart', 'fields': _driveFileFields},
      ),
      headers: {
        ..._googleHeaders,
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      data: utf8.encode(body),
    );
    _checkGoogleWriteResponse(response);
  }

  Future<String?> _verifyGoogleRevision(_ReadSnapshot snapshot) async {
    final fileId = snapshot.fileId!;
    final expected = snapshot.revision;
    if (expected == null || expected.isEmpty) {
      throw const CloudConflictException(
        'Google Drive document revision is missing; '
        'refusing an unconditional overwrite',
      );
    }
    final response = await _send(
      'GET',
      _googleFileUri(fileId, media: false).replace(
        queryParameters: const {'fields': '$_driveFileFields,trashed'},
      ),
      headers: _googleHeaders,
    );
    if (response.statusCode == 404) {
      throw const CloudConflictException(
        'Google Drive document was deleted since the last read',
        statusCode: 404,
      );
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('Google Drive revision check', response);
    }
    final current = _decodePayload(
      response.data,
      'Google Drive revision response',
    );
    if (current['trashed'] == true) {
      throw const CloudConflictException(
        'Google Drive document was trashed since the last read',
      );
    }
    final actual = _driveRevision(current);
    if (actual == null || actual != expected) {
      throw const CloudConflictException(
        'Google Drive document changed since the last read',
      );
    }
    final etagValue = current['etag'];
    final responseEtag = _header(response, 'etag');
    final etag = etagValue is String && etagValue.isNotEmpty
        ? etagValue
        : (responseEtag ?? snapshot.etag);
    final expectedEtag = snapshot.etag;
    if (expectedEtag != null &&
        expectedEtag.isNotEmpty &&
        etag != null &&
        etag.isNotEmpty &&
        etag != expectedEtag) {
      throw const CloudConflictException(
        'Google Drive document changed since the last read',
      );
    }
    return etag;
  }

  void _checkGoogleWriteRace(
    _ReadSnapshot snapshot,
    Response<dynamic> response,
  ) {
    final expectedVersion = snapshot.version;
    if (expectedVersion == null) return;
    final Map<String, dynamic> body;
    try {
      body = _decodePayload(response.data, 'Google Drive write response');
    } on CloudException {
      return;
    }
    final actualVersion = _driveVersion(body);
    if (actualVersion != null && actualVersion > expectedVersion + 1) {
      throw const CloudConflictException(
        'Google Drive document changed during the write',
      );
    }
  }

  void _checkGoogleWriteResponse(Response<dynamic> response) {
    if (response.statusCode == 409 ||
        response.statusCode == 412 ||
        response.statusCode == 422) {
      throw CloudConflictException(
        'Google Drive document changed since the last read',
        statusCode: response.statusCode,
      );
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('Google Drive write', response);
    }
    _lastRead = null;
  }

  // ---------------------------------------------------------------------------
  // Microsoft Graph / OneDrive
  // ---------------------------------------------------------------------------

  Map<String, String> get _oneDriveHeaders => {
    'Authorization': 'Bearer $_token',
    'Accept': 'application/json',
    'User-Agent': 'PiliPlus',
  };

  String get _oneDrivePath {
    final segments = [..._segments, fileName];
    return segments.map(Uri.encodeComponent).join('/');
  }

  String get _oneDriveItemUrl => '$_graphApi/me/drive/root:/$_oneDrivePath';

  String get _oneDriveContentUrl => '$_oneDriveItemUrl:/content';

  Future<Map<String, dynamic>?> _readOneDrive() async {
    final metadataResponse = await _send(
      'GET',
      Uri.parse(_oneDriveItemUrl),
      headers: _oneDriveHeaders,
    );
    if (metadataResponse.statusCode == 404) {
      _lastRead = const _ReadSnapshot(exists: false);
      return null;
    }
    if (!_isSuccess(metadataResponse.statusCode)) {
      throw _httpError('OneDrive metadata read', metadataResponse);
    }
    final metadata = _decodePayload(
      metadataResponse.data,
      'OneDrive metadata',
    );
    final etag = metadata['eTag'];
    final downloadUrl = metadata['@microsoft.graph.downloadUrl'];

    final Object? content;
    if (downloadUrl is String && downloadUrl.isNotEmpty) {
      final uri = Uri.tryParse(downloadUrl);
      if (uri == null || uri.scheme != 'https') {
        throw const CloudException('OneDrive returned an invalid download URL');
      }
      // The pre-authenticated download URL must not receive the OAuth token.
      final response = await _send('GET', uri);
      if (!_isSuccess(response.statusCode)) {
        throw _httpError('OneDrive content read', response);
      }
      content = response.data;
    } else {
      final response = await _send(
        'GET',
        Uri.parse(_oneDriveContentUrl),
        headers: _oneDriveHeaders,
      );
      if (!_isSuccess(response.statusCode)) {
        throw _httpError('OneDrive content read', response);
      }
      content = response.data;
    }

    final payload = _decodePayload(content, 'OneDrive document');
    _lastRead = _ReadSnapshot(
      exists: true,
      etag: etag is String ? etag : null,
      fileId: metadata['id'] is String ? metadata['id'] as String : null,
    );
    return payload;
  }

  Future<void> _writeOneDrive(_ReadSnapshot snapshot, String json) async {
    final headers = <String, String>{
      ..._oneDriveHeaders,
      'Content-Type': 'application/json; charset=utf-8',
    };
    if (snapshot.exists) {
      final etag = snapshot.etag;
      if (etag == null || etag.isEmpty) {
        throw const CloudConflictException(
          'OneDrive document has no eTag; refusing an unconditional overwrite',
        );
      }
      headers['If-Match'] = etag;
    } else {
      headers['If-None-Match'] = '*';
    }

    final response = await _send(
      'PUT',
      Uri.parse(_oneDriveContentUrl),
      headers: headers,
      data: utf8.encode(json),
    );
    if (response.statusCode == 409 ||
        response.statusCode == 412 ||
        response.statusCode == 423) {
      throw CloudConflictException(
        'OneDrive document changed since the last read',
        statusCode: response.statusCode,
      );
    }
    if (!_isSuccess(response.statusCode)) {
      throw _httpError('OneDrive write', response);
    }
    _lastRead = null;
  }
}

class _GoogleFileMatch {
  const _GoogleFileMatch(this.data, this.etag);

  final Map<String, dynamic> data;
  final String? etag;
}
