import 'dart:math' as math;

import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/canvas_shapes.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';

/// Kinds of canvas elements. `noteRef` shows a note from Notes by id (never a
/// copy); `image` shows a stored asset by id; `pen` is a freehand stroke
/// (optionally ending in an arrow head). The shapes from `rectangle` to
/// `hexagon` can carry a label (`text`), so they work as flowchart symbols.
enum ElementKind {
  text,
  rectangle,
  ellipse,
  line,
  sticky,
  image,
  noteRef,
  pen,
  roundedRect,
  diamond,
  parallelogram,
  triangle,
  hexagon,
}

/// Most numbers (x, y pairs flattened) a freehand stroke may keep.
const int maxStrokeValues = 4000;

/// Horizontal text alignment (direction-neutral).
enum CanvasTextAlign { start, center, end, justify }

/// Default ink color (ARGB).
const int defaultInkColor = 0xFF172033;

/// An element in world coordinates. For boxes, `(x, y)` is the top-left and
/// `w`/`h` are positive. For lines, `(x, y)` is the start and `(x + w, y + h)`
/// the end, so `w`/`h` may be negative. A `pen` stroke keeps its points
/// normalized to the box (0..1), so moving/resizing the box moves/scales it.
final class CanvasElement {
  /// Creates an element.
  const CanvasElement({
    required this.id,
    required this.kind,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.fill,
    this.stroke = defaultInkColor,
    this.strokeWidth = 2,
    this.text = '',
    this.fontSize = 20,
    this.textColor = defaultInkColor,
    this.textAlign = CanvasTextAlign.start,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.listStyle = CanvasListStyle.none,
    this.lineLists = const [],
    this.runs = const [],
    this.assetId,
    this.noteId,
    this.points = const [],
    this.arrowHead = false,
    this.groupId,
    this.rotation = 0,
  });

  /// Stable UUID.
  final String id;

  /// Element kind.
  final ElementKind kind;

  /// World x.
  final double x;

  /// World y.
  final double y;

  /// Width (or line delta x).
  final double w;

  /// Height (or line delta y).
  final double h;

  /// Fill ARGB, or null for no fill (rectangle/ellipse).
  final int? fill;

  /// Border / line ARGB.
  final int stroke;

  /// Border / line width in world units.
  final double strokeWidth;

  /// Text content (text kind).
  final String text;

  /// Font size in world units (text kind).
  final double fontSize;

  /// Text ARGB (text kind).
  final int textColor;

  /// Text alignment (text kind).
  final CanvasTextAlign textAlign;

  /// Bold text.
  final bool bold;

  /// Italic text.
  final bool italic;

  /// Underlined text.
  final bool underline;

  /// Struck-through text.
  final bool strike;

  /// Marker drawn before each paragraph.
  final CanvasListStyle listStyle;

  /// List style of each line when lines differ (index = line of [text]); empty
  /// means every line follows [listStyle]. Missing entries mean no list.
  final List<CanvasListStyle> lineLists;

  /// Parts of the text that differ from the element's format (selection
  /// formatting), sorted and non-overlapping.
  final List<StyleRun> runs;

  /// Asset id (image kind).
  final String? assetId;

  /// Referenced note id (noteRef kind).
  final String? noteId;

  /// Stroke points as `[x0, y0, x1, y1, ...]`, each normalized to the box
  /// (pen kind).
  final List<double> points;

  /// Whether the stroke or line ends in an arrow head (pen and line kinds).
  final bool arrowHead;

  /// Id shared by the elements of one group, or null when ungrouped.
  final String? groupId;

  /// Clockwise turn around the center of the box, in degrees (0 to 360).
  /// Lines and strokes are never rotated this way (their points already are
  /// free).
  final double rotation;

  /// Whether this element can be turned with [rotation].
  bool get canRotate => !isLine && kind != ElementKind.pen;

  /// Center of the box (before any rotation, which turns around it).
  Point2 get center => Point2(x + w / 2, y + h / 2);

  /// [p] (world) turned back by [rotation] around the center: where it falls
  /// in the element's own, unrotated frame.
  Point2 toLocal(Point2 p) => rotation == 0 || !canRotate ? p : _turn(p, center, -rotation);

