import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_format.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_runs.dart';
import 'package:zeroboard/features/canvas/domain/canvas_text_style.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/format_panel.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_edit_session.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Applies a change to the element being formatted.
typedef ElementChange = void Function(CanvasElement Function(CanvasElement e) change);

/// Smallest and largest font size the format bar reaches.
const double minFontSize = 6;

/// See [minFontSize].
const double maxFontSize = 400;

/// Next font size when stepping [element]'s size up or down: about 10 % of
/// the current size (at least 1), kept within [minFontSize]..[maxFontSize].
double steppedFontSize(double current, {required bool bigger}) {
  final step = (current * 0.1).roundToDouble().clamp(1, 40).toDouble();
  return (bigger ? current + step : current - step).clamp(minFontSize, maxFontSize).toDouble();
}

/// Bold / italic / underline / strike-through, alignment, lists and size for
/// the text of [element]. Dumb: it only reports changes through [onChange].
///
/// While the text is being typed the keyboard is open, so the bar sits in a
/// [TextFieldTapRegion] and cannot take focus: using it never ends the edit.
class TextFormatBar extends StatefulWidget {
  /// Creates the bar. With [wrap] the buttons flow over several lines instead
  /// of scrolling sideways (used inside panels).
  const TextFormatBar({
    required this.element,
    required this.onChange,
    this.wrap = false,
    super.key,
  });

  /// Element being formatted.
  final CanvasElement element;

  /// Receives each change.
  final ElementChange onChange;

  /// Whether the buttons wrap instead of scrolling.
  final bool wrap;

  @override
  State<TextFormatBar> createState() => _TextFormatBarState();
}

class _TextFormatBarState extends State<TextFormatBar> {
  /// Which options are unfolded above the bar. They are in a panel that cannot
  /// take the focus (not a menu), so using them never ends the text edit.
  _Panel _panel = _Panel.none;

  CanvasElement get element => widget.element;
  ElementChange get onChange => widget.onChange;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditSession?>(
        valueListenable: TextEditSessionHub.current,
        builder: (context, session, _) => session == null
            ? _content(context, null)
            // The selection and its formatting change without the element
            // changing, so follow the text controller too.
            : ListenableBuilder(
                listenable: session.controller,
                builder: (context, _) => _content(context, session),
              ),
      );

  /// Whether [a] shows as on: for the selected text while some text is
  /// selected, otherwise for the whole element.
  bool _on(TextAttr a, TextEditSession? session) => session != null && session.hasSelection
      ? session.attrOnSelection(a, elementValue: elementAttr(element, a))
      : elementAttr(element, a);

  /// Formats the selection when there is one, otherwise the whole text.
  void _toggle(TextAttr a, TextEditSession? session) {
    if (session != null && session.hasSelection) {
      session.toggleOnSelection(a, elementValue: elementAttr(element, a));
      return;
    }
    final next = !elementAttr(element, a);
    session?.controller.clearAttr(a);
    onChange((x) => withWholeAttr(x, a, next));
  }

  /// Whether list [style] is on for the selected lines while typing, or for
  /// every line when only the object is selected.
  bool _listOn(CanvasListStyle style, TextEditSession? session) {
    if (session != null) return session.hasList(style);
    final lines = element.text.split('\n');
    return linesHaveList(lineListStyles(element, lines.length), lines, 0, lines.length - 1, style);
  }

  /// Sets or toggles a list style: on the selected lines while typing, on the
  /// whole text otherwise.
  void _list(CanvasListStyle style, TextEditSession? session, {required bool toggle}) {
    if (session != null) {
      if (toggle) {
        session.toggleList(style);
      } else {
        session.controller.setLines(style);
      }
      return;
    }
    final on = toggle && _listOn(style, null);
    onChange((x) => x.copyWith(listStyle: on ? CanvasListStyle.none : style));
  }

  /// The list style shown on the compact list button: the first one that is on.
  CanvasListStyle _activeList(TextEditSession? session) {
    for (final style in _listStyles) {
      if (_listOn(style, session)) return style;
    }
    return CanvasListStyle.none;
  }

  Widget _listIcon(CanvasListStyle style) => switch (style) {
        CanvasListStyle.none => const Icon(Icons.format_list_bulleted),
        CanvasListStyle.bullet => const Icon(Icons.format_list_bulleted),
        CanvasListStyle.numbered => const Icon(Icons.format_list_numbered),
        _ => Text(listMarker(style, 1), style: const TextStyle(fontSize: 18)),
      };

  IconData _alignIcon(CanvasTextAlign a, {required bool rtl}) => switch (a) {
        CanvasTextAlign.start => rtl ? Icons.format_align_right : Icons.format_align_left,
        CanvasTextAlign.center => Icons.format_align_center,
        CanvasTextAlign.end => rtl ? Icons.format_align_left : Icons.format_align_right,
        CanvasTextAlign.justify => Icons.format_align_justify,
      };

  String _alignLabel(AppLocalizations l10n, CanvasTextAlign a) => switch (a) {
        CanvasTextAlign.start => l10n.fmtAlignStart,
        CanvasTextAlign.center => l10n.fmtAlignCenter,
        CanvasTextAlign.end => l10n.fmtAlignEnd,
        CanvasTextAlign.justify => l10n.fmtAlignJustify,
      };

