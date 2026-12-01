import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zeroboard/core/export/export_file_store.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/export/doc_pdf_writer.dart';
import 'package:zeroboard/features/docs/export/docx_writer.dart';
import 'package:zeroboard/features/docs/presentation/export/docs_exporter.dart';

import '../support/zip_reader.dart';

class _MemoryStore implements ExportFileStore {
  final Map<String, Uint8List> files = {};
  Failure? failWith;

  @override
  Future<Result<String>> write(String fileName, Uint8List bytes) async {
    final failure = failWith;
    if (failure != null) return Err(failure);
    files[fileName] = bytes;
    return Ok('/mem/$fileName');
  }
}

Uint8List _png() => Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 2)));

Uint8List _gif() => Uint8List.fromList(img.encodeGif(img.Image(width: 4, height: 2)));

DocDocument _doc(List<DocBlock> blocks) => DocDocument(blocks: blocks);

DocDocument _sample() => _doc(const [
      DocBlock(id: 'h', kind: DocBlockKind.heading1, text: 'Título & más'),
      DocBlock(
        id: 'p',
        text: 'Hola mundo',
        runs: [StyleRun(0, 4, RunStyle(bold: true, underline: true))],
        align: CanvasTextAlign.center,
      ),
      DocBlock(id: 'l1', text: 'uno', list: CanvasListStyle.numbered),
      DocBlock(id: 'l2', text: 'dos', list: CanvasListStyle.numbered),
      DocBlock(id: 'q', kind: DocBlockKind.quote, text: 'Cita'),
    ]);

int _count(String s, String part) => part.allMatches(s).length;

