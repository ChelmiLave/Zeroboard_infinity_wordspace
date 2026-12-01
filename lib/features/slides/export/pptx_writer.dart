import 'dart:typed_data';

import 'package:zeroboard/core/export/xml_escape.dart';
import 'package:zeroboard/core/export/zip_writer.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/export/pptx_parts.dart';

export 'package:zeroboard/core/export/xml_escape.dart' show xmlEscape;

/// EMU (English Metric Units) per slide unit: 1920 units = 12192000 EMU.
const int pptxEmuPerUnit = 6350;

/// An image ready to embed: [extension] is `png`, `jpeg` or `gif`.
class PptxImage {
  /// Creates an image.
  const PptxImage(this.extension, this.bytes);

  /// File extension used inside the package.
  final String extension;

  /// Encoded image bytes.
  final Uint8List bytes;
}

const String _ns = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
const String _relNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const String _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

/// Builds an editable `.pptx` from [slides]: text and shapes stay objects
/// (not pictures); images listed in [images] by asset id are embedded.
/// Elements this export does not know (lines, strokes, note cards) are skipped.
Uint8List buildPptx({
  required String title,
  required List<Slide> slides,
  Map<String, PptxImage> images = const {},
}) {
  final zip = ZipWriter();
  final count = slides.length;
  final types = StringBuffer(pptxContentTypesHead);
  for (var k = 1; k <= count; k++) {
    types.write('<Override PartName="/ppt/slides/slide$k.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>');
  }
  types.write('</Types>');
  zip
    ..addText('[Content_Types].xml', types.toString())
    ..addText('_rels/.rels', pptxRootRels)
    ..addText('docProps/app.xml', pptxAppProps)
    ..addText(
      'docProps/core.xml',
      '$_xmlHead<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
      'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>${xmlEscape(title)}</dc:title>'
      '<dc:creator>ZeroBoard</dc:creator></cp:coreProperties>',
    )
    ..addText('ppt/slideMasters/slideMaster1.xml', pptxSlideMaster)
    ..addText('ppt/slideMasters/_rels/slideMaster1.xml.rels', pptxSlideMasterRels)
    ..addText('ppt/slideLayouts/slideLayout1.xml', pptxSlideLayout)
    ..addText('ppt/slideLayouts/_rels/slideLayout1.xml.rels', pptxSlideLayoutRels)
    ..addText('ppt/theme/theme1.xml', pptxTheme);

  final ids = StringBuffer();
  final rels = StringBuffer('<Relationship Id="rId1" Type="$_relNs/slideMaster" '
      'Target="slideMasters/slideMaster1.xml"/>');
  for (var k = 1; k <= count; k++) {
    ids.write('<p:sldId id="${255 + k}" r:id="rId${k + 1}"/>');
    rels.write('<Relationship Id="rId${k + 1}" Type="$_relNs/slide" Target="slides/slide$k.xml"/>');
  }
  rels.write('<Relationship Id="rId${count + 2}" Type="$_relNs/theme" Target="theme/theme1.xml"/>');
  zip
    ..addText(
      'ppt/presentation.xml',
      '$_xmlHead<p:presentation $_ns saveSubsetFonts="1"><p:sldMasterIdLst>'
      '<p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>$ids</p:sldIdLst>'
      '<p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
    )
    ..addText(
      'ppt/_rels/presentation.xml.rels',
      '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$rels</Relationships>',
    );

  final media = <String, String>{}; // asset id -> file name
  for (var k = 0; k < count; k++) {
    final slide = slides[k];
    final body = StringBuffer();
    final slideRels = StringBuffer('<Relationship Id="rId1" Type="$_relNs/slideLayout" '
        'Target="../slideLayouts/slideLayout1.xml"/>');
    var shapeId = 2;
    var relId = 2;
    for (final el in slide.elements) {
      if (el.kind == ElementKind.image) {
        final asset = el.assetId;
        final image = asset == null ? null : images[asset];
        if (asset == null || image == null) continue;
        final name = media.putIfAbsent(asset, () {
          final file = 'image${media.length + 1}.${image.extension}';
          zip.add('ppt/media/$file', image.bytes);
          return file;
        });
        final rid = 'rId${relId++}';
        slideRels.write('<Relationship Id="$rid" Type="$_relNs/image" Target="../media/$name"/>');
        body.write(_picture(el, shapeId++, rid));
      } else if (el.kind == ElementKind.text || _geometry(el.kind) != null) {
        body.write(_shape(el, shapeId++));
      }
    }
    zip
      ..addText(
        'ppt/slides/slide${k + 1}.xml',
        '$_xmlHead<p:sld $_ns><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="${_hex(slide.background)}"/>'
        '</a:solidFill><a:effectLst/></p:bgPr></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/>'
        '<p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>$body</p:spTree></p:cSld>'
        '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>',
      )
      ..addText(
        'ppt/slides/_rels/slide${k + 1}.xml.rels',
        '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$slideRels</Relationships>',
      );
  }
  return zip.finish();
}

int _emu(double units) => (units * pptxEmuPerUnit).round();

String _hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0');

String _color(int argb) {
  final a = (argb >> 24) & 0xFF;
  final alpha = a == 255 ? '' : '<a:alpha val="${(a / 255 * 100000).round()}"/>';
  return '<a:srgbClr val="${_hex(argb)}">$alpha</a:srgbClr>';
}

String? _geometry(ElementKind kind) => switch (kind) {
      ElementKind.rectangle || ElementKind.sticky => 'rect',
      ElementKind.roundedRect => 'roundRect',
      ElementKind.ellipse => 'ellipse',
      ElementKind.diamond => 'diamond',
      ElementKind.parallelogram => 'parallelogram',
      ElementKind.triangle => 'triangle',
      ElementKind.hexagon => 'hexagon',
      _ => null,
    };