  /// A point of the element's own frame as it appears in the world.
  Point2 toWorld(Point2 local) => rotation == 0 || !canRotate ? local : _turn(local, center, rotation);

  static Point2 _turn(Point2 p, Point2 around, double degrees) {
    final a = degrees * math.pi / 180;
    final c = math.cos(a);
    final s = math.sin(a);
    final dx = p.x - around.x;
    final dy = p.y - around.y;
    return Point2(around.x + dx * c - dy * s, around.y + dx * s + dy * c);
  }

  /// Whether this element is a line.
  bool get isLine => kind == ElementKind.line;

  /// Whether this is a closed shape (flowchart symbol) that can hold a label.
  bool get isShape =>
      kind == ElementKind.rectangle ||
      kind == ElementKind.roundedRect ||
      kind == ElementKind.ellipse ||
      kind == ElementKind.diamond ||
      kind == ElementKind.parallelogram ||
      kind == ElementKind.triangle ||
      kind == ElementKind.hexagon;

  /// Whether the user can type text into this element.
  bool get hasText => isShape || kind == ElementKind.text || kind == ElementKind.sticky;

  /// Normalized bounding box (never inverted).
  Rect2 get bounds => Rect2(
        math.min(x, x + w),
        math.min(y, y + h),
        math.max(x, x + w),
        math.max(y, y + h),
      );

  /// Stroke points in world coordinates (pen kind; empty otherwise).
  List<Point2> get worldPoints => [
        for (var i = 0; i + 1 < points.length; i += 2)
          Point2(x + points[i] * w, y + points[i + 1] * h),
      ];

  /// Whether [p] hits this element within [tolerance] world units.
  bool hitTest(Point2 point, double tolerance) {
    final p = toLocal(point);
    switch (kind) {
      case ElementKind.pen:
        return _distanceToStroke(p) <= tolerance + strokeWidth / 2;
      case ElementKind.line:
        return _distanceToSegment(p) <= tolerance + strokeWidth / 2;
      case ElementKind.ellipse:
        final b = bounds;
        final rx = b.width / 2 + tolerance;
        final ry = b.height / 2 + tolerance;
        if (rx <= 0 || ry <= 0) return false;
        final nx = (p.x - (b.left + b.right) / 2) / rx;
        final ny = (p.y - (b.top + b.bottom) / 2) / ry;
        return nx * nx + ny * ny <= 1;
      case ElementKind.diamond:
      case ElementKind.parallelogram:
      case ElementKind.triangle:
      case ElementKind.hexagon:
        final outline = shapeOutline(this)!;
        return pointInPolygon(p, outline) || distanceToOutline(p, outline) <= tolerance;
      case ElementKind.rectangle:
      case ElementKind.roundedRect:
      case ElementKind.text:
      case ElementKind.sticky:
      case ElementKind.image:
      case ElementKind.noteRef:
        return bounds.inflate(tolerance).contains(p);
    }
  }

  double _distanceToStroke(Point2 p) {
    final pts = worldPoints;
    if (pts.isEmpty) return double.infinity;
    if (pts.length == 1) return distanceBetween(p, pts.first);
    var best = double.infinity;
    for (var i = 0; i + 1 < pts.length; i++) {
      best = math.min(best, distanceToSegment(p, pts[i], pts[i + 1]));
    }
    return best;
  }

