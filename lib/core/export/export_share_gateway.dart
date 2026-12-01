import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:zeroboard/core/utilities/result.dart';

/// Opens the system share sheet for a generated file (which is also how the
/// user saves it to Files, Drive, etc.). Injected so tests never touch the
/// platform.
abstract interface class ExportShareGateway {
  /// Shares the file at [path]. [origin] is where an iPad anchors its popover.
  Future<Result<void>> shareFile({
    required String path,
    required String mimeType,
    String? subject,
    Rect? origin,
  });

  /// Lets the user pick where to save a copy of the file at [path] and writes
  /// it there. Returns the chosen location, or null when the user cancelled.
  Future<Result<String?>> saveFileAs({required String path, required String fileName});
}

/// Real implementation backed by the platform share sheet.
class DeviceExportShareGateway implements ExportShareGateway {
  /// Creates the gateway.
  const DeviceExportShareGateway();

  @override
  Future<Result<void>> shareFile({
    required String path,
    required String mimeType,
    String? subject,
    Rect? origin,
  }) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: mimeType)],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      );
      return const Ok(null);
    } on Exception {
      return const Err(ExportFailure('export_failed'));
    }
  }

  @override
  Future<Result<String?>> saveFileAs({required String path, required String fileName}) async {
    try {
      final bytes = await File(path).readAsBytes();
      // On Android and iOS the picker writes the bytes itself; on desktop it
      // only returns the chosen path, so the file is written here.
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: fileName,
        fileName: fileName,
        bytes: bytes,
      );
      if (chosen == null) return const Ok(null);
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await File(chosen).writeAsBytes(bytes, flush: true);
      }
      return Ok(chosen);
    } on Exception {
      return const Err(ExportFailure('export_failed'));
    }
  }
}
