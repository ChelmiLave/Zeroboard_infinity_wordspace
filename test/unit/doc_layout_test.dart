import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';

/// Every text block is 100 tall in a wide column and 150 in a narrow one
/// (below 300).
double _h(DocBlock b, int position, double width) => width < 300 ? 150 : 100;

DocBlock _p(String id) => DocBlock(id: id, text: id);

DocBlock _img(String id, {bool wrap = false, CanvasTextAlign align = CanvasTextAlign.start, double fraction = 0.5, double aspect = 1}) =>
    DocBlock(id: id, kind: DocBlockKind.image, assetId: 'a', wrap: wrap, align: align, fraction: fraction, aspect: aspect);

void main() {
  group('items', () {
    test('every block is an item of its own, measured by the callback', () {
      final items = buildItems([_p('a'), _p('b')], 400, _h);
      expect(items, [
        const DocItem(first: 0, count: 1, height: 100),
        const DocItem(first: 1, count: 1, height: 100),
      ]);
    });

    test('an image takes its width over its aspect plus padding; page breaks are a line', () {
      final blocks = [_img('i', fraction: 0.5, aspect: 2), const DocBlock(id: 'b', kind: DocBlockKind.pageBreak)];
      final items = buildItems(blocks, 400, _h);
      expect(items[0].height, 200 / 2 + docImagePadding);
      expect(items[1].height, docBreakHeight);
    });

    test('a wrapped image takes the text after it until its height is reached', () {
      // 400 wide, 50 % -> 200 wide, aspect 1 -> 212 tall; text column is 188 wide (< 300): 150 each.
      final blocks = [_img('i', wrap: true), _p('a'), _p('b'), _p('c')];
      final items = buildItems(blocks, 400, _h);
      expect(items.length, 2);
      expect(items[0].wrapped, isTrue);
      expect(items[0].count, 3); // image + a (150 < 212) + b (300 >= 212, included)
      expect(items[0].height, 300);
      expect(items[1], const DocItem(first: 3, count: 1, height: 100));
    });

    test('a wrapped image is never wider than the share kept for text', () {
      final b = _img('i', wrap: true, fraction: 1);
      expect(docImageWidth(b, 500), 500 * maxWrapFraction);
      expect(docImageWidth(b.copyWith(wrap: false), 500), 500);
    });

    test('a centred image does not wrap, and wrapping stops at a non-text block', () {
      expect(_img('i', wrap: true, align: CanvasTextAlign.center).wraps, isFalse);
      final blocks = [_img('i', wrap: true), const DocBlock(id: 'b', kind: DocBlockKind.pageBreak), _p('a')];
      final items = buildItems(blocks, 400, _h);
      expect(items.first.count, 1);
      expect(items.first.height, docImageHeight(blocks.first, 400));
    });
  });

  group('pagination', () {
    test('items flow onto pages and are never split', () {
      final blocks = [for (var i = 0; i < 5; i++) _p('p$i')];
      final pages = paginate(buildItems(blocks, 400, _h), blocks, 250);
      expect(pages.map((p) => p.map((i) => i.first).toList()), [
        [0, 1],
        [2, 3],
        [4],
      ]);
    });

    test('an item taller than a page gets a page of its own', () {
      final blocks = [_p('a'), _img('i', fraction: 1, aspect: 0.5), _p('b')];
      final pages = paginate(buildItems(blocks, 400, _h), blocks, 300);
      expect(pages.map((p) => p.length), [1, 1, 1]);
    });

    test('a page break ends its page; nothing after it means no empty page', () {
      final blocks = [_p('a'), const DocBlock(id: 'x', kind: DocBlockKind.pageBreak), _p('b')];
      var pages = paginate(buildItems(blocks, 400, _h), blocks, 1000);
      expect(pages.length, 2);
      expect(pages[0].length, 2);
      expect(pages[1].single.first, 2);
      final trailing = [_p('a'), const DocBlock(id: 'x', kind: DocBlockKind.pageBreak)];
      pages = paginate(buildItems(trailing, 400, _h), trailing, 1000);
      expect(pages.length, 1);
    });

    test('an empty list of items is one empty page', () {
      expect(paginate(const [], const [], 100), [<DocItem>[]]);
    });
  });

  group('table of contents and settings', () {
    test('entries are the non-empty headings with their level', () {
      final blocks = [
        const DocBlock(id: 'a', kind: DocBlockKind.heading1, text: ' Uno '),
        _p('p'),
        const DocBlock(id: 'b', kind: DocBlockKind.heading2, text: 'Dos'),
        const DocBlock(id: 'c', kind: DocBlockKind.heading3),
        const DocBlock(id: 'd', kind: DocBlockKind.quote, text: 'q'),
      ];
      expect(tocEntries(blocks), [(text: 'Uno', level: 1), (text: 'Dos', level: 2)]);
    });

    test('heading indexes line up with the entries, and blocks know their page', () {
      final blocks = [
        const DocBlock(id: 'a', kind: DocBlockKind.heading1, text: 'Uno'),
        _p('p'),
        const DocBlock(id: 'b', kind: DocBlockKind.heading2, text: 'Dos'),
        const DocBlock(id: 'c', kind: DocBlockKind.heading3),
      ];
      expect(tocHeadingIndexes(blocks), [0, 2]);
      // 100 tall each, 250 per page: two blocks per page.
      final pages = paginate(buildItems(blocks, 400, _h), blocks, 250);
      expect(blockPages(pages), {0: 1, 1: 1, 2: 2, 3: 2});
    });

    test('paper sizes turn with the orientation and give the text area', () {
      const s = DocSettings(paper: DocPaper.letter, margin: DocMargin.narrow);
      expect((s.pageWidth, s.pageHeight), (612.0, 792.0));
      expect(s.contentWidth, 612 - 72);
      final l = s.copyWith(landscape: true);
      expect((l.pageWidth, l.pageHeight), (792.0, 612.0));
    });

    test('page numbers read as a number or as page of total', () {
      expect(docPageLabel(DocNumberStyle.plain, 3, 12), '3');
      expect(docPageLabel(DocNumberStyle.pageOfTotal, 3, 12), '3 / 12');
    });

    test('the first page can be left clean', () {
      const s = DocSettings(header: 'H', footer: 'F', titlePage: true);
      expect(s.headerShows(1), isFalse);
      expect(s.footerShows(1), isFalse);
      expect(s.headerShows(2), isTrue);
      expect(const DocSettings().headerShows(2), isFalse);
      expect(const DocSettings(pageNumber: DocPageNumber.footer).footerShows(2), isTrue);
    });

    test('settings survive a JSON round trip; defaults are not written', () {
      expect(const DocSettings().toJson(), isEmpty);
      const s = DocSettings(
        paper: DocPaper.oficio,
        landscape: true,
        margin: DocMargin.wide,
        lineSpacing: 1.5,
        header: 'Mi informe',
        footer: 'Confidencial',
        headerAlign: CanvasTextAlign.start,
        pageNumber: DocPageNumber.header,
        numberStyle: DocNumberStyle.pageOfTotal,
        titlePage: true,
      );
      expect(DocSettings.fromJson(s.toJson()), s);
      expect(DocSettings.fromJson('x'), const DocSettings());
      expect(DocSettings.fromJson({'p': 'nope', 'ls': 9}), const DocSettings());
    });

    test('a document keeps its settings and new block fields through JSON', () {
      const doc = DocDocument(
        settings: DocSettings(paper: DocPaper.a5),
        blocks: [
          DocBlock(id: 'a', text: 'x', lineSpacing: 2),
          DocBlock(id: 'i', kind: DocBlockKind.image, assetId: 'z', wrap: true, align: CanvasTextAlign.end),
          DocBlock(id: 't', kind: DocBlockKind.toc, text: 'Índice'),
          DocBlock(id: 'b', kind: DocBlockKind.pageBreak),
        ],
      );
      final back = (DocDocument.parse(doc.toJsonString(), () => 'n') as dynamic).value as DocDocument;
      expect(back.settings.paper, DocPaper.a5);
      expect(back.blocks[0].lineSpacing, 2);
      expect(back.blocks[1].wrap, isTrue);
      expect(back.blocks[2].text, 'Índice');
      expect(back.blocks[3].kind, DocBlockKind.pageBreak);
      // Old content (no settings, no new fields) still opens with defaults.
      final old = (DocDocument.parse('{"schema_version":1,"blocks":[{"id":"a","t":"hi"}]}', () => 'n') as dynamic).value as DocDocument;
      expect(old.settings, const DocSettings());
      expect(old.blocks.single.lineSpacing, isNull);
    });
  });
}
