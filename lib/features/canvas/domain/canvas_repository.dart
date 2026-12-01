import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';

/// Loads and saves the content of Canvas projects.
abstract interface class CanvasRepository {
  /// Loads the document of [projectId]. Corrupt or newer-schema content is an
  /// [Err] (and is left untouched on disk).
  Future<Result<CanvasDocument>> load(String projectId);

  /// Saves [document] and bumps the project's revision and modification date.
  Future<Result<void>> save(String projectId, CanvasDocument document);
}
