import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';

DocDocument _ok(String source) {
  final r = DocDocument.parse(source, () => 'new-id');
  expect(r, isA<Ok<DocDocument>>());
  return (r as Ok<DocDocument>).value;
}

void main() {
  group('document JSON', () {
    test('a new project opens as one empty paragraph', () {
      for (final empty in ['', '  ', '{}']) {
        final doc = _ok(empty);
        expect(doc.blocks, hasLength(1));
        expect(doc.blocks.single.id, 'new-id');
        expect(doc.blocks.single.kind, DocBlockKind.paragraph);
        expect(doc.blocks.single.text, isEmpty);
      }
    });

    test('everything survives a round trip', () {
      const doc = DocDocument(blocks: [
        DocBlock(id: 'a', kind: DocBlockKind.heading1, text: 'Título', align: CanvasTextAlign.center),
        DocBlock(
          id: 'b',
          text: 'Hola mundo',
          runs: [StyleRun(0, 4, RunStyle(bold: true))],
          list: CanvasListStyle.numbered,
          align: CanvasTextAlign.justify,
        ),
        DocBlock(id: 'c', kind: DocBlockKind.quote, text: 'Cita'),
        DocBlock(
          id: 'd',
          kind: DocBlockKind.image,
          assetId: 'asset-1',
          aspect: 1.25,
          fraction: 0.6,
          align: CanvasTextAlign.center,
        ),
      ]);
      final back = _ok(doc.toJsonString());
      expect(back.blocks, doc.blocks);
    });

    test('corrupt content is refused, a newer schema is refused', () {
      final corrupt = DocDocument.parse('not json', () => 'x');
      expect((corrupt as Err<DocDocument>).failure.code, 'content_corrupt');
      final list = DocDocument.parse('[1]', () => 'x');
      expect((list as Err<DocDocument>).failure.code, 'content_corrupt');
      final newer = DocDocument.parse(
        jsonEncode({'schema_version': docsSchemaVersion + 1, 'blocks': []}),
        () => 'x',
      );
      expect((newer as Err<DocDocument>).failure.code, 'content_unsupported');
    });

    test('bad blocks are dropped, line breaks become spaces, runs are trimmed', () {
      final doc = _ok(jsonEncode({
        'schema_version': 1,
        'blocks': [
          {'k': 'paragraph', 't': 'no id'},
          {'id': 'a', 't': 'uno\ndos', 'r': [
            {'s': 0, 'e': 99, 'b': true},
            {'s': 50, 'e': 60, 'b': true},
          ]},
          {'id': 'a', 't': 'duplicate id'},
          {'id': 'img', 'k': 'image', 't': 'ignored', 'as': 'x', 'ar': -3, 'f': 7},
        ],
      }));
      expect(doc.blocks.map((b) => b.id), ['a', 'img']);
      expect(doc.blocks.first.text, 'uno dos');
      expect(doc.blocks.first.runs.single.end, 7);
      final image = doc.blocks.last;
      expect(image.text, isEmpty);
      expect(image.aspect, 1.5);
      expect(image.fraction, maxImageFraction);
    });

    test('a document with no usable block gets an empty paragraph', () {
      final doc = _ok(jsonEncode({'schema_version': 1, 'blocks': [{'t': 'x'}]}));
      expect(doc.blocks.single.id, 'new-id');
    });
  });

  group('block operations', () {
    test('splitBlock cuts text and styles, a heading continues as a paragraph', () {
      const b = DocBlock(
        id: 'a',
        kind: DocBlockKind.heading2,
        text: 'abcdef',
        runs: [StyleRun(2, 5, RunStyle(italic: true))],
        align: CanvasTextAlign.center,
      );
      final (first, second) = splitBlock(b, 3, 'b');
      expect(first.text, 'abc');
      expect(first.runs, [const StyleRun(2, 3, RunStyle(italic: true))]);
      expect(second.id, 'b');
      expect(second.text, 'def');
      expect(second.runs, [const StyleRun(0, 2, RunStyle(italic: true))]);
      expect(second.kind, DocBlockKind.paragraph);
      expect(second.align, CanvasTextAlign.center);
    });

    test('splitBlock keeps quotes and lists, and can skip a consumed break', () {
      const q = DocBlock(id: 'a', kind: DocBlockKind.quote, text: 'ab\ncd', list: CanvasListStyle.bullet);
      final (first, second) = splitBlock(q, 2, 'b', skip: 1);
      expect(first.text, 'ab');
      expect(second.text, 'cd');
      expect(second.kind, DocBlockKind.quote);
      expect(second.list, CanvasListStyle.bullet);
    });

    test('splitAtBreaks turns every line break into a block and places the cursor', () {
      const b = DocBlock(id: 'a', text: '');
      var n = 0;
      final r = splitAtBreaks(b, 'uno\ndos\ntres', const [], 6, () => 'n${++n}');
      expect(r.blocks.map((x) => x.text), ['uno', 'dos', 'tres']);
      expect(r.blocks.map((x) => x.id), ['a', 'n1', 'n2']);
      expect(r.cursorBlock, 1);
      expect(r.cursorOffset, 2);
    });

    test('a break typed at the end leaves the cursor in the new empty block', () {
      const b = DocBlock(id: 'a', text: '');
      final r = splitAtBreaks(b, 'hola\n', const [], 5, () => 'n');
      expect(r.blocks.map((x) => x.text), ['hola', '']);
      expect(r.cursorBlock, 1);
      expect(r.cursorOffset, 0);
    });

    test('mergeBlocks joins text and styles and keeps the first block\'s kind', () {
      const a = DocBlock(
        id: 'a',
        kind: DocBlockKind.heading1,
        text: 'ab',
        runs: [StyleRun(0, 2, RunStyle(bold: false))],
      );
      const b = DocBlock(id: 'b', text: 'cd', runs: [StyleRun(0, 1, RunStyle(underline: true))]);
      final m = mergeBlocks(a, b);
      expect(m.id, 'a');
      expect(m.kind, DocBlockKind.heading1);
      expect(m.text, 'abcd');
      expect(m.runs, [
        const StyleRun(0, 2, RunStyle(bold: false)),
        const StyleRun(2, 3, RunStyle(underline: true)),
      ]);
    });

    test('list positions count per style and restart after other blocks', () {
      DocBlock item(String id, CanvasListStyle s) => DocBlock(id: id, text: id, list: s);
      final blocks = [
        item('a', CanvasListStyle.numbered),
        item('b', CanvasListStyle.numbered),
        item('c', CanvasListStyle.bullet),
        item('d', CanvasListStyle.numbered),
        const DocBlock(id: 'p', text: 'plain'),
        item('e', CanvasListStyle.numbered),
        const DocBlock(id: 'i', kind: DocBlockKind.image),
        item('f', CanvasListStyle.numbered),
      ];
      expect(listPositions(blocks), [1, 2, 1, 1, 0, 1, 0, 1]);
    });

    test('plainText skips images', () {
      const doc = DocDocument(blocks: [
        DocBlock(id: 'a', text: 'uno'),
        DocBlock(id: 'i', kind: DocBlockKind.image),
        DocBlock(id: 'b', text: 'dos'),
      ]);
      expect(plainText(doc), 'uno\ndos');
    });
  });
}