String _xfrm(CanvasElement e) =>
    '<a:xfrm${e.rotation == 0 ? '' : ' rot="${(e.rotation * 60000).round()}"'}><a:off x="${_emu(e.x)}" y="${_emu(e.y)}"/><a:ext cx="${_emu(e.w)}" cy="${_emu(e.h)}"/></a:xfrm>';

String _picture(CanvasElement e, int id, String rid) =>
    '<p:pic><p:nvPicPr><p:cNvPr id="$id" name="Picture $id"/><p:cNvPicPr><a:picLocks noChangeAspect="1"/>'
    '</p:cNvPicPr><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/>'
    '</a:stretch></p:blipFill><p:spPr>${_xfrm(e)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>';

String _shape(CanvasElement e, int id) {
  final isText = e.kind == ElementKind.text;
  final String geometry;
  final String cNvSpPr;
  if (isText) {
    geometry = '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln>';
    cNvSpPr = '<p:cNvSpPr txBox="1"/>';
  } else {
    final fill = e.fill == null ? '<a:noFill/>' : '<a:solidFill>${_color(e.fill!)}</a:solidFill>';
    geometry = '<a:prstGeom prst="${_geometry(e.kind)}"><a:avLst/></a:prstGeom>$fill'
        '${e.strokeWidth <= 0 ? '<a:ln><a:noFill/></a:ln>' : '<a:ln w="${_emu(e.strokeWidth)}"><a:solidFill>${_color(e.stroke)}</a:solidFill></a:ln>'}';
    cNvSpPr = '<p:cNvSpPr/>';
  }
  final inset = _emu(10);
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Shape $id"/>$cNvSpPr<p:nvPr/></p:nvSpPr>'
      '<p:spPr>${_xfrm(e)}$geometry</p:spPr><p:txBody><a:bodyPr wrap="square" lIns="$inset" '
      'tIns="$inset" rIns="$inset" bIns="$inset" rtlCol="0" anchor="${isText ? 't' : 'ctr'}">'
      '<a:noAutofit/></a:bodyPr><a:lstStyle/>${_paragraphs(e)}</p:txBody></p:sp>';
}

String _paragraphs(CanvasElement e) {
  final paragraphs = textParagraphs(e.text);
  final chars = expandRuns(e.runs, e.text.length);
  final algn = switch (e.textAlign) {
    CanvasTextAlign.start => 'l',
    CanvasTextAlign.center => 'ctr',
    CanvasTextAlign.end => 'r',
    CanvasTextAlign.justify => 'just',
  };
  final sz = (e.fontSize * 50).round();
  final out = StringBuffer();
  final styles = lineListStyles(e, paragraphs.length);
  var offset = 0;
  var number = 0;
  var previous = CanvasListStyle.none;
  for (var line = 0; line < paragraphs.length; line++) {
    final p = paragraphs[line];
    final style = styles[line];
    final start = offset;
    offset += p.length + 1;
    final blank = p.trim().isEmpty;
    final listed = style != CanvasListStyle.none && !blank;
    if (!blank) {
      if (!listed) {
        previous = CanvasListStyle.none;
        number = 0;
      } else {
        if (style != previous) number = 0;
        number++;
        previous = style;
      }
    }
    var attrs = 'algn="$algn"';
    var inner = '<a:buNone/>';
    if (listed) {
      final margin = _emu(e.fontSize * 0.9);
      attrs += ' marL="$margin" indent="-$margin"';
      inner = switch (style) {
        CanvasListStyle.numbered => _autoNumber('arabicPeriod', number),
        CanvasListStyle.lettered => _autoNumber('alphaLcPeriod', number),
        CanvasListStyle.roman => _autoNumber('romanLcPeriod', number),
        CanvasListStyle.bullet => _bulletChar('•'),
        CanvasListStyle.dash => _bulletChar('–'),
        CanvasListStyle.arrow => _bulletChar('➤'),
        CanvasListStyle.check => _bulletChar('✓'),
        CanvasListStyle.none => '<a:buNone/>',
      };
    }
    final pPr = '<a:pPr $attrs>$inner</a:pPr>';
    if (p.isEmpty) {
      out.write('<a:p>$pPr<a:endParaRPr lang="en-US" sz="$sz"/></a:p>');
      continue;
    }
    out.write('<a:p>$pPr');
    var i = 0;
    while (i < p.length) {
      final style = _styleAt(e, chars, start + i);
      var j = i + 1;
      while (j < p.length && _styleAt(e, chars, start + j) == style) {
        j++;
      }
      final (b, it, u, s) = style;
      final rPr = StringBuffer('lang="en-US" sz="$sz"');
      if (b) rPr.write(' b="1"');
      if (it) rPr.write(' i="1"');
      if (u) rPr.write(' u="sng"');
      if (s) rPr.write(' strike="sngStrike"');
      out.write('<a:r><a:rPr $rPr dirty="0"><a:solidFill>${_color(e.textColor)}</a:solidFill></a:rPr>'
          '<a:t>${xmlEscape(p.substring(i, j))}</a:t></a:r>');
      i = j;
    }
    out.write('</a:p>');
  }
  return out.toString();
}

(bool, bool, bool, bool) _styleAt(CanvasElement e, List<RunStyle> chars, int index) {
  final r = index < chars.length ? chars[index] : RunStyle.none;
  return (r.bold ?? e.bold, r.italic ?? e.italic, r.underline ?? e.underline, r.strike ?? e.strike);
}

String _autoNumber(String type, int n) =>
    '<a:buFont typeface="+mj-lt"/><a:buAutoNum type="$type" startAt="$n"/>';

String _bulletChar(String c) => '<a:buFont typeface="Arial"/><a:buChar char="$c"/>';
