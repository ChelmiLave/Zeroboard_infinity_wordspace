import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/format_panel.dart';
import 'package:zeroboard/features/docs/domain/doc_document.dart';
import 'package:zeroboard/features/docs/domain/doc_range.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/features/docs/presentation/widgets/block_controller.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Which group of options is unfolded above the bar.
enum _Panel { none, kind, color, highlight, align, list, spacing, insert }

/// Text colors offered (ARGB); the first entry of the panel is "automatic".
const List<int> docTextColors = [
  0xFFD32F2F,
  0xFFF57C00,
  0xFF388E3C,
  0xFF1976D2,
  0xFF7B1FA2,
  0xFF616161,
  0xFF000000,
];

/// Marker colors offered (ARGB).
const List<int> docHighlightColors = [
  0xFFFFF59D,
  0xFFA5D6A7,
  0xFF81D4FA,
  0xFFF48FB1,
  0xFFFFCC80,
  0xFFE0E0E0,
];

/// What the character tools act on: the text block being typed in, or a
/// selection across paragraphs.
class _CharTarget {
  const _CharTarget({
    required this.attrOn,
    required this.toggle,
    required this.step,
    required this.color,
    required this.setColor,
    required this.highlight,
    required this.setHighlight,
    required this.enabled,
  });

  final bool Function(TextAttr) attrOn;
  final void Function(TextAttr) toggle;
  final void Function({required bool bigger}) step;
  final int? color;
  final void Function(int?) setColor;
  final int? highlight;
  final void Function(int?) setHighlight;
  final bool enabled;
}

/// Formatting tools of the Docs editor, under the page (above the keyboard).
///
/// The bar keeps one row of buttons; the ones that offer a choice (block
/// type, colors, alignment, lists, spacing, insert) unfold their options in a
/// small panel *above* the bar, two rows tall at most, each option with a
/// short label. The panel never takes the focus, so using it never closes the
/// keyboard.
class DocFormatBar extends ConsumerStatefulWidget {
  /// Creates the bar for the document of [projectId].
  const DocFormatBar({
    required this.projectId,
    required this.active,
    required this.onInsertImage,
    super.key,
  });

  /// Project being edited.
  final String projectId;

  /// Controller of the text block that was focused last, if any.
  final ValueListenable<BlockController?> active;

  /// Asks for an image to insert.
  final VoidCallback onInsertImage;

  @override
  ConsumerState<DocFormatBar> createState() => _DocFormatBarState();
}

class _DocFormatBarState extends ConsumerState<DocFormatBar> {
  _Panel _panel = _Panel.none;

  /// The document's line spacing (read in build, used by the tools).
  double _docSpacing = 1.15;

  /// Whether the tools act on a selection across paragraphs (read in build).
  bool _range = false;

  DocsEditorNotifier get _notifier => ref.read(docsEditorProvider(widget.projectId).notifier);

  void _toggleOpen(_Panel which) => setState(() => _panel = _panel == which ? _Panel.none : which);

  void _close() {
    if (_panel != _Panel.none) setState(() => _panel = _Panel.none);
  }

  /// Whether a paragraph format tool can act: on the selection, or on the
  /// block with this [id].
  bool _can(String? id) => _range || id != null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(docsEditorProvider(widget.projectId)).value;
    final range = state?.range;
    _range = range != null;
    final rangeFirst = range == null || state == null ? null : resolveRange(state.doc.blocks, range);
    final block = rangeFirst != null ? state!.doc.blocks[rangeFirst.first] : state?.focused;
    _docSpacing = state?.doc.settings.lineSpacing ?? 1.15;
    final scheme = Theme.of(context).colorScheme;

