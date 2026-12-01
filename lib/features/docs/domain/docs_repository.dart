import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';

/// Loads and saves the content of Docs projects.
abstract interface class DocsRepository {
  /// Loads the document of [projectId]. Corrupt or newer-schema content is an
  /// [Err] (and is left untouched on disk).
  Future<Result<DocDocument>> load(String projectId);

  /// Saves [document] and bumps the project's revision and modification date.
  Future<Result<void>> save(String projectId, DocDocument document);
}
