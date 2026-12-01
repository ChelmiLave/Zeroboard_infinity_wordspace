import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_text_layout.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_format_bar.dart';

CanvasElement _text(String text, {CanvasListStyle list = CanvasListStyle.none}) => CanvasElement(
      id: 't',
      kind: ElementKind.text,
      x: 0,
      y: 0,
      w: 300,
      h: 200,
      text: text,
      fontSize: 20,
      listStyle: list,
    );

double _height(CanvasElement e) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final h = paintFormattedText(
    canvas,
    e,
    e.text,
    const ui.Rect.fromLTWH(0, 0, 300, 400),
    direction: TextDirection.ltr,
  );
  recorder.endRecording().dispose();
  return h;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  perLineListTests();
  alignmentPaintTest();

  group('list markers', () {
    test('bullets and dashes repeat; numbers count', () {
      expect(listMarker(CanvasListStyle.bullet, 7), '•');
      expect(listMarker(CanvasListStyle.dash, 2), '–');
      expect(listMarker(CanvasListStyle.numbered, 3), '3.');
      expect(listMarker(CanvasListStyle.none, 1), '');
    });

    test('letters count like spreadsheet columns', () {
      expect([1, 2, 26, 27, 28, 52, 53].map(letterNumeral),
          ['a', 'b', 'z', 'aa', 'ab', 'az', 'ba']);
      expect(letterNumeral(0), '');
    });

    test('roman numerals', () {
      expect([1, 4, 9, 14, 40, 90, 400, 1994, 3999].map(romanNumeral),
          ['i', 'iv', 'ix', 'xiv', 'xl', 'xc', 'cd', 'mcmxciv', 'mmmcmxcix']);
      expect(romanNumeral(0), '0');
      expect(romanNumeral(4000), '4000');
    });

    test('blank lines get no marker and do not use up a number', () {
      final m = listMarkers(CanvasListStyle.numbered, ['uno', '', '  ', 'dos', 'tres']);
      expect(m, ['1.', '', '', '2.', '3.']);
      expect(listMarkers(CanvasListStyle.none, ['a', 'b']), ['', '']);
    });
  });

  group('JSON', () {
    test('format fields round-trip', () {
      final e = _text('a\nb').copyWith(
        bold: true,
        italic: true,
        underline: true,
        strike: true,
        textAlign: CanvasTextAlign.justify,
        listStyle: CanvasListStyle.roman,
      );
      expect(CanvasElement.fromJson(e.toJson()), e);
    });

    test('plain elements do not write format keys', () {
      final json = _text('x').toJson();
      for (final k in ['bold', 'italic', 'underline', 'strike', 'list']) {
        expect(json.containsKey(k), isFalse);
      }
    });

    test('old content without format keeps working', () {
      final e = CanvasElement.fromJson({'id': 'a', 'kind': 'text', 'text': 'hola'})!;
      expect(e.bold, isFalse);
      expect(e.listStyle, CanvasListStyle.none);
      expect(e.textAlign, CanvasTextAlign.start);
    });

    test('shape labels saved before the format update still read as centered', () {
      final old = CanvasElement.fromJson(
        {'id': 'a', 'kind': 'rectangle', 'text': 'x', 'textAlign': 'start'},
      )!;
      expect(old.textAlign, CanvasTextAlign.center);
      // Once saved by this version the alignment is explicit.
      final saved = CanvasElement.fromJson(old.copyWith(textAlign: CanvasTextAlign.start).toJson())!;
      expect(saved.textAlign, CanvasTextAlign.start);
    });

    test('unknown list style falls back to none', () {
      final e = CanvasElement.fromJson({'id': 'a', 'kind': 'text', 'list': 'stars'})!;
      expect(e.listStyle, CanvasListStyle.none);
    });
  });

  group('font size steps', () {
    test('grow and shrink by about 10 percent and stay in range', () {
      expect(steppedFontSize(20, bigger: true), 22);
      expect(steppedFontSize(20, bigger: false), 18);
      expect(steppedFontSize(6, bigger: false), minFontSize);
      expect(steppedFontSize(400, bigger: true), maxFontSize);
      expect(steppedFontSize(96, bigger: true), greaterThan(96));
    });
  });

  group('painting', () {
    test('text style carries bold, italic and lines', () {
      final style = elementTextStyle(_text('x').copyWith(
        bold: true,
        italic: true,
        underline: true,
        strike: true,
      ));
      expect(style.fontWeight, ui.FontWeight.w700);
      expect(style.fontStyle, ui.FontStyle.italic);
      expect(style.decoration!.contains(ui.TextDecoration.underline), isTrue);
      expect(style.decoration!.contains(ui.TextDecoration.lineThrough), isTrue);
    });

    test('a list lays out one block per line, taller than the same text joined', () {
      final plain = _height(_text('uno\ndos\ntres'));
      final list = _height(_text('uno\ndos\ntres', list: CanvasListStyle.bullet));
      expect(list, greaterThan(0));
      // Without a list the three lines are one paragraph with the same line
      // count, so a list can only be as tall or taller (hanging indent).
      expect(list, greaterThan(plain - 0.5));
    });

    test('long list lines wrap inside the indent', () {
      final long = 'palabra ' * 40;
      final one = _height(_text(long, list: CanvasListStyle.numbered));
      final short = _height(_text('palabra', list: CanvasListStyle.numbered));
      expect(one, greaterThan(short * 2));
    });

    test('empty text paints nothing', () {
      expect(_height(_text('')), 0);
    });
  });
}

