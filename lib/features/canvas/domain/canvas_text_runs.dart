/// Character attributes a part of a text can override.
enum TextAttr { bold, italic, underline, strike }

/// What a stretch of text overrides of its element's format. `null` means
/// "as the element"; `true`/`false` force the attribute on/off.
final class RunStyle {
  /// Creates a style.
  const RunStyle({
    this.bold,
    this.italic,
    this.underline,
    this.strike,
    this.size,
    this.color,
    this.highlight,
  });

  /// No overrides.
  static const RunStyle none = RunStyle();

  /// Bold override.
  final bool? bold;

  /// Italic override.
  final bool? italic;

  /// Underline override.
  final bool? underline;

  /// Strike-through override.
  final bool? strike;

  /// Font size override, in the units of the text's own format (points in
  /// documents).
  final double? size;

  /// Text color override (ARGB).
  final int? color;

  /// Background (marker pen) color (ARGB).
  final int? highlight;

  /// Whether nothing is overridden.
  bool get isEmpty =>
      bold == null &&
      italic == null &&
      underline == null &&
      strike == null &&
      size == null &&
      color == null &&
      highlight == null;

  /// Override of [a].
  bool? of(TextAttr a) => switch (a) {
        TextAttr.bold => bold,
        TextAttr.italic => italic,
        TextAttr.underline => underline,
        TextAttr.strike => strike,
      };

  /// Copy with [a] set to [value] (null clears the override).
  RunStyle withAttr(TextAttr a, bool? value) => RunStyle(
        bold: a == TextAttr.bold ? value : bold,
        italic: a == TextAttr.italic ? value : italic,
        underline: a == TextAttr.underline ? value : underline,
        strike: a == TextAttr.strike ? value : strike,
        size: size,
        color: color,
        highlight: highlight,
      );

  /// Copy with the size override set (null clears it).
  RunStyle withSize(double? value) => RunStyle(
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        size: value,
        color: color,
        highlight: highlight,
      );

  /// Copy with the text color override set (null clears it).
  RunStyle withColor(int? value) => RunStyle(
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        size: size,
        color: value,
        highlight: highlight,
      );

  /// Copy with the highlight color set (null clears it).
  RunStyle withHighlight(int? value) => RunStyle(
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        size: size,
        color: color,
        highlight: value,
      );

  @override
  bool operator ==(Object other) =>
      other is RunStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strike == strike &&
      other.size == size &&
      other.color == color &&
      other.highlight == highlight;

  @override
  int get hashCode => Object.hash(bold, italic, underline, strike, size, color, highlight);
}

/// A stretch `[start, end)` of the text with its own [style].
final class StyleRun {
  /// Creates a run.
  const StyleRun(this.start, this.end, this.style);

  /// First character (inclusive).
  final int start;

  /// End (exclusive).
  final int end;

  /// Overrides in this stretch (never empty in a stored list).
  final RunStyle style;

  /// JSON form: `{s, e, b?, i?, u?, k?, z?, c?, h?}`.
  Map<String, Object?> toJson() => {
        's': start,
        'e': end,
        if (style.bold != null) 'b': style.bold,
        if (style.italic != null) 'i': style.italic,
        if (style.underline != null) 'u': style.underline,
        if (style.strike != null) 'k': style.strike,
        if (style.size != null) 'z': style.size,
        if (style.color != null) 'c': style.color,
        if (style.highlight != null) 'h': style.highlight,
      };

  /// Parses a run, or null when it is unusable.
  static StyleRun? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final s = raw['s'];
    final e = raw['e'];
    if (s is! int || e is! int || s < 0 || e <= s) return null;
    bool? b(Object? v) => v is bool ? v : null;
    int? c(Object? v) => v is num && v.isFinite ? v.toInt() : null;
    final z = raw['z'];
    final style = RunStyle(
      bold: b(raw['b']),
      italic: b(raw['i']),
      underline: b(raw['u']),
      strike: b(raw['k']),
      size: z is num && z.isFinite && z >= 1 && z <= 1000 ? z.toDouble() : null,
      color: c(raw['c']),
      highlight: c(raw['h']),
    );
    return style.isEmpty ? null : StyleRun(s, e, style);
  }

  @override
  bool operator ==(Object other) =>
      other is StyleRun && other.start == start && other.end == end && other.style == style;

  @override
  int get hashCode => Object.hash(start, end, style);
}

/// Most runs kept for one text (a safety net for corrupt data).
const int maxStyleRuns = 2000;

