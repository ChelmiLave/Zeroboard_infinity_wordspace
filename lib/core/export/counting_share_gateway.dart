import 'dart:ui';

import 'package:zeroboard/core/export/export_share_gateway.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';

/// Wraps a gateway and reports every file that really left the app: a
/// `.zboard` is a share, anything else an export. Reports nothing when the
/// user cancelled or the call failed.
class CountingShareGateway implements ExportShareGateway {
  /// Creates the wrapper; [onEvent] receives each counted event.
  const CountingShareGateway(this._inner, {required this.onEvent});

  final ExportShareGateway _inner;

  /// Called once per file shared or saved.
  final void Function(UsageEvent event) onEvent;

  static UsageEvent _kind(String name) =>
      name.toLowerCase().endsWith('.zboard') ? UsageEvent.zboardShare : UsageEvent.export;

  @override
  Future<Result<void>> shareFile({
    required String path,
    required String mimeType,
    String? subject,
    Rect? origin,
  }) async {
    final result =
        await _inner.shareFile(path: path, mimeType: mimeType, subject: subject, origin: origin);
    if (result is Ok<void>) onEvent(_kind(path));
    return result;
  }

  @override
  Future<Result<String?>> saveFileAs({required String path, required String fileName}) async {
    final result = await _inner.saveFileAs(path: path, fileName: fileName);
    if (result is Ok<String?> && result.value != null) onEvent(_kind(fileName));
    return result;
  }
}
