import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';

/// Loads and saves the content of Slides projects.
abstract interface class SlidesRepository {
  /// Loads the deck of [projectId]. Corrupt or newer-schema content is an
  /// [Err] (and is left untouched on disk).
  Future<Result<SlideDocument>> load(String projectId);

  /// Saves [document] and bumps the project's revision and modification date.
  Future<Result<void>> save(String projectId, SlideDocument document);
}