    Widget rowFor(List<Widget> children) => Row(children: children);
    final Widget row;
    List<PanelOption> options = const [];
    if (range != null && state != null) {
      final target = _rangeTarget(state, range);
      row = rowFor(_rangeTools(l10n, state, range, block, target));
      options = _options(l10n, block, target);
    } else if (block != null && block.isImage) {
      row = rowFor(_imageTools(l10n, block));
      options = _options(l10n, block, null);
    } else if (block != null && !block.isText) {
      row = rowFor(_objectTools(l10n, block));
    } else {
      row = ValueListenableBuilder<BlockController?>(
        valueListenable: widget.active,
        builder: (context, controller, _) => controller == null
            ? rowFor(_textTools(l10n, block, _controllerTarget(null)))
            : ListenableBuilder(
                listenable: controller,
                builder: (context, _) => rowFor(_textTools(l10n, block, _controllerTarget(controller))),
              ),
      );
    }
    // The options of a text block depend on its controller (colors, sizes),
    // so the panel follows the same listenable.
    final Widget bar = Material(
      key: const Key('format-bar'),
      color: scheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Semantics(
          container: true,
          label: l10n.docsFormatBar,
          child: TextFieldTapRegion(
            child: ExcludeFocus(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
    if (range == null && (block == null || block.isText)) {
      return ValueListenableBuilder<BlockController?>(
        valueListenable: widget.active,
        builder: (context, controller, _) => controller == null
            ? _withPanel(bar, _options(l10n, block, _controllerTarget(null)))
            : ListenableBuilder(
                listenable: controller,
                builder: (context, _) => _withPanel(bar, _options(l10n, block, _controllerTarget(controller))),
              ),
      );
    }
    return _withPanel(bar, options);
  }

  Widget _withPanel(Widget bar, List<PanelOption> options) => UpwardPanel(
        open: _panel != _Panel.none && options.isNotEmpty,
        options: options,
        onClose: _close,
        child: bar,
      );

  // ---- targets ----------------------------------------------------------------------

  _CharTarget _controllerTarget(BlockController? c) => _CharTarget(
        attrOn: (a) => c?.attrOn(a) ?? false,
        toggle: (a) => c?.toggleAttr(a),
        step: ({required bool bigger}) => c?.stepSize(bigger: bigger),
        color: c?.colorValue,
        setColor: (v) => c?.setColor(v),
        highlight: c?.highlightValue,
        setHighlight: (v) => c?.setHighlight(v),
        enabled: c != null,
      );

  _CharTarget _rangeTarget(DocsEditorState state, DocRange range) => _CharTarget(
        attrOn: (a) => rangeAttrOn(state.doc.blocks, range, a),
        toggle: _notifier.rangeToggleAttr,
        step: ({required bool bigger}) => _notifier.rangeStepSize(bigger: bigger),
        color: rangeCommonValue<int>(state.doc.blocks, range, (s, _) => s.color),
        setColor: _notifier.rangeSetColor,
        highlight: rangeCommonValue<int>(state.doc.blocks, range, (s, _) => s.highlight),
        setHighlight: _notifier.rangeSetHighlight,
        enabled: true,
      );

  // ---- paragraph actions (block, or every paragraph of a selection) --------------------

  void _setKind(String? id, DocBlockKind k) =>
      _range ? _notifier.rangeSetKind(k) : _notifier.setKind(id!, k);

  void _setAlign(String? id, CanvasTextAlign a) =>
      _range ? _notifier.rangeSetAlign(a) : _notifier.setAlign(id!, a);

  void _setList(String? id, CanvasListStyle l) =>
      _range ? _notifier.rangeSetList(l) : _notifier.setList(id!, l);

  void _setSpacing(String? id, double? v) =>
      _range ? _notifier.rangeSetLineSpacing(v) : _notifier.setLineSpacing(id!, v);

  /// Starts selecting across paragraphs, with the paragraph in focus selected.
  void _startSelecting(DocBlock? block) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (block != null && block.isText) {
      _notifier.selectRange(DocRange(block.id, 0, block.id, block.text.length));
    } else {
      _notifier.selectAll();
    }
  }

  Future<void> _copy(AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _notifier.selectedText()));
    messenger.showSnackBar(SnackBar(content: Text(l10n.docsCopied), duration: const Duration(seconds: 1)));
  }

