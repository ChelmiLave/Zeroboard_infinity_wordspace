import 'package:flutter/foundation.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';

/// Paper sizes a document can be laid out on.
enum DocPaper {
  /// 210 × 297 mm.
  a4(595.28, 841.89),

  /// 297 × 420 mm.
  a3(841.89, 1190.55),

  /// 148 × 210 mm.
  a5(419.53, 595.28),

  /// Letter, 8.5 × 11 in.
  letter(612, 792),

  /// Legal, 8.5 × 14 in.
  legal(612, 1008),

  /// Oficio (Mexico), 8.5 × 13.4 in.
  oficio(612, 964),

  /// Executive, 7.25 × 10.5 in.
  executive(522, 756);

  const DocPaper(this.widthPt, this.heightPt);

  /// Width in points when upright.
  final double widthPt;

  /// Height in points when upright.
  final double heightPt;
}

/// Page margins, the same on all four sides.
enum DocMargin {
  /// 0.5 in.
  narrow(36),

  /// About 2.2 cm.
  normal(62),

  /// 1.25 in.
  wide(90);

  const DocMargin(this.points);

  /// Size in points.
  final double points;
}

/// Where the page number is written.
enum DocPageNumber {
  /// Not written.
  none,

  /// In the header.
  header,

  /// In the footer.
  footer,
}

/// How the page number reads.
enum DocNumberStyle {
  /// `3`.
  plain,

  /// `3 / 12`.
  pageOfTotal,
}

/// Line spacings the editor offers, as multiples of the font's line.
const List<double> docLineSpacings = [1, 1.15, 1.5, 2];

/// The text of a page number.
String docPageLabel(DocNumberStyle style, int page, int pages) =>
    style == DocNumberStyle.plain ? '$page' : '$page / $pages';

/// Page layout and running text of a whole document.
@immutable
final class DocSettings {
  /// Creates settings; the defaults are an upright A4 with normal margins.
  const DocSettings({
    this.paper = DocPaper.a4,
    this.landscape = false,
    this.margin = DocMargin.normal,
    this.lineSpacing = 1.15,
    this.header = '',
    this.footer = '',
    this.headerAlign = CanvasTextAlign.center,
    this.footerAlign = CanvasTextAlign.center,
    this.pageNumber = DocPageNumber.none,
    this.numberAlign = CanvasTextAlign.end,
    this.numberStyle = DocNumberStyle.plain,
    this.titlePage = false,
  });

  /// Paper size.
  final DocPaper paper;

  /// Whether the paper is turned sideways.
  final bool landscape;

  /// Page margins.
  final DocMargin margin;

  /// Default line spacing (multiple of the font's line).
  final double lineSpacing;

  /// Text at the top of every page (may be empty).
  final String header;

  /// Text at the bottom of every page (may be empty).
  final String footer;

  /// Alignment of [header].
  final CanvasTextAlign headerAlign;

  /// Alignment of [footer].
  final CanvasTextAlign footerAlign;

  /// Where the page number goes.
  final DocPageNumber pageNumber;

  /// Alignment of the page number.
  final CanvasTextAlign numberAlign;

  /// How the page number reads.
  final DocNumberStyle numberStyle;

  /// Whether the first page has no header, footer or number (a cover).
  final bool titlePage;

  /// Page width in points, after turning the paper.
  double get pageWidth => landscape ? paper.heightPt : paper.widthPt;

  /// Page height in points, after turning the paper.
  double get pageHeight => landscape ? paper.widthPt : paper.heightPt;

  /// Margin in points.
  double get marginPt => margin.points;

  /// Width of the text column in points.
  double get contentWidth => pageWidth - 2 * marginPt;

  /// Height of the text area of a page in points.
  double get contentHeight => pageHeight - 2 * marginPt;

