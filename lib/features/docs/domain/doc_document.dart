import 'dart:convert';

import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';

/// Version of the Docs content JSON written by this app.
const int docsSchemaVersion = 1;

/// Most blocks (paragraphs, headings, images) in one document.
const int maxDocBlocks = 5000;

/// Most characters in one block.
const int maxBlockChars = 20000;

/// Smallest and largest share of the page width an image takes.
const double minImageFraction = 0.2;

/// See [minImageFraction].
const double maxImageFraction = 1;

/// What a block of a document is.
enum DocBlockKind {
  /// Body text.
  paragraph,

  /// Main heading.
  heading1,

  /// Second-level heading.
  heading2,

  /// Third-level heading.
  heading3,

  /// Indented quotation.
  quote,

  /// A picture (no text).
  image,

  /// Forces the next block onto a new page (no text).
  pageBreak,

  /// Table of contents built from the headings; its text is its title.
  toc,
}

/// Font size, in editor pixels, that [kind] is written with on screen.
double docFontSize(DocBlockKind kind) => switch (kind) {
      DocBlockKind.heading1 => 28,
      DocBlockKind.heading2 => 22,
      DocBlockKind.heading3 => 18,
      _ => 16,
    };

/// Font size, in points, that [kind] gets in exported files.
double docExportPoints(DocBlockKind kind) => switch (kind) {
      DocBlockKind.heading1 => 20,
      DocBlockKind.heading2 => 16,
      DocBlockKind.heading3 => 13,
      _ => 11,
    };

/// Whether text of [kind] is bold unless a run says otherwise.
bool docKindBold(DocBlockKind kind) =>
    kind == DocBlockKind.heading1 ||
    kind == DocBlockKind.heading2 ||
    kind == DocBlockKind.heading3;

/// Whether text of [kind] is italic unless a run says otherwise.
bool docKindItalic(DocBlockKind kind) => kind == DocBlockKind.quote;

/// A stand-in text element carrying what [kind] does by default, so the
/// shared run machinery (which resolves `null` overrides against an element)
/// can style document text.
CanvasElement docBaseElement(DocBlockKind kind) => CanvasElement(
      id: 'doc-base',
      kind: ElementKind.text,
      x: 0,
      y: 0,
      w: 1,
      h: 1,
      fontSize: docFontSize(kind),
      bold: docKindBold(kind),
      italic: docKindItalic(kind),
    );

/// One block of a document: a paragraph-like text with its own kind,
/// alignment and list style, or an image.
final class DocBlock {
  /// Creates a block.
  const DocBlock({
    required this.id,
    this.kind = DocBlockKind.paragraph,
    this.text = '',
    this.runs = const [],
    this.align = CanvasTextAlign.start,
    this.list = CanvasListStyle.none,
    this.assetId,
    this.aspect = 1.5,
    this.fraction = 1,
    this.lineSpacing,
    this.wrap = false,
  });

  /// Stable UUID.
  final String id;

  /// What the block is.
  final DocBlockKind kind;

  /// Text (never contains a line break: each paragraph is its own block).
  final String text;

  /// Per-character overrides (bold, italic, underline, strike).
  final List<StyleRun> runs;

  /// Alignment of the text, or placement of an image.
  final CanvasTextAlign align;

  /// List marker of the block.
  final CanvasListStyle list;

  /// Image asset (image blocks only).
  final String? assetId;

  /// Width over height of the image.
  final double aspect;

  /// Share of the page width the image takes.
  final double fraction;

  /// Line spacing of this paragraph, or null to follow the document's.
  final double? lineSpacing;

  /// Whether the text flows around the image (on the side [align] names;
  /// a centred image never wraps).
  final bool wrap;

  /// Whether this block is a picture.
  bool get isImage => kind == DocBlockKind.image;

  /// Whether this block is typed text (paragraph, heading or quote).
  bool get isText => !isImage && kind != DocBlockKind.pageBreak && kind != DocBlockKind.toc;

  /// Whether the text of the document flows around this image.
  bool get wraps => isImage && wrap && align != CanvasTextAlign.center;

  /// Copy with replaced fields.
  DocBlock copyWith({
    String? id,
    DocBlockKind? kind,
    String? text,
    List<StyleRun>? runs,
    CanvasTextAlign? align,
    CanvasListStyle? list,
    double? fraction,
    double? lineSpacing,
    bool clearLineSpacing = false,
    bool? wrap,
  }) =>
      DocBlock(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        text: text ?? this.text,
        runs: runs ?? this.runs,
        align: align ?? this.align,
        list: list ?? this.list,
        assetId: assetId,
        aspect: aspect,
        fraction: fraction ?? this.fraction,
        lineSpacing: clearLineSpacing ? null : (lineSpacing ?? this.lineSpacing),
        wrap: wrap ?? this.wrap,
      );

  /// JSON form.
  Map<String, Object?> toJson() => {
        'id': id,
        'k': kind.name,
        if (text.isNotEmpty) 't': text,
        if (runs.isNotEmpty) 'r': [for (final r in runs) r.toJson()],
        if (align != CanvasTextAlign.start) 'a': align.name,
        if (list != CanvasListStyle.none) 'l': list.name,
        if (assetId != null) 'as': assetId,
        if (isImage) 'ar': aspect,
        if (isImage) 'f': fraction,
        if (isImage && wrap) 'w': true,
        if (lineSpacing != null) 'ls': lineSpacing,
      };

