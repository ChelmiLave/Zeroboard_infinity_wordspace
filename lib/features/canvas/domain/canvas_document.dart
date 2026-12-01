import 'dart:convert';

import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

/// Version of the Canvas content JSON written by this app.
const int canvasSchemaVersion = 1;

/// Placeholder element limit per canvas (PRD D-07: validate by measurement).
const int maxCanvasElements = 2000;

/// The whole content of a Canvas project. Elements are ordered back to front.
final class CanvasDocument {
  /// Creates a document.
  const CanvasDocument({
    this.elements = const [],
    this.viewport = const CanvasViewport(),
  });

  /// Elements, last = topmost.
  final List<CanvasElement> elements;

  /// Last pan/zoom, restored when reopening.
  final CanvasViewport viewport;

  /// Returns a copy with replaced fields.
  CanvasDocument copyWith({
    List<CanvasElement>? elements,
    CanvasViewport? viewport,
  }) =>
      CanvasDocument(
        elements: elements ?? this.elements,
        viewport: viewport ?? this.viewport,
      );

  /// Element with [id], or null.
  CanvasElement? byId(String? id) {
    if (id == null) return null;
    for (final e in elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Ids of the notes referenced by this canvas (distinct).
  Set<String> get noteIds => {
        for (final e in elements)
          if (e.kind == ElementKind.noteRef && e.noteId != null) e.noteId!,
      };

  /// Topmost element hit at [p], or null.
  String? hitTest(Point2 p, {double tolerance = 6}) {
    for (var i = elements.length - 1; i >= 0; i--) {
      if (elements[i].hitTest(p, tolerance)) return elements[i].id;
    }
    return null;
  }

  /// Serializes to the versioned JSON stored in the database.
  String toJsonString() => jsonEncode({
        'schema_version': canvasSchemaVersion,
        'viewport': {
          'scale': viewport.scale,
          'dx': viewport.dx,
          'dy': viewport.dy,
        },
        'elements': [for (final e in elements) e.toJson()],
      });

  /// Parses stored content. Empty / `{}` content is an empty canvas. Content
  /// from a newer schema or that is not valid JSON is an [Err] so callers can
  /// refuse to overwrite it.
  static Result<CanvasDocument> parse(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty || trimmed == '{}') return const Ok(CanvasDocument());
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const Err(ContentFailure('content_corrupt'));
    }
    if (decoded is! Map) return const Err(ContentFailure('content_corrupt'));
    final version = decoded['schema_version'];
    if (version is int && version > canvasSchemaVersion) {
      return const Err(ContentFailure('content_unsupported'));
    }
    final rawElements = decoded['elements'];
    final elements = <CanvasElement>[];
    final seen = <String>{};
    if (rawElements is List) {
      for (final raw in rawElements) {
        final e = CanvasElement.fromJson(raw);
        if (e != null && seen.add(e.id)) elements.add(e);
      }
    }
    return Ok(CanvasDocument(elements: elements, viewport: _viewport(decoded['viewport'])));
  }

  static CanvasViewport _viewport(Object? raw) {
    if (raw is! Map) return const CanvasViewport();
    double d(Object? v, double fallback) =>
        (v is num && v.toDouble().isFinite) ? v.toDouble() : fallback;
    final scale = d(raw['scale'], 1)
        .clamp(CanvasViewport.minScale, CanvasViewport.maxScale)
        .toDouble();
    return CanvasViewport(scale: scale, dx: d(raw['dx'], 0), dy: d(raw['dy'], 0));
  }
}