  /// Copy with replaced fields.
  DocSettings copyWith({
    DocPaper? paper,
    bool? landscape,
    DocMargin? margin,
    double? lineSpacing,
    String? header,
    String? footer,
    CanvasTextAlign? headerAlign,
    CanvasTextAlign? footerAlign,
    DocPageNumber? pageNumber,
    CanvasTextAlign? numberAlign,
    DocNumberStyle? numberStyle,
    bool? titlePage,
  }) =>
      DocSettings(
        paper: paper ?? this.paper,
        landscape: landscape ?? this.landscape,
        margin: margin ?? this.margin,
        lineSpacing: lineSpacing ?? this.lineSpacing,
        header: header ?? this.header,
        footer: footer ?? this.footer,
        headerAlign: headerAlign ?? this.headerAlign,
        footerAlign: footerAlign ?? this.footerAlign,
        pageNumber: pageNumber ?? this.pageNumber,
        numberAlign: numberAlign ?? this.numberAlign,
        numberStyle: numberStyle ?? this.numberStyle,
        titlePage: titlePage ?? this.titlePage,
      );

  /// Whether the header area of a page [page] (1-based) has anything to show.
  bool headerShows(int page) =>
      !(titlePage && page == 1) && (header.isNotEmpty || pageNumber == DocPageNumber.header);

  /// Whether the footer area of a page [page] (1-based) has anything to show.
  bool footerShows(int page) =>
      !(titlePage && page == 1) && (footer.isNotEmpty || pageNumber == DocPageNumber.footer);

  /// JSON form; only what differs from the defaults is written.
  Map<String, Object?> toJson() {
    const d = DocSettings();
    return {
      if (paper != d.paper) 'p': paper.name,
      if (landscape) 'o': true,
      if (margin != d.margin) 'm': margin.name,
      if (lineSpacing != d.lineSpacing) 'ls': lineSpacing,
      if (header.isNotEmpty) 'h': header,
      if (footer.isNotEmpty) 'f': footer,
      if (headerAlign != d.headerAlign) 'ha': headerAlign.name,
      if (footerAlign != d.footerAlign) 'fa': footerAlign.name,
      if (pageNumber != d.pageNumber) 'pn': pageNumber.name,
      if (numberAlign != d.numberAlign) 'na': numberAlign.name,
      if (numberStyle != d.numberStyle) 'ns': numberStyle.name,
      if (titlePage) 'tp': true,
    };
  }

  /// Parses settings; anything missing or unknown takes its default.
  static DocSettings fromJson(Object? raw) {
    if (raw is! Map) return const DocSettings();
    const d = DocSettings();
    T pick<T extends Enum>(List<T> values, Object? key, T fallback) =>
        values.asNameMap()[key] ?? fallback;
    final spacing = raw['ls'];
    String text(Object? v) => v is String ? v.replaceAll('\n', ' ') : '';
    return DocSettings(
      paper: pick(DocPaper.values, raw['p'], d.paper),
      landscape: raw['o'] == true,
      margin: pick(DocMargin.values, raw['m'], d.margin),
      lineSpacing: spacing is num && spacing >= 1 && spacing <= 3 ? spacing.toDouble() : d.lineSpacing,
      header: text(raw['h']),
      footer: text(raw['f']),
      headerAlign: pick(CanvasTextAlign.values, raw['ha'], d.headerAlign),
      footerAlign: pick(CanvasTextAlign.values, raw['fa'], d.footerAlign),
      pageNumber: pick(DocPageNumber.values, raw['pn'], d.pageNumber),
      numberAlign: pick(CanvasTextAlign.values, raw['na'], d.numberAlign),
      numberStyle: pick(DocNumberStyle.values, raw['ns'], d.numberStyle),
      titlePage: raw['tp'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocSettings &&
      other.paper == paper &&
      other.landscape == landscape &&
      other.margin == margin &&
      other.lineSpacing == lineSpacing &&
      other.header == header &&
      other.footer == footer &&
      other.headerAlign == headerAlign &&
      other.footerAlign == footerAlign &&
      other.pageNumber == pageNumber &&
      other.numberAlign == numberAlign &&
      other.numberStyle == numberStyle &&
      other.titlePage == titlePage;

  @override
  int get hashCode => Object.hash(paper, landscape, margin, lineSpacing, header, footer,
      headerAlign, footerAlign, pageNumber, numberAlign, numberStyle, titlePage);
}