  void _limit(AppLocalizations l10n) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(l10n.docsLimitBlocks)));

  // ---- the row ------------------------------------------------------------------------

  /// A button of the row; those that open a panel show it as on while open.
  Widget _tool(
    String key,
    String tip,
    Widget icon, {
    required VoidCallback? onTap,
    bool on = false,
    bool danger = false,
  }) =>
      _Tool(keyName: key, tooltip: tip, icon: icon, on: on, danger: danger, onTap: onTap);

  Widget _opener(String key, String tip, Widget icon, _Panel which, {bool lit = false, bool enabled = true}) => _Tool(
        keyName: key,
        tooltip: tip,
        icon: icon,
        on: _panel == which || lit,
        onTap: enabled ? () => _toggleOpen(which) : null,
        opens: true,
      );

  List<Widget> _charTools(AppLocalizations l10n, _CharTarget t) {
    Widget attr(String key, String tip, IconData icon, TextAttr a) => _tool(
          key,
          tip,
          Icon(icon),
          on: t.attrOn(a),
          onTap: t.enabled ? () => t.toggle(a) : null,
        );
    return [
      _tool('fmt-smaller', l10n.slidesFontSmaller, const Icon(Icons.text_decrease),
          onTap: t.enabled ? () => t.step(bigger: false) : null),
      _tool('fmt-bigger', l10n.slidesFontBigger, const Icon(Icons.text_increase),
          onTap: t.enabled ? () => t.step(bigger: true) : null),
      attr('fmt-bold', l10n.fmtBold, Icons.format_bold, TextAttr.bold),
      attr('fmt-italic', l10n.fmtItalic, Icons.format_italic, TextAttr.italic),
      attr('fmt-underline', l10n.fmtUnderline, Icons.format_underlined, TextAttr.underline),
      attr('fmt-strike', l10n.fmtStrike, Icons.strikethrough_s, TextAttr.strike),
      _opener(
        'doc-color',
        l10n.docsTextColor,
        _ColorMark(icon: Icons.format_color_text, color: t.color),
        _Panel.color,
        enabled: t.enabled,
      ),
      _opener(
        'doc-highlight',
        l10n.docsHighlight,
        _ColorMark(icon: Icons.border_color, color: t.highlight),
        _Panel.highlight,
        enabled: t.enabled,
      ),
    ];
  }

  List<Widget> _paragraphTools(AppLocalizations l10n, DocBlock? block) {
    final id = block?.id;
    final enabled = _can(id);
    final align = block?.align ?? CanvasTextAlign.start;
    final list = block?.list ?? CanvasListStyle.none;
    return [
      _opener('doc-kind', '${l10n.docsBlockType}: ${_kindLabel(l10n, block?.kind ?? DocBlockKind.paragraph)}',
          _kindIcon(block?.kind ?? DocBlockKind.paragraph), _Panel.kind, enabled: enabled),
      _opener('fmt-align', '${l10n.fmtAlign}: ${_alignLabel(l10n, align)}', Icon(_alignIcon(align)),
          _Panel.align, enabled: enabled),
      _opener('fmt-list', '${l10n.fmtList}: ${_listLabel(l10n, list)}', _listIcon(list), _Panel.list,
          lit: list != CanvasListStyle.none, enabled: enabled),
      _opener('doc-spacing', l10n.docsLineSpacing, const Icon(Icons.format_line_spacing), _Panel.spacing,
          lit: block?.lineSpacing != null, enabled: enabled),
    ];
  }

  List<Widget> _textTools(AppLocalizations l10n, DocBlock? block, _CharTarget t) => [
        ..._paragraphTools(l10n, block).take(1),
        const _Gap(),
        ..._charTools(l10n, t),
        const _Gap(),
        ..._paragraphTools(l10n, block).skip(1),
        const _Gap(),
        _tool('doc-select', l10n.docsSelect, const Icon(Icons.highlight_alt), onTap: () => _startSelecting(block)),
        _opener('doc-insert', l10n.docsInsert, const Icon(Icons.add_box_outlined), _Panel.insert),
      ];

  List<Widget> _rangeTools(
    AppLocalizations l10n,
    DocsEditorState state,
    DocRange range,
    DocBlock? first,
    _CharTarget t,
  ) {
    final empty = rangeIsEmpty(state.doc.blocks, range);
    return [
      _tool('doc-range-done', l10n.docsDoneSelecting, const Icon(Icons.check),
          onTap: () => _notifier.selectRange(null)),
      const _Gap(),
      ..._paragraphTools(l10n, first).take(1),
      ..._charTools(l10n, t),
      const _Gap(),
      ..._paragraphTools(l10n, first).skip(1),
      const _Gap(),
      _tool('doc-range-all', l10n.docsSelectAll, const Icon(Icons.select_all), onTap: _notifier.selectAll),
      _tool('doc-range-copy', l10n.copy, const Icon(Icons.content_copy),
          onTap: empty ? null : () => unawaited(_copy(l10n))),
      _tool('doc-range-cut', l10n.docsCut, const Icon(Icons.content_cut),
          onTap: empty
              ? null
              : () async {
                  await _copy(l10n);
                  _notifier.deleteRange();
                }),
      _tool('doc-range-delete', l10n.docsDeleteSelection, const Icon(Icons.delete_outline),
          danger: true, onTap: empty ? null : _notifier.deleteRange),
    ];
  }

  // ---- the panels ---------------------------------------------------------------------

  List<PanelOption> _options(AppLocalizations l10n, DocBlock? block, _CharTarget? t) {
    final id = block?.id;
    switch (_panel) {
      case _Panel.none:
        return const [];
      case _Panel.kind:
        final current = block?.kind ?? DocBlockKind.paragraph;
        return [
          for (final k in _textKinds)
            PanelOption(
              keyName: 'doc-kind-${k.name}',
              label: _kindLabel(l10n, k),
              icon: _kindIcon(k),
              selected: current == k,
              onTap: () {
                _setKind(id, k);
                _close();
              },
            ),
        ];
      case _Panel.align:
        final current = block?.align ?? CanvasTextAlign.start;
        return [
          for (final a in CanvasTextAlign.values)
            PanelOption(
              keyName: 'fmt-align-${a.name}',
              label: _alignLabel(l10n, a),
              icon: Icon(_alignIcon(a)),
              selected: current == a,
              onTap: () {
                _setAlign(id, a);
                _close();
              },
            ),
        ];
      case _Panel.list:
        final current = block?.list ?? CanvasListStyle.none;
        return [
          for (final style in _listStyles)
            PanelOption(
              keyName: 'fmt-list-${style.name}',
              label: _listLabel(l10n, style),
              icon: style == CanvasListStyle.none ? const Icon(Icons.format_clear) : _listIcon(style),
              selected: style != CanvasListStyle.none && current == style,
              onTap: () {
                // Choosing the style the block already has turns it off.
                _setList(id, current == style ? CanvasListStyle.none : style);
                _close();
              },
            ),
        ];
      case _Panel.spacing:
        final own = block?.lineSpacing;
        String label(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toString();
        return [
          PanelOption(
            keyName: 'doc-spacing-default',
            label: '${l10n.docsSpacingDefault} (${label(_docSpacing)})',
            icon: const Icon(Icons.format_clear),
            selected: own == null,
            onTap: () {
              _setSpacing(id, null);
              _close();
            },
          ),
          for (var i = 0; i < docLineSpacings.length; i++)
            PanelOption(
              keyName: 'doc-spacing-$i',
              label: label(docLineSpacings[i]),
              icon: Text(label(docLineSpacings[i]), style: const TextStyle(fontSize: 16)),
              selected: own == docLineSpacings[i],
              onTap: () {
                _setSpacing(id, docLineSpacings[i]);
                _close();
              },
            ),
        ];
      case _Panel.color:
        if (t == null) return const [];
        return [
          PanelOption(
            keyName: 'doc-color-auto',
            label: l10n.docsColorAuto,
            icon: const Icon(Icons.format_color_reset),
            selected: t.color == null,
            onTap: () {
              t.setColor(null);
              _close();
            },
          ),
          for (final c in docTextColors) _swatch('doc-color-$c', c, selected: t.color == c, onTap: () {
            t.setColor(c);
            _close();
          }),
        ];
      case _Panel.highlight:
        if (t == null) return const [];
        return [
          PanelOption(
            keyName: 'doc-highlight-none',
            label: l10n.docsHighlightNone,
            icon: const Icon(Icons.format_color_reset),
            selected: t.highlight == null,
            onTap: () {
              t.setHighlight(null);
              _close();
            },
          ),
          for (final c in docHighlightColors) _swatch('doc-highlight-$c', c, selected: t.highlight == c, onTap: () {
            t.setHighlight(c);
            _close();
          }),
        ];
      case _Panel.insert:
        return [
          PanelOption(
            keyName: 'doc-insert-image',
            label: l10n.docsImageShort,
            icon: const Icon(Icons.image_outlined),
            onTap: () {
              _close();
              widget.onInsertImage();
            },
          ),
          PanelOption(
            keyName: 'doc-insert-break',
            label: l10n.docsBreakShort,
            icon: const Icon(Icons.insert_page_break_outlined),
            onTap: () {
              _close();
              if (_notifier.insertPageBreak() == null) _limit(l10n);
            },
          ),
          PanelOption(
            keyName: 'doc-insert-toc',
            label: l10n.docsTocShort,
            icon: const Icon(Icons.toc),
            onTap: () {
              _close();
              if (_notifier.insertToc(l10n.docsTocTitle) == null) _limit(l10n);
            },
          ),
        ];
    }
  }

  PanelOption _swatch(String key, int argb, {required bool selected, required VoidCallback onTap}) => PanelOption(
        keyName: key,
        label: '',
        icon: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: Color(argb),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.black26),
          ),
        ),
        selected: selected,
        onTap: onTap,
      );

  // ---- page break / table of contents tools ------------------------------------------

  List<Widget> _objectTools(AppLocalizations l10n, DocBlock block) => [
        _tool(
          'doc-object-delete',
          block.kind == DocBlockKind.toc ? l10n.docsDeleteToc : l10n.docsDeleteBreak,
          const Icon(Icons.delete_outline),
          danger: true,
          onTap: () => _notifier.deleteBlock(block.id),
        ),
      ];

  // ---- image tools ------------------------------------------------------------------------

  List<Widget> _imageTools(AppLocalizations l10n, DocBlock image) => [
        _tool('doc-image-smaller', l10n.docsImageSmaller, const Icon(Icons.zoom_out),
            onTap: () => _notifier.setImageFraction(image.id, image.fraction - 0.2)),
        _tool('doc-image-larger', l10n.docsImageLarger, const Icon(Icons.zoom_in),
            onTap: () => _notifier.setImageFraction(image.id, image.fraction + 0.2)),
        const _Gap(),
        _opener('fmt-align', '${l10n.fmtAlign}: ${_alignLabel(l10n, image.align)}',
            Icon(_alignIcon(image.align)), _Panel.align),
        _tool(
          'doc-image-wrap',
          image.wraps ? l10n.docsImageNoWrap : l10n.docsImageWrap,
          const Icon(Icons.wrap_text),
          on: image.wraps,
          onTap: () => _notifier.setImageWrap(image.id, wrap: !image.wraps),
        ),
        const _Gap(),
        _tool('doc-image-delete', l10n.docsDeleteImage, const Icon(Icons.delete_outline),
            danger: true, onTap: () => _notifier.deleteBlock(image.id)),
      ];
}

