import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:zeroboard/core/config/analytics_config.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';

/// POSTs batches as JSON to [analyticsUrl].
class HttpAnalyticsUploader implements AnalyticsUploader {
  /// Creates the uploader; [client], [url] and [apiKey] are injectable for tests.
  HttpAnalyticsUploader({http.Client? client, String? url, String? apiKey})
      : _client = client ?? http.Client(),
        _url = url ?? analyticsUrl,
        _apiKey = apiKey ?? analyticsApiKey;

  final http.Client _client;
  final String _url;
  final String _apiKey;

  @override
  bool get isConfigured => Uri.tryParse(_url)?.hasScheme ?? false;

  @override
  Future<Result<void>> send(Map<String, Object?> batch) async {
    if (!isConfigured) return const Err(AnalyticsFailure('analytics_disabled'));
    try {
      final response = await _client
          .post(
            Uri.parse(_url),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              if (_apiKey.isNotEmpty) 'X-Api-Key': _apiKey,
            },
            body: jsonEncode(batch),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 300) return const Ok(null);
      // 4xx/5xx: the server saw it and said no; retrying the same body later is
      // still safe because batches are idempotent.
      return const Err(AnalyticsFailure('analytics_rejected'));
    } on Exception {
      return const Err(AnalyticsFailure('analytics_network'));
    }
  }
}
