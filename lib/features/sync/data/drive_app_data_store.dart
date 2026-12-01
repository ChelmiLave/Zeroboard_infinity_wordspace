import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';

/// [RemoteStore] over the Google Drive v3 REST API, restricted to the hidden
/// `appDataFolder` of the signed-in user.
class DriveAppDataStore implements RemoteStore {
  /// Creates the store; [token] returns a fresh access token.
  DriveAppDataStore({
    required Future<Result<String>> Function() token,
    http.Client? client,
  })  : _token = token,
        _client = client ?? http.Client();

  final Future<Result<String>> Function() _token;
  final http.Client _client;

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';
  static const _fields = 'id,name,version';

  Future<Result<http.Response>> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    final token = await _token();
    if (token is Err<String>) return Err(token.failure);
    final bearer = (token as Ok<String>).value;
    try {
      final request = http.Request(method, url)
        ..headers['Authorization'] = 'Bearer $bearer'
        ..headers.addAll(headers);
      if (body != null) request.bodyBytes = body;
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 60)),
      );
      final code = response.statusCode;
      if (code >= 200 && code < 300) return Ok(response);
      if (code == 401) return const Err(SyncFailure('sync_auth'));
      return const Err(SyncFailure('sync_remote'));
    } on SocketException {
      return const Err(SyncFailure('sync_network'));
    } on http.ClientException {
      return const Err(SyncFailure('sync_network'));
    } on HttpException {
      return const Err(SyncFailure('sync_network'));
    } on Exception {
      // Timeouts and anything else unexpected while talking to the network.
      return const Err(SyncFailure('sync_network'));
    }
  }

  RemoteEntry? _entry(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final name = j['name'];
    final version = j['version'];
    if (id is! String || name is! String || version == null) return null;
    return RemoteEntry(fileId: id, name: name, version: '$version');
  }

  @override
  Future<Result<List<RemoteEntry>>> list() async {
    final entries = <RemoteEntry>[];
    String? page;
    do {
      final url = Uri.parse(_api).replace(queryParameters: {
        'spaces': 'appDataFolder',
        'pageSize': '1000',
        'fields': 'nextPageToken,files($_fields)',
        if (page != null) 'pageToken': page,
      });
      final r = await _send('GET', url);
      switch (r) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          try {
            final j = jsonDecode(value.body) as Map<String, dynamic>;
            for (final f in (j['files'] as List<dynamic>? ?? const [])) {
              final e = _entry(f);
              if (e != null) entries.add(e);
            }
            page = j['nextPageToken'] as String?;
          } on FormatException {
            return const Err(SyncFailure('sync_remote'));
          } on TypeError {
            return const Err(SyncFailure('sync_remote'));
          }
      }
    } while (page != null);
    return Ok(entries);
  }

  @override
  Future<Result<List<int>>> download(String fileId) async {
    final r = await _send('GET', Uri.parse('$_api/$fileId').replace(queryParameters: {'alt': 'media'}));
    return switch (r) {
      Ok(:final value) => Ok(value.bodyBytes),
      Err(:final failure) => Err(failure),
    };
  }

  @override
  Future<Result<RemoteEntry>> upload({
    required String name,
    required List<int> bytes,
    required String mimeType,
    String? fileId,
  }) async {
    const boundary = 'zeroboard_boundary_7d1f3a';
    final metadata = jsonEncode({
      'name': name,
      if (fileId == null) 'parents': ['appDataFolder'],
    });
    final body = <int>[
      ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n'),
      ...utf8.encode('--$boundary\r\nContent-Type: $mimeType\r\n\r\n'),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--'),
    ];
    final url = Uri.parse(fileId == null ? _upload : '$_upload/$fileId').replace(
      queryParameters: {'uploadType': 'multipart', 'fields': _fields},
    );
    final r = await _send(
      fileId == null ? 'POST' : 'PATCH',
      url,
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
      body: body,
    );
    switch (r) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        try {
          final e = _entry(jsonDecode(value.body));
          return e == null ? const Err(SyncFailure('sync_remote')) : Ok(e);
        } on FormatException {
          return const Err(SyncFailure('sync_remote'));
        }
    }
  }

  @override
  Future<Result<void>> delete(String fileId) async {
    final r = await _send('DELETE', Uri.parse('$_api/$fileId'));
    return switch (r) {
      Ok() => const Ok(null),
      Err(:final failure) => Err(failure),
    };
  }
}