/// An icon with a small bar under it showing the color in use.
class _ColorMark extends StatelessWidget {
  const _ColorMark({required this.icon, required this.color});

  final IconData icon;
  final int? color;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 1),
          Container(
            width: 20,
            height: 4,
            decoration: BoxDecoration(
              color: color == null ? Colors.transparent : Color(color!),
              border: color == null ? Border.all(color: Colors.black26) : null,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
      );
}

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 8, height: 32, child: VerticalDivider());
}

class _Tool extends StatelessWidget {
  const _Tool({
    required this.keyName,
    required this.tooltip,
    required this.icon,
    required this.on,
    required this.onTap,
    this.danger = false,
    this.opens = false,
  });

  final String keyName;
  final String tooltip;
  final Widget icon;
  final bool on;
  final VoidCallback? onTap;
  final bool danger;

  /// Whether the button opens a panel (a small arrow marks it).
  final bool opens;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: on,
      child: IconButton(
        key: Key(keyName),
        tooltip: tooltip,
        isSelected: on,
        icon: opens
            ? Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  icon,
                  Positioned(
                    right: -9,
                    bottom: -3,
                    child: Icon(Icons.arrow_drop_up, size: 14, color: scheme.onSurfaceVariant),
                  ),
                ],
              )
            : icon,
        style: IconButton.styleFrom(
          backgroundColor: on ? scheme.primaryContainer : null,
          foregroundColor: on ? scheme.onPrimaryContainer : (danger ? scheme.error : null),
        ),
        onPressed: onTap,
      ),
    );
  }
}