  double _distanceToSegment(Point2 p) {
    final ax = x;
    final ay = y;
    final bx = x + w;
    final by = y + h;
    final dx = bx - ax;
    final dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) {
      return math.sqrt((p.x - ax) * (p.x - ax) + (p.y - ay) * (p.y - ay));
    }
    final t = math.max(0, math.min(1, ((p.x - ax) * dx + (p.y - ay) * dy) / lenSq));
    final px = ax + t * dx;
    final py = ay + t * dy;
    return math.sqrt((p.x - px) * (p.x - px) + (p.y - py) * (p.y - py));
  }

  /// Returns a copy with the given fields replaced ([clearFill] removes fill).
  CanvasElement copyWith({
    String? id,
    double? x,
    double? y,
    double? w,
    double? h,
    int? fill,
    bool clearFill = false,
    int? stroke,
    double? strokeWidth,
    String? text,
    double? fontSize,
    int? textColor,
    CanvasTextAlign? textAlign,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    CanvasListStyle? listStyle,
    List<CanvasListStyle>? lineLists,
    List<StyleRun>? runs,
    String? assetId,
    String? noteId,
    List<double>? points,
    bool? arrowHead,
    String? groupId,
    bool clearGroup = false,
    double? rotation,
  }) =>
      CanvasElement(
        id: id ?? this.id,
        kind: kind,
        x: x ?? this.x,
        y: y ?? this.y,
        w: w ?? this.w,
        h: h ?? this.h,
        fill: clearFill ? null : (fill ?? this.fill),
        stroke: stroke ?? this.stroke,
        strokeWidth: strokeWidth ?? this.strokeWidth,
        text: text ?? this.text,
        fontSize: fontSize ?? this.fontSize,
        textColor: textColor ?? this.textColor,
        textAlign: textAlign ?? this.textAlign,
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        underline: underline ?? this.underline,
        strike: strike ?? this.strike,
        listStyle: listStyle ?? this.listStyle,
        // Setting a whole-text list style replaces per-line styles; new text
        // keeps the style of the lines that stayed.
        lineLists: lineLists ??
            (listStyle != null || text == null
                ? (listStyle != null ? const [] : this.lineLists)
                : remapLineLists(this.lineLists, this.text, text)),
        // New text without explicit runs keeps the formatting of what stayed.
        runs: runs ?? (text == null ? this.runs : remapRuns(this.runs, this.text, text)),
        assetId: assetId ?? this.assetId,
        noteId: noteId ?? this.noteId,
        points: points ?? this.points,
        arrowHead: arrowHead ?? this.arrowHead,
        groupId: clearGroup ? null : (groupId ?? this.groupId),
        rotation: rotation ?? this.rotation,
      );

  /// JSON form stored in `project_content.content_json`.
  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'fill': fill,
        'stroke': stroke,
        'strokeWidth': strokeWidth,
        'text': text,
        'fontSize': fontSize,
        'textColor': textColor,
        'textAlign': textAlign.name,
        // Marks content written by versions where shape labels were always
        // centered (see fromJson).
        'tv': 2,
        if (bold) 'bold': true,
        if (italic) 'italic': true,
        if (underline) 'underline': true,
        if (strike) 'strike': true,
        if (listStyle != CanvasListStyle.none) 'list': listStyle.name,
        if (lineLists.isNotEmpty) 'lines': [for (final l in lineLists) l.name],
        if (runs.isNotEmpty) 'runs': [for (final r in runs) r.toJson()],
        'assetId': assetId,
        'noteId': noteId,
        if (points.isNotEmpty) 'points': points,
        if (arrowHead) 'arrowHead': true,
        if (groupId != null) 'groupId': groupId,
        if (rotation != 0) 'rot': rotation,
      };

  /// Parses an element; returns null when it is unusable (unknown kind,
  /// missing id). Total: never throws.
  static CanvasElement? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final kind = ElementKind.values.asNameMap()[raw['kind']];
    if (id is! String || id.isEmpty || kind == null) return null;
    double d(Object? v, double fallback) {
      if (v is! num) return fallback;
      final value = v.toDouble();
      return value.isFinite ? value : fallback;
    }

    int? i(Object? v) => v is int ? v : (v is num ? v.toInt() : null);
    final text = raw['text'];
    final assetId = raw['assetId'];
    final noteId = raw['noteId'];
    final groupId = raw['groupId'];
    return CanvasElement(
      id: id,
      kind: kind,
      x: d(raw['x'], 0),
      y: d(raw['y'], 0),
      w: d(raw['w'], 0),
      h: d(raw['h'], 0),
      fill: i(raw['fill']),
      stroke: i(raw['stroke']) ?? defaultInkColor,
      strokeWidth: d(raw['strokeWidth'], 2),
      text: text is String ? text : '',
      fontSize: d(raw['fontSize'], 20),
      textColor: i(raw['textColor']) ?? defaultInkColor,
      textAlign: _parseAlign(raw, kind),
      bold: raw['bold'] == true,
      italic: raw['italic'] == true,
      underline: raw['underline'] == true,
      strike: raw['strike'] == true,
      listStyle: CanvasListStyle.values.asNameMap()[raw['list']] ?? CanvasListStyle.none,
      lineLists: _parseLines(raw['lines']),
      runs: _parseRuns(raw['runs'], text is String ? text.length : 0),
      assetId: assetId is String && assetId.isNotEmpty ? assetId : null,
      noteId: noteId is String && noteId.isNotEmpty ? noteId : null,
      points: kind == ElementKind.pen ? _parsePoints(raw['points']) : const [],
      arrowHead: (kind == ElementKind.pen || kind == ElementKind.line) && raw['arrowHead'] == true,
      groupId: groupId is String && groupId.isNotEmpty ? groupId : null,
      rotation: _normalizedTurn(d(raw['rot'], 0)),
    );
  }

  /// [degrees] brought into 0 (included) to 360.
  static double _normalizedTurn(double degrees) {
    final r = degrees % 360;
    return r < 0 ? r + 360 : r;
  }

  /// Per-line list styles of [raw], ignoring unknown names.
  static List<CanvasListStyle> _parseLines(Object? raw) {
    if (raw is! List || raw.isEmpty) return const [];
    final names = CanvasListStyle.values.asNameMap();
    final out = [
      for (final item in raw.take(maxTextLines)) names[item] ?? CanvasListStyle.none,
    ];
    return trimmedLists(out);
  }

  /// Valid runs of [raw]: inside the text, sorted, without overlaps.
  static List<StyleRun> _parseRuns(Object? raw, int length) {
    if (raw is! List || length == 0) return const [];
    final out = <StyleRun>[];
    var last = 0;
    for (final item in raw) {
      final r = StyleRun.fromJson(item);
      if (r == null || r.start < last || r.start >= length) continue;
      final end = r.end > length ? length : r.end;
      out.add(StyleRun(r.start, end, r.style));
      last = end;
      if (out.length >= maxStyleRuns) break;
    }
    return out;
  }

  /// Text alignment. Shape labels written before `tv` 2 were always centered
  /// whatever their stored alignment, so they keep reading as centered.
  static CanvasTextAlign _parseAlign(Map<Object?, Object?> raw, ElementKind kind) {
    final align =
        CanvasTextAlign.values.asNameMap()[raw['textAlign']] ?? CanvasTextAlign.start;
    final legacyShape = raw['tv'] == null && _shapeKinds.contains(kind);
    return legacyShape && align == CanvasTextAlign.start ? CanvasTextAlign.center : align;
  }

  static const Set<ElementKind> _shapeKinds = {
    ElementKind.rectangle,
    ElementKind.roundedRect,
    ElementKind.ellipse,
    ElementKind.diamond,
    ElementKind.parallelogram,
    ElementKind.triangle,
    ElementKind.hexagon,
  };

  /// Keeps only finite numbers, an even count and at most [maxStrokeValues].
  static List<double> _parsePoints(Object? raw) {
    if (raw is! List) return const [];
    final out = <double>[];
    for (final v in raw) {
      if (v is! num || !v.toDouble().isFinite) return const [];
      out.add(v.toDouble());
      if (out.length >= maxStrokeValues) break;
    }
    if (out.length.isOdd) out.removeLast();
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is CanvasElement &&
      other.id == id &&
      other.kind == kind &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.strokeWidth == strokeWidth &&
      other.text == text &&
      other.fontSize == fontSize &&
      other.textColor == textColor &&
      other.textAlign == textAlign &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strike == strike &&
      other.listStyle == listStyle &&
      _sameLists(other.lineLists, lineLists) &&
      _sameRuns(other.runs, runs) &&
      other.assetId == assetId &&
      other.noteId == noteId &&
      other.arrowHead == arrowHead &&
      other.groupId == groupId &&
      other.rotation == rotation &&
      _sameNumbers(other.points, points);

  static bool _sameLists(List<CanvasListStyle> a, List<CanvasListStyle> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameRuns(List<StyleRun> a, List<StyleRun> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameNumbers(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
        id, kind, x, y, w, h, fill, stroke, strokeWidth, text, fontSize,
        textColor, textAlign, bold, italic, underline, strike, listStyle,
        Object.hashAll(lineLists), Object.hashAll(runs), assetId, noteId, arrowHead, groupId, rotation, Object.hashAll(points),
      ]);
}