  void _toggle2(_Panel which) => setState(() => _panel = _panel == which ? _Panel.none : which);

  void _closePanel() {
    if (_panel != _Panel.none) setState(() => _panel = _Panel.none);
  }

  Widget _alignButton(AppLocalizations l10n, {required bool rtl}) {
    final current = element.textAlign;
    return _Toggle(
      keyName: 'fmt-align',
      tooltip: '${l10n.fmtAlign}: ${_alignLabel(l10n, current)}',
      icon: Icon(_alignIcon(current, rtl: rtl)),
      on: _panel == _Panel.align,
      onTap: () => _toggle2(_Panel.align),
    );
  }

  Widget _listButton(AppLocalizations l10n, TextEditSession? session) {
    final active = _activeList(session);
    return _Toggle(
      keyName: 'fmt-list',
      tooltip: '${l10n.fmtList}: ${_listLabel(l10n, active)}',
      icon: _listIcon(active),
      on: active != CanvasListStyle.none || _panel == _Panel.list,
      onTap: () => _toggle2(_Panel.list),
    );
  }

  List<PanelOption> _options(AppLocalizations l10n, TextEditSession? session, {required bool rtl}) {
    switch (_panel) {
      case _Panel.none:
        return const [];
      case _Panel.align:
        return [
          for (final a in CanvasTextAlign.values)
            PanelOption(
              keyName: 'fmt-align-${a.name}',
              label: _alignLabel(l10n, a),
              icon: Icon(_alignIcon(a, rtl: rtl)),
              selected: element.textAlign == a,
              onTap: () {
                onChange((x) => x.copyWith(textAlign: a));
                _closePanel();
              },
            ),
        ];
      case _Panel.list:
        return [
          for (final style in _listStyles)
            PanelOption(
              keyName: 'fmt-list-${style.name}',
              label: _listLabel(l10n, style),
              icon: style == CanvasListStyle.none ? const Icon(Icons.format_clear) : _listIcon(style),
              selected: style != CanvasListStyle.none && _listOn(style, session),
              onTap: () {
                _list(style, session, toggle: style != CanvasListStyle.none);
                _closePanel();
              },
            ),
        ];
    }
  }

  Widget _content(BuildContext context, TextEditSession? session) {
    final l10n = AppLocalizations.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final buttons = <Widget>[
      IconButton(
        key: const Key('fmt-smaller'),
        tooltip: l10n.slidesFontSmaller,
        icon: const Icon(Icons.text_decrease),
        onPressed: () => onChange(
          (x) => x.copyWith(fontSize: steppedFontSize(x.fontSize, bigger: false)),
        ),
      ),
      IconButton(
        key: const Key('fmt-bigger'),
        tooltip: l10n.slidesFontBigger,
        icon: const Icon(Icons.text_increase),
        onPressed: () => onChange(
          (x) => x.copyWith(fontSize: steppedFontSize(x.fontSize, bigger: true)),
        ),
      ),
      const _Gap(),
      _Toggle(
        keyName: 'fmt-bold',
        tooltip: l10n.fmtBold,
        icon: const Icon(Icons.format_bold),
        on: _on(TextAttr.bold, session),
        onTap: () => _toggle(TextAttr.bold, session),
      ),
      _Toggle(
        keyName: 'fmt-italic',
        tooltip: l10n.fmtItalic,
        icon: const Icon(Icons.format_italic),
        on: _on(TextAttr.italic, session),
        onTap: () => _toggle(TextAttr.italic, session),
      ),
      _Toggle(
        keyName: 'fmt-underline',
        tooltip: l10n.fmtUnderline,
        icon: const Icon(Icons.format_underlined),
        on: _on(TextAttr.underline, session),
        onTap: () => _toggle(TextAttr.underline, session),
      ),
      _Toggle(
        keyName: 'fmt-strike',
        tooltip: l10n.fmtStrike,
        icon: const Icon(Icons.strikethrough_s),
        on: _on(TextAttr.strike, session),
        onTap: () => _toggle(TextAttr.strike, session),
      ),
      const _Gap(),
      _alignButton(l10n, rtl: rtl),
      _listButton(l10n, session),
    ];
    return UpwardPanel(
      open: _panel != _Panel.none,
      options: _options(l10n, session, rtl: rtl),
      onClose: _closePanel,
      child: Semantics(
      container: true,
      label: l10n.fmtTextFormat,
      child: TextFieldTapRegion(
        child: ExcludeFocus(
          child: widget.wrap
              ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: buttons)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: buttons),
                ),
        ),
      ),
      ),
    );
  }
}

enum _Panel { none, align, list }

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => const SizedBox(width: 8, height: 32, child: VerticalDivider());
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.keyName,
    required this.tooltip,
    required this.icon,
    required this.on,
    required this.onTap,
  });

  final String keyName;
  final String tooltip;
  final Widget icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: on,
      child: IconButton(
        key: Key(keyName),
        tooltip: tooltip,
        isSelected: on,
        icon: icon,
        style: IconButton.styleFrom(
          backgroundColor: on ? scheme.primaryContainer : null,
          foregroundColor: on ? scheme.onPrimaryContainer : null,
        ),
        onPressed: onTap,
      ),
    );
  }
}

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