const List<DocBlockKind> _textKinds = [
  DocBlockKind.paragraph,
  DocBlockKind.heading1,
  DocBlockKind.heading2,
  DocBlockKind.heading3,
  DocBlockKind.quote,
];

const List<CanvasListStyle> _listStyles = [
  CanvasListStyle.bullet,
  CanvasListStyle.numbered,
  CanvasListStyle.dash,
  CanvasListStyle.arrow,
  CanvasListStyle.check,
  CanvasListStyle.lettered,
  CanvasListStyle.roman,
  CanvasListStyle.none,
];

Widget _kindIcon(DocBlockKind k) => switch (k) {
      DocBlockKind.paragraph => const Icon(Icons.notes),
      DocBlockKind.heading1 => const Text('H1', style: TextStyle(fontWeight: FontWeight.bold)),
      DocBlockKind.heading2 => const Text('H2', style: TextStyle(fontWeight: FontWeight.bold)),
      DocBlockKind.heading3 => const Text('H3', style: TextStyle(fontWeight: FontWeight.bold)),
      DocBlockKind.quote => const Icon(Icons.format_quote),
      DocBlockKind.image => const Icon(Icons.image_outlined),
      DocBlockKind.pageBreak => const Icon(Icons.insert_page_break_outlined),
      DocBlockKind.toc => const Icon(Icons.toc),
    };

