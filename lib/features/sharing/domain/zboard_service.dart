import 'dart:typed_data';

import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sharing/domain/zboard_package.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';

/// Creates a new local project from a package. Throws on storage errors.
abstract interface class ProjectImportStore {
  /// Stores [package] as a new project (new id) and returns its title.
  Future<String> importProject(ZboardPackage package);
}

/// A `.zboard` ready to be written out.
typedef ZboardFile = ({String fileName, Uint8List bytes});

/// Turns projects into `.zboard` files and back. Importing always makes a new
/// project: it never overwrites one you already have.
class ZboardService {
  /// Creates the service.
  const ZboardService({required SyncLocalStore local, required ProjectImportStore imports})
      : _local = local,
        _imports = imports;

  final SyncLocalStore _local;
  final ProjectImportStore _imports;

  /// Packs project [projectId] with its images.
  Future<Result<ZboardFile>> export(String projectId) async {
    try {
      final snap = await _local.snapshot(projectId);
      if (snap == null) return const Err(NotFoundFailure());
      final assets = <String, List<int>>{};
      for (final a in snap.envelope.assets) {
        final bytes = await _local.assetBytes(a.id);
        if (bytes != null) assets[a.id] = bytes;
      }
      final package = ZboardPackage(envelope: snap.envelope, assets: assets);
      return Ok((fileName: zboardFileName(snap.envelope.title), bytes: package.encode()));
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }

  /// Opens a `.zboard` as a new project; returns its title.
  Future<Result<String>> import(List<int> bytes) async {
    final decoded = ZboardPackage.decode(bytes);
    switch (decoded) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        try {
          return Ok(await _imports.importProject(value));
        } on Exception catch (e) {
          return Err(StorageFailure(e));
        }
    }
  }
}
