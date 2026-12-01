import 'dart:math' as math;
import 'dart:typed_data';

import 'package:zeroboard/core/export/xml_escape.dart';
import 'package:zeroboard/core/export/zip_writer.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_layout.dart';
import 'package:zeroboard/features/docs/domain/doc_ops.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/export/doc_page_estimate.dart';

/// An image ready to embed: [extension] is `png`, `jpeg` or `gif`.
class DocImage {
  /// Creates an image.
  const DocImage(this.extension, this.bytes);

  /// File extension used inside the package.
  final String extension;

  /// Encoded image bytes.
  final Uint8List bytes;
}

/// Twentieths of a point (the unit of Word page geometry) in [points].
int docxTwips(double points) => (points * 20).round();

/// EMU (English Metric Units) per twentieth of a point.
const int docxEmuPerTwip = 635;

const String _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const String _wNs = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const String _rNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const String _relsNs = 'http://schemas.openxmlformats.org/package/2006/relationships';

/// Builds an editable `.docx` from [doc]: its paper size, margins, header,
/// footer and page numbers; headings and quotes with real Word styles;
/// character formatting per run; lists with a hanging indent; page breaks; a
/// table of contents of its headings; and the images listed in [images] by
/// asset id (text flows around those set to wrap). Image blocks whose asset is
/// missing are left out.
Uint8List buildDocx({
  required String title,
  required DocDocument doc,
  Map<String, DocImage> images = const {},
}) {
  final settings = doc.settings;
  final contentTwips = docxTwips(settings.contentWidth);
  final positions = listPositions(doc.blocks);
  final body = StringBuffer();
  // Headings listed in a table of contents get a bookmark the page numbers
  // refer to; the number written is an estimate that Word refreshes (F9, or
  // when printing).
  final hasToc = doc.blocks.any((b) => b.kind == DocBlockKind.toc);
  final headings = hasToc ? tocHeadingIndexes(doc.blocks) : const <int>[];
  final estimated = hasToc ? estimateBlockPages(doc) : const <int, int>{};
  // One relationship and one media file per distinct image asset.
  final media = <String, ({String rid, String file, DocImage image})>{};
  var drawing = 0;
  // A picture that wraps is anchored in the paragraph that follows it.
  String anchor = '';
  void flushAnchor() {
    if (anchor.isEmpty) return;
    body.write('<w:p><w:r>$anchor</w:r></w:p>');
    anchor = '';
  }

  for (var i = 0; i < doc.blocks.length; i++) {
    final b = doc.blocks[i];
    if (b.isText) {
      body.write(_textParagraph(b, positions[i], settings, anchor, bookmark: headings.indexOf(i)));
      anchor = '';
      continue;
    }
    flushAnchor();
    switch (b.kind) {
      case DocBlockKind.pageBreak:
        body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      case DocBlockKind.toc:
        body.write(_toc(b, doc.blocks, headings, estimated, contentTwips));
      case _:
        final image = images[b.assetId];
        if (image == null) continue;
        final entry = media.putIfAbsent(b.assetId!, () {
          final n = media.length + 1;
          return (rid: 'rId${n + 1}', file: 'image$n.${image.extension}', image: image);
        });
        drawing++;
        if (b.wraps) {
          anchor = _drawing(b, entry.rid, entry.file, drawing, contentTwips, anchored: true);
        } else {
          body.write(_imageParagraph(b, entry.rid, entry.file, drawing, contentTwips));
        }
    }
  }
  flushAnchor();
  final hasHeader = settings.headerShows(2);
  final hasFooter = settings.footerShows(2);
  final types = StringBuffer('$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Default Extension="jpeg" ContentType="image/jpeg"/>'
      '<Default Extension="gif" ContentType="image/gif"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>');
  if (hasHeader) {
    types.write('<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>');
  }
  if (hasFooter) {
    types.write('<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>');
  }
  types.write('</Types>');
  final rels = StringBuffer('$_xmlHead<Relationships xmlns="$_relsNs">'
      '<Relationship Id="rId1" Type="$_rNs/styles" Target="styles.xml"/>');
  for (final m in media.values) {
    rels.write('<Relationship Id="${m.rid}" Type="$_rNs/image" Target="media/${m.file}"/>');
  }
  if (hasHeader) rels.write('<Relationship Id="rIdHdr" Type="$_rNs/header" Target="header1.xml"/>');
  if (hasFooter) rels.write('<Relationship Id="rIdFtr" Type="$_rNs/footer" Target="footer1.xml"/>');
  rels.write('</Relationships>');
  final margin = docxTwips(settings.marginPt);
  final sect = StringBuffer('<w:sectPr>');
  if (hasHeader) sect.write('<w:headerReference w:type="default" r:id="rIdHdr"/>');
  if (hasFooter) sect.write('<w:footerReference w:type="default" r:id="rIdFtr"/>');
  sect
    ..write('<w:pgSz w:w="${docxTwips(settings.pageWidth)}" w:h="${docxTwips(settings.pageHeight)}"'
        '${settings.landscape ? ' w:orient="landscape"' : ''}/>')
    ..write('<w:pgMar w:top="$margin" w:right="$margin" w:bottom="$margin" w:left="$margin" '
        'w:header="${(margin * 0.55).round()}" w:footer="${(margin * 0.55).round()}" w:gutter="0"/>');
  if (settings.titlePage) sect.write('<w:titlePg/>');
  sect.write('</w:sectPr>');
  final document = '$_xmlHead<w:document xmlns:w="$_wNs" xmlns:r="$_rNs" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<w:body>$body$sect</w:body></w:document>';
  final zip = ZipWriter()
    ..addText('[Content_Types].xml', types.toString())
    ..addText(
      '_rels/.rels',
      '$_xmlHead<Relationships xmlns="$_relsNs">'
          '<Relationship Id="rId1" Type="$_rNs/officeDocument" Target="word/document.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
          '<Relationship Id="rId3" Type="$_rNs/extended-properties" Target="docProps/app.xml"/>'
          '</Relationships>',
    )
    ..addText(
      'docProps/core.xml',
      '$_xmlHead<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
          'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
          'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>${xmlEscape(title)}</dc:title>'
          '<dc:creator>ZeroBoard</dc:creator></cp:coreProperties>',
    )
    ..addText(
      'docProps/app.xml',
      '$_xmlHead<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
          '<Application>ZeroBoard</Application></Properties>',
    )
    ..addText('word/document.xml', document)
    ..addText('word/_rels/document.xml.rels', rels.toString())
    ..addText('word/styles.xml', _styles(settings));
  if (hasHeader) zip.addText('word/header1.xml', _runningPart(settings, header: true));
  if (hasFooter) zip.addText('word/footer1.xml', _runningPart(settings, header: false));
  for (final m in media.values) {
    zip.add('word/media/${m.file}', m.image.bytes);
  }
  return zip.finish();
}

