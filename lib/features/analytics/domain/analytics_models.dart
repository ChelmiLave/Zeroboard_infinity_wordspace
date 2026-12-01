import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_document.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';

/// What the user says they will use ZeroBoard for (asked once, optional).
enum UsageProfile { student, educator, designer, business }

/// Density bracket of a project (the set-grouping hierarchy of the warehouse
/// design): `(0]` empty, `(1..5]` minimalist, `(6..10]` standard,
/// `(11..20]` detailed, `(21..]` complex.
enum Density { empty, minimalist, standard, detailed, complex }

/// Three-level reading of the same count: simple, average or complex.
enum Complexity { simple, average, complex }

/// Density bracket of [elements].
Density densityOf(int elements) {
  if (elements <= 0) return Density.empty;
  if (elements <= 5) return Density.minimalist;
  if (elements <= 10) return Density.standard;
  if (elements <= 20) return Density.detailed;
  return Density.complex;
}

/// Simple (up to 10), average (11 to 20) or complex (more than 20).
Complexity complexityOf(int elements) {
  if (elements <= 10) return Complexity.simple;
  if (elements <= 20) return Complexity.average;
  return Complexity.complex;
}

/// Characters of text that count as one "element" in a document, so a page of
/// prose weighs like a page of shapes.
const int charsPerDocElement = 150;

/// Size of a project, measured without keeping any of its content.
final class ProjectMetrics {
  /// Creates metrics.
  const ProjectMetrics({required this.elements, required this.textChars, required this.images});

  /// Canvas and slides: shapes, texts, images and strokes. Documents: images
  /// plus one per [charsPerDocElement] characters.
  final int elements;

  /// Characters of text.
  final int textChars;

  /// Images.
  final int images;
}

/// Warehouse category of a project type.
String categoryOf(ProjectType type) => switch (type) {
      ProjectType.canvas => 'whiteboard',
      ProjectType.slides => 'presentation',
      ProjectType.document => 'document',
    };

/// Measures a project from its stored content; null when it cannot be read
/// (corrupt or from a newer app), which simply skips it.
ProjectMetrics? measureProject(ProjectType type, String contentJson) {
  switch (type) {
    case ProjectType.canvas:
      final r = CanvasDocument.parse(contentJson);
      return r is Ok<CanvasDocument> ? _ofElements(r.value.elements) : null;
    case ProjectType.slides:
      var n = 0, chars = 0, images = 0;
      final r = SlideDocument.parse(contentJson, () => 'x');
      if (r is! Ok<SlideDocument>) return null;
      for (final s in r.value.slides) {
        final m = _ofElements(s.elements);
        n += m.elements;
        chars += m.textChars;
        images += m.images;
      }
      return ProjectMetrics(elements: n, textChars: chars, images: images);
    case ProjectType.document:
      final r = DocDocument.parse(contentJson, () => 'x');
      if (r is! Ok<DocDocument>) return null;
      var chars = 0, images = 0;
      for (final b in r.value.blocks) {
        if (b.isImage) {
          images++;
        } else if (b.isText) {
          chars += b.text.trim().length;
        }
      }
      return ProjectMetrics(
        elements: images + (chars / charsPerDocElement).ceil(),
        textChars: chars,
        images: images,
      );
  }
}

ProjectMetrics _ofElements(List<CanvasElement> elements) {
  var chars = 0, images = 0;
  for (final e in elements) {
    if (e.kind == ElementKind.image) images++;
    if (e.hasText) chars += e.text.trim().length;
  }
  return ProjectMetrics(elements: elements.length, textChars: chars, images: images);
}
