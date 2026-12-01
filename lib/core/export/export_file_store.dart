import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:zeroboard/core/utilities/result.dart';

/// Where finished exports are written. Injected so tests never touch the disk.
abstract interface class ExportFileStore {
  /// Writes [bytes] as [fileName] and returns the absolute path. A file is
  /// only visible once complete. Fails with [ExportFailure] (`export_no_space`
  /// when the device is full).
  Future<Result<String>> write(String fileName, Uint8List bytes);
}

/// Writes into the app's temporary folder; the share sheet then lets the user
/// save the file wherever they want (Files, Drive, another app...).
class TempExportFileStore implements ExportFileStore {
  /// Creates the store; [baseDirectory] defaults to the platform temp folder.
  const TempExportFileStore({Future<Directory> Function()? baseDirectory})
      : _baseDirectory = baseDirectory ?? getTemporaryDirectory;

  final Future<Directory> Function() _baseDirectory;

  /// Error numbers meaning "no space left": ENOSPC (POSIX) and
  /// ERROR_DISK_FULL (Windows).
  static const Set<int> _noSpaceCodes = {28, 112};

  @override
  Future<Result<String>> write(String fileName, Uint8List bytes) async {
    try {
      final base = await _baseDirectory();
      final dir = await Directory('${base.path}${Platform.pathSeparator}zeroboard_exports')
          .create(recursive: true);
      final target = '${dir.path}${Platform.pathSeparator}$fileName';
      final partial = File('$target.part');
      try {
        await partial.writeAsBytes(bytes, flush: true);
        await partial.rename(target);
      } on FileSystemException {
        // Do not leave half-written files behind.
        if (partial.existsSync()) partial.deleteSync();
        rethrow;
      }
      return Ok(target);
    } on FileSystemException catch (e) {
      final code = _noSpaceCodes.contains(e.osError?.errorCode)
          ? 'export_no_space'
          : 'export_failed';
      return Err(ExportFailure(code));
    }
  }
}