String _kindLabel(AppLocalizations l10n, DocBlockKind k) => switch (k) {
      DocBlockKind.paragraph => l10n.docsParagraph,
      DocBlockKind.heading1 => l10n.docsHeading1,
      DocBlockKind.heading2 => l10n.docsHeading2,
      DocBlockKind.heading3 => l10n.docsHeading3,
      DocBlockKind.quote => l10n.docsQuote,
      DocBlockKind.image => l10n.docsInsertImage,
      DocBlockKind.pageBreak => l10n.docsPageBreak,
      DocBlockKind.toc => l10n.docsToc,
    };

IconData _alignIcon(CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => Icons.format_align_left,
      CanvasTextAlign.center => Icons.format_align_center,
      CanvasTextAlign.end => Icons.format_align_right,
      CanvasTextAlign.justify => Icons.format_align_justify,
    };

String _alignLabel(AppLocalizations l10n, CanvasTextAlign a) => switch (a) {
      CanvasTextAlign.start => l10n.fmtAlignStart,
      CanvasTextAlign.center => l10n.fmtAlignCenter,
      CanvasTextAlign.end => l10n.fmtAlignEnd,
      CanvasTextAlign.justify => l10n.fmtAlignJustify,
    };

Widget _listIcon(CanvasListStyle s) => switch (s) {
      CanvasListStyle.none || CanvasListStyle.bullet => const Icon(Icons.format_list_bulleted),
      CanvasListStyle.numbered => const Icon(Icons.format_list_numbered),
      _ => Text(listMarker(s, 1), style: const TextStyle(fontSize: 18)),
    };

String _listLabel(AppLocalizations l10n, CanvasListStyle s) => switch (s) {
      CanvasListStyle.none => l10n.fmtListNone,
      CanvasListStyle.bullet => l10n.fmtListBullet,
      CanvasListStyle.dash => l10n.fmtListDash,
      CanvasListStyle.arrow => l10n.fmtListArrow,
      CanvasListStyle.check => l10n.fmtListCheck,
      CanvasListStyle.numbered => l10n.fmtListNumbered,
      CanvasListStyle.lettered => l10n.fmtListLettered,
      CanvasListStyle.roman => l10n.fmtListRoman,
    };
