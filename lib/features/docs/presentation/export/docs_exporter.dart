import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/image_kind.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/export/doc_pdf_writer.dart';
import 'package:zeroboard/features/docs/export/docx_writer.dart';

/// File formats a document can be exported to.
enum DocExportFormat {
  /// Text PDF (A4, selectable text).
  pdf('pdf', 'application/pdf'),

  /// Editable Word file.
  docx(
    'docx',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  );

  const DocExportFormat(this.extension, this.mimeType);

  /// File extension without the dot.
  final String extension;

  /// MIME type for sharing.
  final String mimeType;
}

/// File name for exporting a document called [title] as [format]: characters
/// invalid in file names become `_`; an empty title becomes "document".
String docExportFileName(String title, DocExportFormat format) {
  var base = title.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_').trim();
  if (base.length > 60) base = base.substring(0, 60).trim();
  base = base.replaceAll(RegExp(r'^\.+'), '');
  if (base.isEmpty) base = 'document';
  return '$base.${format.extension}';
}

/// Everything needed to export a document: a snapshot, the project is never
/// touched.
@immutable
class DocExportJob {
  /// Creates a job.
  const DocExportJob({required this.title, required this.doc, required this.format});

  /// Project title (file name and file metadata).
  final String title;

  /// Content to export.
  final DocDocument doc;

  /// Output format.
  final DocExportFormat format;
}

/// A finished export.
class DocExportedFile {
  /// Creates the result.
  const DocExportedFile({required this.path, required this.format, required this.sizeBytes});

  /// Absolute path of the file.
  final String path;

  /// Format written.
  final DocExportFormat format;

  /// File size in bytes.
  final int sizeBytes;
}

/// Exports documents to a file. An interface so widget tests can fake it.
abstract interface class DocsExportService {
  /// Builds [job] and writes the file; [onProgress] gets 0..1.
  Future<Result<DocExportedFile>> export(DocExportJob job, {void Function(double)? onProgress});
}

/// Builds the files in memory and writes them through an [ExportFileStore].
class DocsExporter implements DocsExportService {
  /// Creates the exporter; [assetPath] resolves image asset ids to files.
  const DocsExporter(this._files, {Future<String?> Function(String assetId)? assetPath})
      : _assetPath = assetPath;

  final ExportFileStore _files;
  final Future<String?> Function(String assetId)? _assetPath;

  @override
  Future<Result<DocExportedFile>> export(
    DocExportJob job, {
    void Function(double)? onProgress,
  }) async {
    try {
      onProgress?.call(0.05);
      final images = await _images(job);
      onProgress?.call(0.5);
      final Uint8List bytes = switch (job.format) {
        DocExportFormat.docx => buildDocx(title: job.title, doc: job.doc, images: images),
        DocExportFormat.pdf => await buildDocPdf(title: job.title, doc: job.doc, images: images),
      };
      onProgress?.call(0.9);
      final written = await _files.write(docExportFileName(job.title, job.format), bytes);
      switch (written) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          onProgress?.call(1);
          return Ok(DocExportedFile(path: value, format: job.format, sizeBytes: bytes.length));
      }
    } on Exception {
      return const Err(ExportFailure('export_failed'));
    } on Error {
      return const Err(ExportFailure('export_failed'));
    }
  }

  /// The images of the document that can be read, in a format the file
  /// holds: PDF takes PNG and JPEG, DOCX also GIF; anything else is converted
  /// to PNG.
  Future<Map<String, DocImage>> _images(DocExportJob job) async {
    final resolve = _assetPath;
    if (resolve == null) return const {};
    final out = <String, DocImage>{};
    for (final b in job.doc.blocks) {
      final id = b.assetId;
      if (!b.isImage || id == null || out.containsKey(id)) continue;
      final image = await _load(resolve, id, allowGif: job.format == DocExportFormat.docx);
      if (image != null) out[id] = image;
    }
    return out;
  }

  Future<DocImage?> _load(
    Future<String?> Function(String assetId) resolve,
    String assetId, {
    required bool allowGif,
  }) async {
    final path = await resolve(assetId);
    if (path == null) return null;
    try {
      final bytes = await File(path).readAsBytes();
      final kind = sniffImageKind(bytes);
      if (kind == 'png' || kind == 'jpeg' || (kind == 'gif' && allowGif)) {
        return DocImage(kind!, bytes);
      }
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      return DocImage('png', Uint8List.fromList(img.encodePng(decoded)));
    } on Exception {
      return null;
    }
  }
}