  /// Parses a block, or null when it has no usable id.
  static DocBlock? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final kind = DocBlockKind.values.asNameMap()[raw['k']] ?? DocBlockKind.paragraph;
    var text = raw['t'] is String ? raw['t'] as String : '';
    // A block never holds line breaks; stray ones become spaces.
    text = text.replaceAll('\n', ' ').replaceAll('\r', '');
    if (text.length > maxBlockChars) text = text.substring(0, maxBlockChars);
    final runs = <StyleRun>[];
    final rawRuns = raw['r'];
    if (rawRuns is List) {
      for (final item in rawRuns) {
        final r = StyleRun.fromJson(item);
        if (r == null || r.start >= text.length || runs.length >= maxStyleRuns) continue;
        runs.add(r.end > text.length ? StyleRun(r.start, text.length, r.style) : r);
      }
    }
    final asset = raw['as'];
    final aspect = raw['ar'];
    final fraction = raw['f'];
    final spacing = raw['ls'];
    final hasText = kind != DocBlockKind.image && kind != DocBlockKind.pageBreak;
    return DocBlock(
      id: id,
      kind: kind,
      text: hasText ? text : '',
      runs: kind == DocBlockKind.toc || !hasText ? const [] : runs,
      wrap: kind == DocBlockKind.image && raw['w'] == true,
      lineSpacing: spacing is num && spacing >= 1 && spacing <= 3 ? spacing.toDouble() : null,
      align: CanvasTextAlign.values.asNameMap()[raw['a']] ?? CanvasTextAlign.start,
      list: CanvasListStyle.values.asNameMap()[raw['l']] ?? CanvasListStyle.none,
      assetId: asset is String && asset.isNotEmpty ? asset : null,
      aspect: aspect is num && aspect > 0.05 && aspect < 20 ? aspect.toDouble() : 1.5,
      fraction: fraction is num
          ? fraction.toDouble().clamp(minImageFraction, maxImageFraction)
          : 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocBlock &&
      other.id == id &&
      other.kind == kind &&
      other.text == text &&
      _sameRuns(other.runs, runs) &&
      other.align == align &&
      other.list == list &&
      other.assetId == assetId &&
      other.aspect == aspect &&
      other.fraction == fraction &&
      other.lineSpacing == lineSpacing &&
      other.wrap == wrap;

  @override
  int get hashCode => Object.hash(id, kind, text, Object.hashAll(runs), align, list, assetId, aspect, fraction, lineSpacing, wrap);
}

bool _sameRuns(List<StyleRun> a, List<StyleRun> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The whole content of a Docs project.
final class DocDocument {
  /// Creates a document; [blocks] must not be empty.
  const DocDocument({required this.blocks, this.settings = const DocSettings()});

  /// A document with one empty paragraph.
  factory DocDocument.blank(String firstBlockId) =>
      DocDocument(blocks: [DocBlock(id: firstBlockId)]);

  /// Blocks in reading order.
  final List<DocBlock> blocks;

  /// Page layout, header, footer and page numbers.
  final DocSettings settings;

  /// Copy with replaced [blocks] and/or [settings].
  DocDocument copyWith({List<DocBlock>? blocks, DocSettings? settings}) =>
      DocDocument(blocks: blocks ?? this.blocks, settings: settings ?? this.settings);

  /// Index of block [id], or -1.
  int indexOf(String id) => blocks.indexWhere((b) => b.id == id);

  /// Serializes to the versioned JSON stored in the database.
  String toJsonString() => jsonEncode({
        'schema_version': docsSchemaVersion,
        if (settings != const DocSettings()) 'settings': settings.toJson(),
        'blocks': [for (final b in blocks) b.toJson()],
      });

  /// Parses stored content. Empty / `{}` content (a new project) becomes one
  /// empty paragraph using [newId]. Corrupt or newer-schema content is an
  /// [Err] so callers refuse to overwrite it.
  static Result<DocDocument> parse(String source, String Function() newId) {
    final trimmed = source.trim();
    if (trimmed.isEmpty || trimmed == '{}') return Ok(DocDocument.blank(newId()));
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const Err(ContentFailure('content_corrupt'));
    }
    if (decoded is! Map) return const Err(ContentFailure('content_corrupt'));
    final version = decoded['schema_version'];
    if (version is int && version > docsSchemaVersion) {
      return const Err(ContentFailure('content_unsupported'));
    }
    final raw = decoded['blocks'];
    final blocks = <DocBlock>[];
    final seen = <String>{};
    if (raw is List) {
      for (final item in raw) {
        final b = DocBlock.fromJson(item);
        if (b != null && seen.add(b.id) && blocks.length < maxDocBlocks) blocks.add(b);
      }
    }
    if (blocks.isEmpty) blocks.add(DocBlock(id: newId()));
    return Ok(DocDocument(blocks: blocks, settings: DocSettings.fromJson(decoded['settings'])));
  }
}
