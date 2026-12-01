import 'package:zeroboard/features/canvas/domain/canvas_element.dart';

/// How the paragraphs (lines) of a text are marked.
enum CanvasListStyle {
  /// Plain paragraphs.
  none,

  /// • bullets.
  bullet,

  /// – dashes.
  dash,

  /// ➤ arrows.
  arrow,

  /// ✓ check marks.
  check,

  /// 1. 2. 3. numbers.
  numbered,

  /// a. b. c. letters.
  lettered,

  /// i. ii. iii. roman numerals.
  roman,
}

/// Paragraphs of [text]: one per line.
List<String> textParagraphs(String text) => text.split('\n');

/// Marker drawn before the paragraph numbered [position] (1-based) in a list
/// of [style]. Empty for [CanvasListStyle.none].
String listMarker(CanvasListStyle style, int position) => switch (style) {
      CanvasListStyle.none => '',
      CanvasListStyle.bullet => '•',
      CanvasListStyle.dash => '–',
      CanvasListStyle.arrow => '➤',
      CanvasListStyle.check => '✓',
      CanvasListStyle.numbered => '$position.',
      CanvasListStyle.lettered => '${letterNumeral(position)}.',
      CanvasListStyle.roman => '${romanNumeral(position)}.',
    };

/// Markers for every paragraph of [paragraphs]: blank lines get no marker and
/// do not use up a number, so a list keeps counting across empty lines.
List<String> listMarkers(CanvasListStyle style, List<String> paragraphs) {
  var n = 0;
  return [
    for (final p in paragraphs)
      if (style == CanvasListStyle.none || p.trim().isEmpty) '' else listMarker(style, ++n),
  ];
}

/// a, b, ... z, aa, ab, ... for [n] >= 1 (spreadsheet-column style).
String letterNumeral(int n) {
  if (n < 1) return '';
  var rest = n;
  final out = StringBuffer();
  final letters = <String>[];
  while (rest > 0) {
    rest -= 1;
    letters.add(String.fromCharCode(0x61 + rest % 26));
    rest ~/= 26;
  }
  for (final c in letters.reversed) {
    out.write(c);
  }
  return out.toString();
}

/// Lowercase roman numeral of [n] for 1..3999; plain digits outside that range.
String romanNumeral(int n) {
  if (n < 1 || n > 3999) return '$n';
  const table = <(int, String)>[
    (1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), (90, 'xc'),
    (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'), (4, 'iv'), (1, 'i'),
  ];
  var rest = n;
  final out = StringBuffer();
  for (final (value, symbol) in table) {
    while (rest >= value) {
      out.write(symbol);
      rest -= value;
    }
  }
  return out.toString();
}

/// Most lines a text keeps a per-line list style for.
const int maxTextLines = 2000;

/// List style of each of the [lineCount] lines of [e]: the per-line styles
/// when the element has them, otherwise its whole-text style.
List<CanvasListStyle> lineListStyles(CanvasElement e, int lineCount) => [
      for (var i = 0; i < lineCount; i++)
        e.lineLists.isEmpty
            ? e.listStyle
            : (i < e.lineLists.length ? e.lineLists[i] : CanvasListStyle.none),
    ];

/// Markers for the lines of [paragraphs] given each line's [styles]. Blank
/// lines get no marker and are transparent for numbering; a line without a
/// list, or with another list style, restarts the count.
List<String> lineMarkers(List<CanvasListStyle> styles, List<String> paragraphs) {
  final out = <String>[];
  var n = 0;
  var prev = CanvasListStyle.none;
  for (var i = 0; i < paragraphs.length; i++) {
    final style = i < styles.length ? styles[i] : CanvasListStyle.none;
    if (paragraphs[i].trim().isEmpty) {
      out.add('');
      continue;
    }
    if (style == CanvasListStyle.none) {
      prev = CanvasListStyle.none;
      n = 0;
      out.add('');
      continue;
    }
    if (style != prev) n = 0;
    n++;
    prev = style;
    out.add(listMarker(style, n));
  }
  return out;
}

/// Carries per-line list styles from [oldText] to [newText]. Lines that
/// stayed keep their style; new lines take the style of the line they came
/// from (so pressing Enter in a list continues the list).
List<CanvasListStyle> remapLineLists(
  List<CanvasListStyle> old,
  String oldText,
  String newText,
) {
  if (old.isEmpty || oldText == newText) return old;
  final a = oldText.split('\n');
  final b = newText.split('\n');
  final limit = a.length < b.length ? a.length : b.length;
  var prefix = 0;
  while (prefix < limit && a[prefix] == b[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < limit - prefix && a[a.length - 1 - suffix] == b[b.length - 1 - suffix]) {
    suffix++;
  }
  CanvasListStyle at(int i) => i >= 0 && i < old.length ? old[i] : CanvasListStyle.none;
  final replacedOld = a.length - prefix - suffix;
  final middle = b.length - prefix - suffix;
  final fill = replacedOld > 0 ? at(prefix) : at(prefix - 1);
  final out = <CanvasListStyle>[
    for (var i = 0; i < prefix; i++) at(i),
    for (var i = 0; i < middle; i++) fill,
    for (var i = 0; i < suffix; i++) at(a.length - suffix + i),
  ];
  return trimmedLists(out);
}

/// [lists] without trailing "no list" entries (missing means none); empty when
/// no line has a list.
List<CanvasListStyle> trimmedLists(List<CanvasListStyle> lists) {
  var end = lists.length;
  while (end > 0 && lists[end - 1] == CanvasListStyle.none) {
    end--;
  }
  return end == 0 ? const [] : lists.sublist(0, end);
}

/// Index of the line of [text] that contains character [offset].
int lineOfOffset(String text, int offset) {
  final end = offset.clamp(0, text.length);
  var line = 0;
  for (var i = 0; i < end; i++) {
    if (text.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

/// [styles] (one per line of [lineCount] lines) with lines
/// `[first, last]` set to [style].
List<CanvasListStyle> withListOnLines(
  List<CanvasListStyle> styles,
  int first,
  int last,
  CanvasListStyle style,
) =>
    [
      for (var i = 0; i < styles.length; i++)
        i >= first && i <= last ? style : styles[i],
    ];

/// Whether every non-blank line in `[first, last]` already has [style]. When
/// every line there is blank, the first one decides, so a list can be turned
/// off again on an empty text box.
bool linesHaveList(
  List<CanvasListStyle> styles,
  List<String> lines,
  int first,
  int last,
  CanvasListStyle style,
) {
  var any = false;
  for (var i = first; i <= last && i < lines.length; i++) {
    if (lines[i].trim().isEmpty) continue;
    any = true;
    if (styles[i] != style) return false;
  }
  if (any) return true;
  return style != CanvasListStyle.none &&
      first >= 0 &&
      first < styles.length &&
      styles[first] == style;
}
