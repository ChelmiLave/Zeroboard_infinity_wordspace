import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';

/// Predefined arrangements a new slide can start from.
enum SlideLayout {
  /// Nothing on the slide.
  blank,

  /// Big centered title with a subtitle.
  title,

  /// Title and a bulleted body.
  titleContent,

  /// Title and two bodies side by side.
  twoColumns,

  /// Section divider: large heading and an accent bar.
  section,

  /// Title, an image area and a caption.
  imageCaption,
}

/// Placeholder texts (localized by the caller) used by [buildLayout].
class SlideTexts {
  /// Creates the texts.
  const SlideTexts({
    required this.title,
    required this.subtitle,
    required this.content,
    required this.column,
    required this.section,
    required this.caption,
    required this.image,
  });

  /// Title of a slide.
  final String title;

  /// Subtitle line.
  final String subtitle;

  /// Body line of a list.
  final String content;

  /// Column heading.
  final String column;

  /// Section heading.
  final String section;

  /// Caption under an image.
  final String caption;

  /// Label of the image area.
  final String image;
}

/// A color theme applicable to a whole deck.
class SlideTheme {
  /// Creates a theme.
  const SlideTheme({
    required this.id,
    required this.background,
    required this.text,
    required this.accent,
  });

  /// Stable key (also used for the localized name).
  final String id;

  /// Slide background (ARGB).
  final int background;

  /// Color of free text (ARGB).
  final int text;

  /// Accent for bars and shape fills (ARGB).
  final int accent;
}

/// Themes offered in the picker.
const List<SlideTheme> slideThemes = [
  SlideTheme(id: 'light', background: 0xFFFFFFFF, text: 0xFF172033, accent: 0xFF2F6FDE),
  SlideTheme(id: 'dark', background: 0xFF1F2A44, text: 0xFFFFFFFF, accent: 0xFFF2B134),
  SlideTheme(id: 'ocean', background: 0xFFE3F2FD, text: 0xFF0D2B4A, accent: 0xFF1E88E5),
  SlideTheme(id: 'forest', background: 0xFF1B3A2B, text: 0xFFF1F8E9, accent: 0xFF8BC34A),
  SlideTheme(id: 'sunset', background: 0xFFFFF1E0, text: 0xFF4A2511, accent: 0xFFE4572E),
];

/// Text color that reads well over [background].
int contrastingText(int background) {
  final r = (background >> 16) & 0xFF;
  final g = (background >> 8) & 0xFF;
  final b = background & 0xFF;
  final luminance = 0.299 * r + 0.587 * g + 0.114 * b;
  return luminance < 128 ? 0xFFFFFFFF : defaultInkColor;
}

CanvasElement _text(
  String id,
  String text, {
  required double x,
  required double y,
  required double w,
  required double h,
  required double size,
  required int color,
  bool bold = false,
  CanvasTextAlign align = CanvasTextAlign.start,
  CanvasListStyle list = CanvasListStyle.none,
}) =>
    CanvasElement(
      id: id,
      kind: ElementKind.text,
      x: x,
      y: y,
      w: w,
      h: h,
      text: text,
      fontSize: size,
      textColor: color,
      bold: bold,
      textAlign: align,
      listStyle: list,
    );

/// Elements of [layout] for a slide with [background]; [nextId] supplies ids.
List<CanvasElement> buildLayout(
  SlideLayout layout,
  SlideTexts t,
  int background,
  String Function() nextId, {
  int accent = 0xFF2F6FDE,
}) {
  final ink = contrastingText(background);
  switch (layout) {
    case SlideLayout.blank:
      return const [];
    case SlideLayout.title:
      return [
        _text(nextId(), t.title,
            x: 160, y: 330, w: 1600, h: 220, size: 120, color: ink, bold: true,
            align: CanvasTextAlign.center),
        _text(nextId(), t.subtitle,
            x: 160, y: 590, w: 1600, h: 120, size: 60, color: ink,
            align: CanvasTextAlign.center),
      ];
    case SlideLayout.titleContent:
      return [
        _text(nextId(), t.title, x: 120, y: 70, w: 1680, h: 150, size: 88, color: ink, bold: true),
        _text(nextId(), '${t.content}\n${t.content}\n${t.content}',
            x: 120, y: 260, w: 1680, h: 700, size: 60, color: ink,
            list: CanvasListStyle.bullet),
      ];
    case SlideLayout.twoColumns:
      return [
        _text(nextId(), t.title, x: 120, y: 70, w: 1680, h: 150, size: 88, color: ink, bold: true),
        _text(nextId(), '${t.column}\n${t.content}\n${t.content}',
            x: 120, y: 260, w: 810, h: 700, size: 52, color: ink, list: CanvasListStyle.bullet),
        _text(nextId(), '${t.column}\n${t.content}\n${t.content}',
            x: 990, y: 260, w: 810, h: 700, size: 52, color: ink, list: CanvasListStyle.bullet),
      ];
    case SlideLayout.section:
      return [
        CanvasElement(
          id: nextId(),
          kind: ElementKind.rectangle,
          x: 160,
          y: 400,
          w: 24,
          h: 280,
          fill: accent,
          stroke: accent,
          strokeWidth: 0,
        ),
        _text(nextId(), t.section,
            x: 230, y: 400, w: 1400, h: 280, size: 110, color: ink, bold: true),
      ];
    case SlideLayout.imageCaption:
      return [
        _text(nextId(), t.title, x: 120, y: 60, w: 1680, h: 140, size: 80, color: ink, bold: true),
        CanvasElement(
          id: nextId(),
          kind: ElementKind.roundedRect,
          x: 360,
          y: 230,
          w: 1200,
          h: 600,
          fill: 0xFFE6EBF2,
          stroke: 0xFFB8C2D3,
          strokeWidth: 3,
          text: t.image,
          fontSize: 48,
          textColor: 0xFF5B677A,
          textAlign: CanvasTextAlign.center,
        ),
        _text(nextId(), t.caption,
            x: 360, y: 860, w: 1200, h: 120, size: 44, color: ink,
            align: CanvasTextAlign.center),
      ];
  }
}

/// [doc] restyled with [theme]: every slide gets its background and free text
/// takes the theme's text color. Shapes and images keep their own colors.
SlideDocument themedDeck(SlideDocument doc, SlideTheme theme) => SlideDocument(
      slides: [
        for (final s in doc.slides)
          s.copyWith(
            background: theme.background,
            elements: [
              for (final e in s.elements)
                e.kind == ElementKind.text ? e.copyWith(textColor: theme.text) : e,
            ],
          ),
      ],
    );
