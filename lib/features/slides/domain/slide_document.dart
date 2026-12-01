import 'dart:convert';

import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';

/// Version of the Slides content JSON written by this app.
const int slidesSchemaVersion = 1;

/// Logical page width; every slide is 16:9 and elements use these units.
const double slideWidth = 1920;

/// Logical page height.
const double slideHeight = 1080;

/// Most slides per presentation (placeholder: validate by measurement).
const int maxSlides = 100;

/// Most elements per slide.
const int maxSlideElements = 200;

/// Default slide background (ARGB).
const int defaultSlideBackground = 0xFFFFFFFF;

/// One slide: a background and elements ordered back to front.
final class Slide {
  /// Creates a slide.
  const Slide({
    required this.id,
    this.background = defaultSlideBackground,
    this.elements = const [],
  });

  /// Stable UUID.
  final String id;

  /// Background ARGB.
  final int background;

  /// Elements, last = topmost.
  final List<CanvasElement> elements;

  /// Returns a copy with replaced fields.
  Slide copyWith({int? background, List<CanvasElement>? elements}) => Slide(
        id: id,
        background: background ?? this.background,
        elements: elements ?? this.elements,
      );

  /// Topmost element at [x], [y] (slide units), or null.
  String? hitTest(double x, double y, {double tolerance = 8}) {
    for (var i = elements.length - 1; i >= 0; i--) {
      final e = elements[i];
      if (e.hitTest(Point2(x, y), tolerance)) return e.id;
    }
    return null;
  }

  /// JSON form.
  Map<String, Object?> toJson() => {
        'id': id,
        'background': background,
        'elements': [for (final e in elements) e.toJson()],
      };

  /// Parses one slide, or null when it has no usable id.
  static Slide? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final bg = raw['background'];
    final list = raw['elements'];
    final elements = <CanvasElement>[];
    final seen = <String>{};
    if (list is List) {
      for (final item in list) {
        final e = CanvasElement.fromJson(item);
        if (e != null && seen.add(e.id) && elements.length < maxSlideElements) {
          elements.add(e);
        }
      }
    }
    return Slide(
      id: id,
      background: bg is int ? bg : defaultSlideBackground,
      elements: elements,
    );
  }
}

/// The whole content of a Slides project.
final class SlideDocument {
  /// Creates a document; [slides] must not be empty.
  const SlideDocument({required this.slides});

  /// A document with one blank slide.
  factory SlideDocument.blank(String firstSlideId) =>
      SlideDocument(slides: [Slide(id: firstSlideId)]);

  /// Slides in presentation order.
  final List<Slide> slides;

  /// Returns a copy with replaced [slides].
  SlideDocument copyWith({required List<Slide> slides}) => SlideDocument(slides: slides);

  /// Serializes to the versioned JSON stored in the database.
  String toJsonString() => jsonEncode({
        'schema_version': slidesSchemaVersion,
        'slides': [for (final s in slides) s.toJson()],
      });

  /// Parses stored content. Empty / `{}` content (a new project) becomes one
  /// blank slide using [newId]. Corrupt or newer-schema content is an [Err] so
  /// callers refuse to overwrite it.
  static Result<SlideDocument> parse(String source, String Function() newId) {
    final trimmed = source.trim();
    if (trimmed.isEmpty || trimmed == '{}') return Ok(SlideDocument.blank(newId()));
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const Err(ContentFailure('content_corrupt'));
    }
    if (decoded is! Map) return const Err(ContentFailure('content_corrupt'));
    final version = decoded['schema_version'];
    if (version is int && version > slidesSchemaVersion) {
      return const Err(ContentFailure('content_unsupported'));
    }
    final raw = decoded['slides'];
    final slides = <Slide>[];
    final seen = <String>{};
    if (raw is List) {
      for (final item in raw) {
        final s = Slide.fromJson(item);
        if (s != null && seen.add(s.id) && slides.length < maxSlides) slides.add(s);
      }
    }
    if (slides.isEmpty) slides.add(Slide(id: newId()));
    return Ok(SlideDocument(slides: slides));
  }
}

/// [slides] with the one at [from] moved to index [to] (both clamped).
List<Slide> slidesMoved(List<Slide> slides, int from, int to) {
  if (from < 0 || from >= slides.length) return slides;
  final target = to.clamp(0, slides.length - 1);
  if (target == from) return slides;
  final copy = [...slides];
  final item = copy.removeAt(from);
  copy.insert(target, item);
  return copy;
}

/// A copy of [slide] with a new id and fresh element ids ([nextId]).
Slide slideDuplicated(Slide slide, String Function() nextId) => Slide(
      id: nextId(),
      background: slide.background,
      elements: [
        for (final e in slide.elements) e.copyWith(id: nextId(), clearGroup: true),
      ],
    );
