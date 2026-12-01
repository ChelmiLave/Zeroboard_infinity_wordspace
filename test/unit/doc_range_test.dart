import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';

List<DocBlock> _blocks() => const [
      DocBlock(id: 'a', text: 'Hola mundo'),
      DocBlock(id: 'img', kind: DocBlockKind.image, assetId: 'x'),
      DocBlock(id: 'b', kind: DocBlockKind.heading1, text: 'Titulo'),
      DocBlock(id: 'c', text: 'Adios amigos'),
    ];

void main() {
  group('resolving', () {
    test('puts the ends in document order, whichever way it was dragged', () {
      final forward = resolveRange(_blocks(), const DocRange('a', 5, 'c', 5))!;
      final backward = resolveRange(_blocks(), const DocRange('c', 5, 'a', 5))!;
      expect((forward.first, forward.firstOffset, forward.last, forward.lastOffset), (0, 5, 3, 5));
      expect((backward.first, backward.firstOffset, backward.last, backward.lastOffset), (0, 5, 3, 5));
    });

    test('offsets are kept inside the text; a missing or non-text end is null', () {
      final r = resolveRange(_blocks(), const DocRange('a', -3, 'a', 99))!;
      expect((r.firstOffset, r.lastOffset), (0, 10));
      expect(resolveRange(_blocks(), const DocRange('zz', 0, 'a', 0)), isNull);
      expect(resolveRange(_blocks(), const DocRange('img', 0, 'a', 0)), isNull);
    });

    test('pieces skip pictures and cut the first and last block', () {
      final pieces = rangePieces(_blocks(), const DocRange('a', 5, 'c', 5));
      expect(pieces, [
        (index: 0, from: 5, to: 10),
        (index: 2, from: 0, to: 6),
        (index: 3, from: 0, to: 5),
      ]);
      expect(rangeText(_blocks(), const DocRange('a', 5, 'c', 5)), 'mundo\nTitulo\nAdios');
    });

    test('a caret is an empty range; all text covers every text block', () {
      expect(rangeIsEmpty(_blocks(), const DocRange('a', 3, 'a', 3)), isTrue);
      expect(rangeIsEmpty(_blocks(), const DocRange('a', 3, 'a', 4)), isFalse);
      final all = allText(_blocks())!;
      expect((all.anchorId, all.anchorOffset, all.extentId, all.extentOffset), ('a', 0, 'c', 12));
      expect(allText(const [DocBlock(id: 'i', kind: DocBlockKind.image)]), isNull);
    });
  });

  group('formatting', () {
    test('bold applies across paragraphs and reads back as on', () {
      const range = DocRange('a', 5, 'c', 5);
      expect(rangeAttrOn(_blocks(), range, TextAttr.bold), isFalse);
      final bolded = rangeWithAttr(_blocks(), range, TextAttr.bold, on: true);
      expect(rangeAttrOn(bolded, range, TextAttr.bold), isTrue);
      // Text outside the range is untouched.
      final a = bolded[0];
      final chars = expandRuns(a.runs, a.text.length);
      expect(chars[0].bold, isNull);
      expect(chars[5].bold, isTrue);
      expect(bolded[3].text, 'Adios amigos');
      final off = rangeWithAttr(bolded, range, TextAttr.bold, on: false);
      expect(rangeAttrOn(off, range, TextAttr.bold), isFalse);
    });

    test('headings are bold already, so bold reads as on and turns off', () {
      const range = DocRange('b', 0, 'b', 6);
      expect(rangeAttrOn(_blocks(), range, TextAttr.bold), isTrue);
    });

    test('paragraph formats apply to every text block touched', () {
      final out = rangeMapBlocks(
        _blocks(),
        const DocRange('a', 5, 'c', 5),
        (b) => b.copyWith(align: CanvasTextAlign.center),
      );
      expect([for (final b in out) b.align], [
        CanvasTextAlign.center,
        CanvasTextAlign.start, // the picture
        CanvasTextAlign.center,
        CanvasTextAlign.center,
      ]);
    });
  });

  group('cutting', () {
    test('inside one paragraph removes just those characters', () {
      final cut = cutRange(_blocks(), const DocRange('a', 1, 'a', 5))!;
      expect(cut.blocks[0].text, 'Hmundo');
      expect((cut.caretId, cut.caretOffset), ('a', 1));
      expect(cut.blocks, hasLength(4));
    });

    test('across paragraphs joins the text before and after, dropping what is between', () {
      final cut = cutRange(_blocks(), const DocRange('a', 5, 'c', 6))!;
      expect(cut.blocks, hasLength(1));
      expect(cut.blocks.single.id, 'a');
      expect(cut.blocks.single.text, 'Hola amigos');
      expect((cut.caretId, cut.caretOffset), ('a', 5));
    });

    test('the styles of the kept text survive', () {
      final bold = rangeWithAttr(_blocks(), const DocRange('c', 6, 'c', 12), TextAttr.bold, on: true);
      final cut = cutRange(bold, const DocRange('a', 5, 'c', 6))!;
      final merged = cut.blocks.single;
      expect(merged.text, 'Hola amigos');
      final chars = expandRuns(merged.runs, merged.text.length);
      expect(chars[4].bold, isNull);
      expect(chars[5].bold, isTrue);
    });

    test('a backwards range cuts the same text', () {
      final cut = cutRange(_blocks(), const DocRange('c', 6, 'a', 5))!;
      expect(cut.blocks.single.text, 'Hola amigos');
    });
  });
}