/// The `w:jc` value for [a].
String docxAlign(CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => 'left',
      CanvasTextAlign.center => 'center',
      CanvasTextAlign.end => 'right',
      CanvasTextAlign.justify => 'both',
    };

String? _styleId(DocBlockKind k) => switch (k) {
      DocBlockKind.heading1 => 'Heading1',
      DocBlockKind.heading2 => 'Heading2',
      DocBlockKind.heading3 => 'Heading3',
      DocBlockKind.quote => 'Quote',
      _ => null,
    };

String _spacing(double value) => '<w:spacing w:line="${(value * 240).round()}" w:lineRule="auto"/>';

/// Name of the bookmark on the [n]th heading of the table of contents.
String _tocBookmark(int n) => '_Toc${100000 + n}';

String _textParagraph(DocBlock b, int position, DocSettings settings, String anchor, {int bookmark = -1}) {
  final listed = b.list != CanvasListStyle.none;
  final pPr = StringBuffer();
  final styleId = _styleId(b.kind);
  if (styleId != null) pPr.write('<w:pStyle w:val="$styleId"/>');
  final spacing = b.lineSpacing;
  if (spacing != null && spacing != settings.lineSpacing) pPr.write(_spacing(spacing));
  if (listed) pPr.write('<w:ind w:left="720" w:hanging="360"/>');
  if (b.align != CanvasTextAlign.start) pPr.write('<w:jc w:val="${docxAlign(b.align)}"/>');
  final out = StringBuffer('<w:p>');
  if (pPr.isNotEmpty) out.write('<w:pPr>$pPr</w:pPr>');
  if (anchor.isNotEmpty) out.write('<w:r>$anchor</w:r>');
  if (listed) {
    out.write('<w:r><w:t xml:space="preserve">${xmlEscape(listMarker(b.list, position))}</w:t></w:r>'
        '<w:r><w:tab/></w:r>');
  }
  if (bookmark >= 0) out.write('<w:bookmarkStart w:id="$bookmark" w:name="${_tocBookmark(bookmark)}"/>');
  final chars = expandRuns(b.runs, b.text.length);
  var i = 0;
  while (i < b.text.length) {
    final style = chars[i];
    var j = i + 1;
    while (j < b.text.length && chars[j] == style) {
      j++;
    }
    out.write(_run(b.kind, style, b.text.substring(i, j)));
    i = j;
  }
  if (bookmark >= 0) out.write('<w:bookmarkEnd w:id="$bookmark"/>');
  out.write('</w:p>');
  return out.toString();
}

