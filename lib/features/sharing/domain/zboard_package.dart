import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';

/// Newest `.zboard` layout this app can read.
const int zboardFormat = 1;

/// Largest `.zboard` file the app opens, to protect memory.
const int zboardMaxBytes = 150 * 1024 * 1024;

/// A project plus its images, ready to be written to (or read from) a
/// `.zboard` file: gzip-compressed JSON, images as base64.
final class ZboardPackage {
  /// Creates a package.
  const ZboardPackage({required this.envelope, required this.assets});

  /// Project data.
  final SyncEnvelope envelope;

  /// Image bytes by asset id.
  final Map<String, List<int>> assets;

  /// Encodes the package.
  Uint8List encode() {
    final json = jsonEncode({
      'zboard': zboardFormat,
      'app': 'ZeroBoard',
      'project': envelope.toJson(),
      'assets': {for (final e in assets.entries) e.key: base64Encode(e.value)},
    });
    return Uint8List.fromList(gzip.encode(utf8.encode(json)));
  }

  /// Decodes [bytes]. Anything that is not a valid package is
  /// `package_invalid`; a newer layout is `package_newer`. Every image is
  /// checked against the checksum recorded for it.
  static Result<ZboardPackage> decode(List<int> bytes) {
    if (bytes.length > zboardMaxBytes) return const Err(PackageFailure('package_too_large'));
    try {
      final raw = bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b ? gzip.decode(bytes) : bytes;
      final j = jsonDecode(utf8.decode(raw));
      if (j is! Map) return const Err(PackageFailure('package_invalid'));
      final format = j['zboard'];
      if (format is! int) return const Err(PackageFailure('package_invalid'));
      if (format > zboardFormat) return const Err(PackageFailure('package_newer'));
      final envelope = SyncEnvelope.fromJson(j['project']);
      if (envelope is! Ok<SyncEnvelope>) {
        final code = (envelope as Err<SyncEnvelope>).failure.code;
        return Err(PackageFailure(code == 'sync_newer_format' ? 'package_newer' : 'package_invalid'));
      }
      final project = envelope.value;
      if (!project.hasKnownType) return const Err(PackageFailure('package_newer'));
      final rawAssets = j['assets'];
      final assets = <String, List<int>>{};
      if (rawAssets is Map) {
        for (final a in project.assets) {
          final encoded = rawAssets[a.id];
          if (encoded is! String) continue;
          final data = base64Decode(encoded);
          if (sha256.convert(data).toString() != a.checksum) {
            return const Err(PackageFailure('package_invalid'));
          }
          assets[a.id] = data;
        }
      }
      return Ok(ZboardPackage(envelope: project, assets: assets));
    } on FormatException {
      return const Err(PackageFailure('package_invalid'));
    } on ArgumentError {
      return const Err(PackageFailure('package_invalid'));
    }
  }
}

/// File name for a `.zboard` of a project called [title].
String zboardFileName(String title) {
  final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  final base = clean.isEmpty ? 'proyecto' : (clean.length > 60 ? clean.substring(0, 60) : clean);
  return '$base.zboard';
}