/// One [RunStyle] per character of a text of [length] characters.
List<RunStyle> expandRuns(List<StyleRun> runs, int length) {
  final chars = List<RunStyle>.filled(length, RunStyle.none);
  for (final r in runs) {
    for (var i = r.start; i < r.end && i < length; i++) {
      chars[i] = r.style;
    }
  }
  return chars;
}

/// Merges adjacent equal characters into runs; characters without overrides
/// produce no run.
List<StyleRun> compressRuns(List<RunStyle> chars) {
  final out = <StyleRun>[];
  var i = 0;
  while (i < chars.length) {
    final style = chars[i];
    var j = i + 1;
    while (j < chars.length && chars[j] == style) {
      j++;
    }
    if (!style.isEmpty) out.add(StyleRun(i, j, style));
    i = j;
  }
  return out;
}

/// Carries per-character styles from [oldText] to [newText]. The changed
/// stretch is found by trimming the common start and end; text typed or
/// pasted there takes the style of the character before it.
List<RunStyle> remapStyles(List<RunStyle> old, String oldText, String newText) {
  if (oldText == newText) return old;
  final maxPrefix = oldText.length < newText.length ? oldText.length : newText.length;
  var prefix = 0;
  while (prefix < maxPrefix && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  final maxSuffix = maxPrefix - prefix;
  while (suffix < maxSuffix &&
      oldText.codeUnitAt(oldText.length - 1 - suffix) ==
          newText.codeUnitAt(newText.length - 1 - suffix)) {
    suffix++;
  }
  final inserted = newText.length - prefix - suffix;
  final fill = prefix > 0 && prefix <= old.length ? old[prefix - 1] : RunStyle.none;
  return [
    ...old.take(prefix),
    for (var i = 0; i < inserted; i++) fill,
    ...old.skip(old.length - suffix),
  ];
}

/// [runs] carried from [oldText] to [newText] (see [remapStyles]).
List<StyleRun> remapRuns(List<StyleRun> runs, String oldText, String newText) {
  if (runs.isEmpty || oldText == newText) return runs;
  return compressRuns(remapStyles(expandRuns(runs, oldText.length), oldText, newText));
}

/// [chars] with [attr] forced to [value] on `[start, end)`. An override equal
/// to what the element already does ([elementValue]) is dropped, so runs only
/// record real differences.
List<RunStyle> withAttrOnRange(
  List<RunStyle> chars,
  int start,
  int end,
  TextAttr attr,
  bool value, {
  required bool elementValue,
}) {
  final out = [...chars];
  final from = start < 0 ? 0 : start;
  final to = end > out.length ? out.length : end;
  for (var i = from; i < to; i++) {
    out[i] = out[i].withAttr(attr, value == elementValue ? null : value);
  }
  return out;
}

/// [chars] with every override of [attr] removed (the element decides again).
List<RunStyle> withoutAttr(List<RunStyle> chars, TextAttr attr) =>
    [for (final c in chars) c.of(attr) == null ? c : c.withAttr(attr, null)];

/// Whether [attr] is on for every character of `[start, end)`, given the
/// element-wide [elementValue]. An empty range is false.
bool attrOnRange(
  List<RunStyle> chars,
  int start,
  int end,
  TextAttr attr, {
  required bool elementValue,
}) {
  final from = start < 0 ? 0 : start;
  final to = end > chars.length ? chars.length : end;
  if (to <= from) return false;
  for (var i = from; i < to; i++) {
    if (!(chars[i].of(attr) ?? elementValue)) return false;
  }
  return true;
}

/// [chars] with [change] applied to every style of `[start, end)`.
List<RunStyle> mapRunStyles(
  List<RunStyle> chars,
  int start,
  int end,
  RunStyle Function(RunStyle style) change,
) {
  final out = [...chars];
  final from = start < 0 ? 0 : start;
  final to = end > out.length ? out.length : end;
  for (var i = from; i < to; i++) {
    out[i] = change(out[i]);
  }
  return out;
}

/// The one value [read] gives for every character of `[start, end)`, or null
/// when they differ (or the range is empty).
T? commonRunValue<T>(List<RunStyle> chars, int start, int end, T? Function(RunStyle style) read) {
  final from = start < 0 ? 0 : start;
  final to = end > chars.length ? chars.length : end;
  if (to <= from) return null;
  final first = read(chars[from]);
  for (var i = from + 1; i < to; i++) {
    if (read(chars[i]) != first) return null;
  }
  return first;
}