/// The table of contents: its title and one line per heading, indented by
/// level, with a dotted leader up to the page number (a `PAGEREF` field to the
/// heading's bookmark, holding the estimated [pages] until Word updates it).
String _toc(DocBlock block, List<DocBlock> blocks, List<int> headings, Map<int, int> pages, int contentTwips) {
  final out = StringBuffer();
  final title = block.text.trim();
  if (title.isNotEmpty) {
    out.write('<w:p><w:pPr><w:keepNext/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr>'
        '<w:t xml:space="preserve">${xmlEscape(title)}</w:t></w:r></w:p>');
  }
  final entries = tocEntries(blocks);
  for (var k = 0; k < entries.length; k++) {
    final e = entries[k];
    final bold = e.level == 1 ? '<w:rPr><w:b/></w:rPr>' : '';
    final page = pages[headings[k]] ?? 1;
    out.write(
      '<w:p><w:pPr><w:tabs><w:tab w:val="right" w:leader="dot" w:pos="$contentTwips"/></w:tabs>'
      '<w:spacing w:after="40"/><w:ind w:left="${(e.level - 1) * 360}"/></w:pPr>'
      '<w:r>$bold<w:t xml:space="preserve">${xmlEscape(e.text)}</w:t></w:r>'
      '<w:r><w:tab/></w:r>'
      '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
      '<w:r><w:instrText xml:space="preserve"> PAGEREF ${_tocBookmark(k)} \\h </w:instrText></w:r>'
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
      '<w:r><w:t>$page</w:t></w:r>'
      '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>',
    );
  }
  return out.toString();
}

String _hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

/// One run: only what differs from the paragraph style's own look is written.
String _run(DocBlockKind kind, RunStyle style, String text) {
  final bold = style.bold ?? docKindBold(kind);
  final italic = style.italic ?? docKindItalic(kind);
  final rPr = StringBuffer();
  if (bold != docKindBold(kind)) rPr.write(bold ? '<w:b/>' : '<w:b w:val="0"/>');
  if (italic != docKindItalic(kind)) rPr.write(italic ? '<w:i/>' : '<w:i w:val="0"/>');
  if (style.strike ?? false) rPr.write('<w:strike/>');
  final color = style.color;
  if (color != null) rPr.write('<w:color w:val="${_hex(color)}"/>');
  final size = style.size;
  if (size != null) {
    final half = (size * 2).round();
    rPr.write('<w:sz w:val="$half"/><w:szCs w:val="$half"/>');
  }
  if (style.underline ?? false) rPr.write('<w:u w:val="single"/>');
  final marker = style.highlight;
  if (marker != null) rPr.write('<w:shd w:val="clear" w:color="auto" w:fill="${_hex(marker)}"/>');
  final props = rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>';
  return '<w:r>$props<w:t xml:space="preserve">${xmlEscape(text)}</w:t></w:r>';
}

String _imageParagraph(DocBlock b, String rid, String file, int n, int contentTwips) {
  final jc = b.align == CanvasTextAlign.start
      ? ''
      : '<w:pPr><w:jc w:val="${docxAlign(b.align)}"/></w:pPr>';
  return '<w:p>$jc<w:r>${_drawing(b, rid, file, n, contentTwips, anchored: false)}</w:r></w:p>';
}

/// The `w:drawing` of a picture: inline on its own line, or anchored to the
/// start or end edge with text wrapping around it.
String _drawing(DocBlock b, String rid, String file, int n, int contentTwips, {required bool anchored}) {
  final fraction = anchored ? math.min(b.fraction, maxWrapFraction) : b.fraction;
  final cx = (contentTwips * fraction * docxEmuPerTwip).round();
  final cy = (cx / b.aspect).round();
  const aNs = 'http://schemas.openxmlformats.org/drawingml/2006/main';
  final graphic = '<wp:docPr id="$n" name="Picture $n"/>'
      '<wp:cNvGraphicFramePr><a:graphicFrameLocks xmlns:a="$aNs" noChangeAspect="1"/></wp:cNvGraphicFramePr>'
      '<a:graphic xmlns:a="$aNs"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:pic><pic:nvPicPr><pic:cNvPr id="$n" name="${xmlEscape(file)}"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
      '</a:graphicData></a:graphic>';
  if (!anchored) {
    return '<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>$graphic</wp:inline></w:drawing>';
  }
  final side = b.align == CanvasTextAlign.end ? 'right' : 'left';
  return '<w:drawing><wp:anchor distT="0" distB="0" distL="114300" distR="114300" simplePos="0" '
      'relativeHeight="${251658240 + n}" behindDoc="0" locked="0" layoutInCell="1" allowOverlap="0">'
      '<wp:simplePos x="0" y="0"/>'
      '<wp:positionH relativeFrom="margin"><wp:align>$side</wp:align></wp:positionH>'
      '<wp:positionV relativeFrom="paragraph"><wp:posOffset>0</wp:posOffset></wp:positionV>'
      '<wp:extent cx="$cx" cy="$cy"/><wp:effectExtent l="0" t="0" r="0" b="0"/>'
      '<wp:wrapSquare wrapText="bothSides"/>$graphic</wp:anchor></w:drawing>';
}