void perLineListTests() {
  group('per-line lists', () {
    const none = CanvasListStyle.none;
    const bullet = CanvasListStyle.bullet;
    const numbered = CanvasListStyle.numbered;

    test('markers follow each line; another style or no list restarts numbers', () {
      final m = lineMarkers(
        [numbered, numbered, none, numbered, bullet],
        ['a', 'b', 'c', 'd', 'e'],
      );
      expect(m, ['1.', '2.', '', '1.', '•']);
    });

    test('blank lines do not break or use up numbers', () {
      final m = lineMarkers([numbered, numbered, numbered], ['a', '', 'b']);
      expect(m, ['1.', '', '2.']);
    });

    test('pressing Enter in a list continues it; untouched lines keep theirs', () {
      final out = remapLineLists([none, bullet, none], 'a\nb\nc', 'a\nb\n\nc');
      expect(out, [none, bullet, bullet]);
      expect(remapLineLists([none, bullet], 'a\nb', 'a\nb1'), [none, bullet]);
    });

    test('whole-text style when all lines agree, per-line otherwise', () {
      final base = _text('a\nb\nc');
      final all = withLineStyles(base, [bullet, bullet, bullet]);
      expect(all.listStyle, bullet);
      expect(all.lineLists, isEmpty);
      final mixed = withLineStyles(base, [none, bullet, none]);
      expect(mixed.listStyle, none);
      expect(mixed.lineLists, [none, bullet]);
      expect(lineListStyles(mixed, 3), [none, bullet, none]);
    });

    test('JSON keeps per-line lists; copyWith(listStyle) clears them', () {
      final e = withLineStyles(_text('a\nb\nc'), [none, numbered, numbered]);
      final back = CanvasElement.fromJson(e.toJson())!;
      expect(back.lineLists, [none, numbered, numbered]);
      expect(back, e);
      expect(e.copyWith(listStyle: bullet).lineLists, isEmpty);
      expect(e.copyWith(text: 'a\nb\nc\nd').lineLists, [none, numbered, numbered, numbered]);
    });

    test('line helpers', () {
      expect(lineOfOffset('ab\ncd\nef', 0), 0);
      expect(lineOfOffset('ab\ncd\nef', 4), 1);
      expect(lineOfOffset('ab\ncd\nef', 8), 2);
      expect(linesHaveList([bullet, none], ['a', 'b'], 0, 1, bullet), isFalse);
      expect(linesHaveList([bullet, bullet], ['a', ''], 0, 1, bullet), isTrue);
      expect(withListOnLines([none, none, none], 1, 2, bullet), [none, bullet, bullet]);
    });
  });
}

void alignmentPaintTest() {
  testWidgets('alignment moves a short line inside its box', (t) async {
    Future<int> firstInkColumn(CanvasTextAlign a) async {
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      final e = _text('Hi').copyWith(textAlign: a, textColor: 0xFF000000, fontSize: 20);
      paintFormattedText(
        canvas,
        e,
        'Hi',
        const ui.Rect.fromLTWH(0, 0, 300, 40),
        direction: TextDirection.ltr,
      );
      final picture = rec.endRecording();
      final image = await picture.toImage(300, 40);
      final data = (await image.toByteData())!;
      var first = -1;
      for (var x = 0; x < 300 && first < 0; x++) {
        for (var y = 0; y < 40; y++) {
          if (data.getUint8((y * 300 + x) * 4 + 3) > 0) {
            first = x;
            break;
          }
        }
      }
      image.dispose();
      picture.dispose();
      return first;
    }

    final start = (await t.runAsync(() => firstInkColumn(CanvasTextAlign.start)))!;
    final center = (await t.runAsync(() => firstInkColumn(CanvasTextAlign.center)))!;
    final end = (await t.runAsync(() => firstInkColumn(CanvasTextAlign.end)))!;
    expect(start, lessThan(5));
    expect(center, inInclusiveRange(100, 150));
    expect(end, greaterThan(240));
  });
}