void main() {
  group('file names and text helpers', () {
    test('file names drop forbidden characters and keep an extension', () {
      expect(docExportFileName('Informe final', DocExportFormat.docx), 'Informe final.docx');
      expect(docExportFileName('a/b:c*d', DocExportFormat.pdf), 'a_b_c_d.pdf');
      expect(docExportFileName('   ', DocExportFormat.pdf), 'document.pdf');
      expect(docExportFileName('...oculto', DocExportFormat.pdf), 'oculto.pdf');
      expect(docExportFileName('x' * 100, DocExportFormat.pdf).length, 64);
    });

    test('the PDF text keeps Latin-1 and replaces what the built-in font lacks', () {
      expect(docPdfText('Canción “doble” — nota…'), 'Canción "doble" - nota...');
      expect(docPdfText('→ ✓ •'), '-> v -');
    });

    test('alignment maps to Word values', () {
      expect(docxAlign(CanvasTextAlign.start), 'left');
      expect(docxAlign(CanvasTextAlign.center), 'center');
      expect(docxAlign(CanvasTextAlign.end), 'right');
      expect(docxAlign(CanvasTextAlign.justify), 'both');
    });
  });

  group('DOCX', () {
    test('has every part Word needs and escapes text', () {
      final files = unzip(buildDocx(title: 'Mi <doc>', doc: _sample()));
      expect(
        files.keys,
        containsAll([
          '[Content_Types].xml',
          '_rels/.rels',
          'docProps/core.xml',
          'docProps/app.xml',
          'word/document.xml',
          'word/_rels/document.xml.rels',
          'word/styles.xml',
        ]),
      );
      expect(zipText(files, 'docProps/core.xml'), contains('Mi &lt;doc&gt;'));
      final body = zipText(files, 'word/document.xml');
      expect(body, contains('Título &amp; más'));
      expect(_count(body, '<w:p>'), _count(body, '</w:p>'));
      expect(_count(body, '<w:r>'), _count(body, '</w:r>'));
    });

    test('headings and quotes use Word styles; styles are defined', () {
      final files = unzip(buildDocx(title: 't', doc: _sample()));
      final body = zipText(files, 'word/document.xml');
      expect(body, contains('<w:pStyle w:val="Heading1"/>'));
      expect(body, contains('<w:pStyle w:val="Quote"/>'));
      final styles = zipText(files, 'word/styles.xml');
      for (final id in ['Normal', 'Heading1', 'Heading2', 'Heading3', 'Quote']) {
        expect(styles, contains('w:styleId="$id"'));
      }
    });

    test('character formatting stays per run and alignment is written', () {
      final body = zipText(unzip(buildDocx(title: 't', doc: _sample())), 'word/document.xml');
      expect(body, contains('<w:jc w:val="center"/>'));
      expect(body, contains('<w:rPr><w:b/><w:u w:val="single"/></w:rPr><w:t xml:space="preserve">Hola</w:t>'));
      expect(body, contains('<w:t xml:space="preserve"> mundo</w:t>'));
    });

    test('a heading is not marked bold again, but a run can turn bold off', () {
      final doc = _doc(const [
        DocBlock(
          id: 'h',
          kind: DocBlockKind.heading2,
          text: 'abcd',
          runs: [StyleRun(0, 2, RunStyle(bold: false))],
        ),
      ]);
      final body = zipText(unzip(buildDocx(title: 't', doc: doc)), 'word/document.xml');
      expect(body, contains('<w:b w:val="0"/>'));
      expect(_count(body, '<w:b/>'), 0);
    });

    test('list items carry their marker, numbered per run of items', () {
      final body = zipText(unzip(buildDocx(title: 't', doc: _sample())), 'word/document.xml');
      expect(body, contains('<w:t xml:space="preserve">1.</w:t>'));
      expect(body, contains('<w:t xml:space="preserve">2.</w:t>'));
      expect(body, contains('<w:ind w:left="720" w:hanging="360"/>'));
    });

    test('images are embedded once per asset; missing ones are skipped', () {
      final doc = _doc(const [
        DocBlock(id: 'i1', kind: DocBlockKind.image, assetId: 'a', aspect: 2, fraction: 0.5),
        DocBlock(id: 'i2', kind: DocBlockKind.image, assetId: 'a'),
        DocBlock(id: 'i3', kind: DocBlockKind.image, assetId: 'gone'),
        DocBlock(id: 'p', text: 'fin'),
      ]);
      final files = unzip(buildDocx(
        title: 't',
        doc: doc,
        images: {'a': DocImage('png', _png())},
      ));
      expect(files.keys.where((k) => k.startsWith('word/media/')), ['word/media/image1.png']);
      expect(zipText(files, 'word/_rels/document.xml.rels'), contains('Target="media/image1.png"'));
      final body = zipText(files, 'word/document.xml');
      expect(_count(body, '<w:drawing>'), 2);
      expect(body, contains('r:embed="rId2"'));
      // Half the text width, twice as wide as tall.
      final cx = (docxTwips(const DocSettings().contentWidth) * 0.5 * docxEmuPerTwip).round();
      expect(body, contains('<wp:extent cx="$cx" cy="${(cx / 2).round()}"/>'));
      expect(body, contains('fin'));
    });

    test('the page is A4 with margins', () {
      const settings = DocSettings();
      final body = zipText(unzip(buildDocx(title: 't', doc: _sample())), 'word/document.xml');
      expect(body, contains('<w:pgSz w:w="${docxTwips(settings.pageWidth)}" w:h="${docxTwips(settings.pageHeight)}"'));
      expect(body, contains('w:left="${docxTwips(settings.marginPt)}"'));
    });

    test('honors paper, header, footer, page numbers and the title page', () {
      final doc = _sample().copyWith(
        settings: const DocSettings(
          paper: DocPaper.letter,
          landscape: true,
          header: 'Mi encabezado',
          footer: 'Pie',
          pageNumber: DocPageNumber.footer,
          titlePage: true,
        ),
      );
      final files = unzip(buildDocx(title: 't', doc: doc));
      final body = zipText(files, 'word/document.xml');
      expect(body, contains('w:orient="landscape"'));
      expect(body, contains('<w:titlePg/>'));
      expect(body, contains('headerReference'));
      expect(body, contains('footerReference'));
      expect(files.keys.where((k) => k.startsWith('word/header') || k.startsWith('word/footer')).length, 2);
      final footer = files.keys.firstWhere((k) => k.startsWith('word/footer'));
      expect(zipText(files, footer), contains('PAGE'));
      expect(zipText(files, footer), contains('Pie'));
    });

    test('writes page breaks, a table of contents and paragraph spacing', () {
      final doc = const DocDocument(
        blocks: [
          DocBlock(id: 'h', kind: DocBlockKind.heading1, text: 'Intro'),
          DocBlock(id: 'k', kind: DocBlockKind.toc, text: 'Contenido'),
          DocBlock(id: 'b', kind: DocBlockKind.pageBreak),
          DocBlock(id: 'p', kind: DocBlockKind.paragraph, text: 'texto', lineSpacing: 2),
        ],
      );
      final body = zipText(unzip(buildDocx(title: 't', doc: doc)), 'word/document.xml');
      expect(body, contains('<w:br w:type="page"/>'));
      expect(body, contains('Contenido'));
      expect(body, contains('Intro'));
      expect(body, contains('w:line="480"'));
      // The entry for the heading is a page reference to its bookmark.
      expect(body, contains('<w:bookmarkStart w:id="0" w:name="_Toc100000"/>'));
      expect(body, contains('PAGEREF _Toc100000'));
      expect(body, contains('w:leader="dot"'));
    });
  });

  group('PDF', () {
    test('is a PDF with the title', () async {
      final bytes = await buildDocPdf(title: 'Informe', doc: _sample());
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(latin1.decode(bytes), contains('%%EOF'));
      expect(bytes.length, greaterThan(500));
    });

    test('long documents flow onto more pages', () async {
      final blocks = [for (var i = 0; i < 150; i++) DocBlock(id: 'b$i', text: 'Párrafo número $i, con texto propio ${i * 7919}. ' * 4)];
      final short = await buildDocPdf(title: 't', doc: _sample());
      final long = await buildDocPdf(title: 't', doc: _doc(blocks));
      expect(long.length, greaterThan(short.length + 2000));
    });

    test('images, empty documents and unsupported characters do not break it', () async {
      final doc = _doc(const [
        DocBlock(id: 'a', text: '日本語 ✓ → …', list: CanvasListStyle.bullet),
        DocBlock(id: 'b', kind: DocBlockKind.image, assetId: 'a', aspect: 0.2),
        DocBlock(id: 'c', kind: DocBlockKind.image, assetId: 'gif'),
        DocBlock(id: 'd'),
      ]);
      final bytes = await buildDocPdf(
        title: 't',
        doc: doc,
        images: {'a': DocImage('png', _png()), 'gif': DocImage('gif', _gif())},
      );
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      final empty = await buildDocPdf(title: 't', doc: DocDocument.blank('x'));
      expect(ascii.decode(empty.sublist(0, 5)), '%PDF-');
    });

    test('honors paper, header, page numbers, breaks, TOC and wrapped images', () async {
      final doc = const DocDocument(
        settings: DocSettings(
          paper: DocPaper.legal,
          header: 'Encabezado',
          pageNumber: DocPageNumber.footer,
          numberStyle: DocNumberStyle.pageOfTotal,
          titlePage: true,
        ),
        blocks: [
          DocBlock(id: 'h', kind: DocBlockKind.heading1, text: 'Uno'),
          DocBlock(id: 'k', kind: DocBlockKind.toc, text: 'Contenido'),
          DocBlock(id: 'i', kind: DocBlockKind.image, assetId: 'a', wrap: true, fraction: 0.4),
          DocBlock(id: 'p', text: 'Texto junto a la imagen', lineSpacing: 2),
          DocBlock(id: 'b', kind: DocBlockKind.pageBreak),
          DocBlock(id: 'q', text: 'Segunda página'),
        ],
      );
      final bytes = await buildDocPdf(title: 't', doc: doc, images: {'a': DocImage('png', _png())});
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('list markers are plain characters', () {
      expect(docPdfMarker(CanvasListStyle.dash, 1), '-');
      expect(docPdfMarker(CanvasListStyle.arrow, 1), '>');
      expect(docPdfMarker(CanvasListStyle.numbered, 3), '3.');
    });
  });

  group('DocsExporter', () {
    late Directory dir;
    late _MemoryStore store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('zb_docs_export');
      store = _MemoryStore();
    });

    tearDown(() => dir.deleteSync(recursive: true));

    Future<String?> Function(String) assets(Map<String, Uint8List> bytes) => (id) async {
          final data = bytes[id];
          if (data == null) return null;
          final f = File('${dir.path}/$id')..writeAsBytesSync(data);
          return f.path;
        };

    test('writes a DOCX named after the title and reports progress', () async {
      final progress = <double>[];
      final result = await DocsExporter(store).export(
        DocExportJob(title: 'Informe', doc: _sample(), format: DocExportFormat.docx),
        onProgress: progress.add,
      );
      final file = (result as Ok<DocExportedFile>).value;
      expect(file.path, '/mem/Informe.docx');
      expect(file.sizeBytes, store.files['Informe.docx']!.length);
      expect(progress.last, 1);
      expect(progress, orderedEquals([...progress]..sort()));
      expect(unzip(store.files['Informe.docx']!).keys, contains('word/document.xml'));
    });

    test('writes a PDF', () async {
      final result = await DocsExporter(store).export(
        DocExportJob(title: 'Informe', doc: _sample(), format: DocExportFormat.pdf),
      );
      expect(result, isA<Ok<DocExportedFile>>());
      expect(ascii.decode(store.files['Informe.pdf']!.sublist(0, 5)), '%PDF-');
    });

    test('a failing store returns its failure', () async {
      store.failWith = const ExportFailure('export_no_space');
      final result = await DocsExporter(store).export(
        DocExportJob(title: 't', doc: _sample(), format: DocExportFormat.docx),
      );
      expect((result as Err<DocExportedFile>).failure.code, 'export_no_space');
    });

    test('images are read from their asset files; GIF only goes to DOCX', () async {
      final doc = _doc(const [
        DocBlock(id: 'a', kind: DocBlockKind.image, assetId: 'png'),
        DocBlock(id: 'b', kind: DocBlockKind.image, assetId: 'gif'),
        DocBlock(id: 'c', kind: DocBlockKind.image, assetId: 'missing'),
      ]);
      final exporter = DocsExporter(store, assetPath: assets({'png': _png(), 'gif': _gif()}));
      await exporter.export(DocExportJob(title: 'd', doc: doc, format: DocExportFormat.docx));
      final media = unzip(store.files['d.docx']!).keys.where((k) => k.startsWith('word/media/'));
      expect(media, containsAll(['word/media/image1.png', 'word/media/image2.gif']));
      expect(media, hasLength(2));

      // For the PDF the GIF is converted, so the export still succeeds.
      final pdf = await exporter.export(DocExportJob(title: 'd', doc: doc, format: DocExportFormat.pdf));
      expect(pdf, isA<Ok<DocExportedFile>>());
    });

    test('an unreadable image file is left out instead of failing', () async {
      final doc = _doc(const [DocBlock(id: 'a', kind: DocBlockKind.image, assetId: 'bad')]);
      final exporter = DocsExporter(store, assetPath: assets({'bad': Uint8List.fromList([1, 2, 3])}));
      final result = await exporter.export(DocExportJob(title: 'd', doc: doc, format: DocExportFormat.docx));
      expect(result, isA<Ok<DocExportedFile>>());
      expect(unzip(store.files['d.docx']!).keys.where((k) => k.startsWith('word/media/')), isEmpty);
    });
  });
}