/// The header or footer part: text and page number placed with tab stops
/// (start, centre, end), the number as a live `PAGE` field.
String _runningPart(DocSettings settings, {required bool header}) {
  final text = header ? settings.header : settings.footer;
  final textAlign = header ? settings.headerAlign : settings.footerAlign;
  final hasNumber = settings.pageNumber == (header ? DocPageNumber.header : DocPageNumber.footer);
  int slot(CanvasTextAlign a) => switch (a) {
        CanvasTextAlign.center => 1,
        CanvasTextAlign.end => 2,
        _ => 0,
      };
  const rPr = '<w:rPr><w:color w:val="595959"/><w:sz w:val="18"/><w:szCs w:val="18"/></w:rPr>';
  String run(String t) => '<w:r>$rPr<w:t xml:space="preserve">${xmlEscape(t)}</w:t></w:r>';
  String field(String instr) => '<w:r>$rPr<w:fldChar w:fldCharType="begin"/></w:r>'
      '<w:r>$rPr<w:instrText xml:space="preserve"> $instr </w:instrText></w:r>'
      '<w:r>$rPr<w:fldChar w:fldCharType="separate"/></w:r>'
      '<w:r>$rPr<w:t>1</w:t></w:r>'
      '<w:r>$rPr<w:fldChar w:fldCharType="end"/></w:r>';
  final number = StringBuffer(field('PAGE'));
  if (settings.numberStyle == DocNumberStyle.pageOfTotal) {
    number
      ..write(run(' / '))
      ..write(field('NUMPAGES'));
  }
  final slots = List<StringBuffer>.generate(3, (_) => StringBuffer());
  if (text.isNotEmpty) slots[slot(textAlign)].write(run(text));
  if (hasNumber) {
    final target = slots[slot(settings.numberAlign)];
    if (target.isNotEmpty) target.write(run('    '));
    target.write(number);
  }
  final width = docxTwips(settings.contentWidth);
  final tag = header ? 'hdr' : 'ftr';
  return '$_xmlHead<w:$tag xmlns:w="$_wNs" xmlns:r="$_rNs"><w:p><w:pPr>'
      '<w:tabs><w:tab w:val="center" w:pos="${width ~/ 2}"/><w:tab w:val="right" w:pos="$width"/></w:tabs>'
      '<w:spacing w:after="0"/></w:pPr>'
      '${slots[0]}<w:r><w:tab/></w:r>${slots[1]}<w:r><w:tab/></w:r>${slots[2]}'
      '</w:p></w:$tag>';
}

String _heading(String id, String name, DocBlockKind kind) {
  final half = (docExportPoints(kind) * 2).round();
  return '<w:style w:type="paragraph" w:styleId="$id"><w:name w:val="$name"/>'
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/></w:pPr>'
      '<w:rPr><w:b/><w:sz w:val="$half"/><w:szCs w:val="$half"/></w:rPr></w:style>';
}

String _styles(DocSettings settings) => '$_xmlHead<w:styles xmlns:w="$_wNs">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/>'
    '<w:sz w:val="${(docExportPoints(DocBlockKind.paragraph) * 2).round()}"/>'
    '<w:szCs w:val="${(docExportPoints(DocBlockKind.paragraph) * 2).round()}"/>'
    '<w:lang w:val="en-US" w:eastAsia="en-US" w:bidi="ar-SA"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="${(settings.lineSpacing * 240).round()}" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
    '</w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
    '${_heading('Heading1', 'heading 1', DocBlockKind.heading1)}'
    '${_heading('Heading2', 'heading 2', DocBlockKind.heading2)}'
    '${_heading('Heading3', 'heading 3', DocBlockKind.heading3)}'
    '<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/>'
    '<w:next w:val="Normal"/><w:qFormat/>'
    '<w:pPr><w:ind w:left="567" w:right="567"/></w:pPr><w:rPr><w:i/><w:iCs/></w:rPr></w:style>'
    '</w:styles>';
