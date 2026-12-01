import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/docs/domain/doc_settings.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Opens the page-setup sheet of the document [projectId]: view, paper,
/// margins, line spacing, header, footer and page numbers.
Future<void> showDocSettingsSheet(
  BuildContext context, {
  required String projectId,
  required ValueNotifier<DocView> view,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.55),
        child: DocSettingsSheet(projectId: projectId, view: view),
      ),
    );

/// Page setup of a document. Every change is applied (and saved) at once.
class DocSettingsSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const DocSettingsSheet({required this.projectId, required this.view, super.key});

  /// Document being set up.
  final String projectId;

  /// How the sheet is drawn on this device (changed from here, not saved in
  /// the document).
  final ValueNotifier<DocView> view;

  @override
  ConsumerState<DocSettingsSheet> createState() => _DocSettingsSheetState();
}

class _DocSettingsSheetState extends ConsumerState<DocSettingsSheet> {
  late final TextEditingController _header;
  late final TextEditingController _footer;

  @override
  void initState() {
    super.initState();
    final s = _settings;
    _header = TextEditingController(text: s.header);
    _footer = TextEditingController(text: s.footer);
  }

  @override
  void dispose() {
    _header.dispose();
    _footer.dispose();
    super.dispose();
  }

  DocsEditorNotifier get _notifier => ref.read(docsEditorProvider(widget.projectId).notifier);

  DocSettings get _settings =>
      ref.read(docsEditorProvider(widget.projectId)).value?.doc.settings ?? const DocSettings();

  void _set(DocSettings Function(DocSettings s) change) => _notifier.setSettings(change(_settings));

  String _paperLabel(AppLocalizations l10n, DocPaper p) => switch (p) {
        DocPaper.a4 => 'A4',
        DocPaper.a3 => 'A3',
        DocPaper.a5 => 'A5',
        DocPaper.letter => l10n.docsPaperLetter,
        DocPaper.legal => l10n.docsPaperLegal,
        DocPaper.oficio => l10n.docsPaperOficio,
        DocPaper.executive => l10n.docsPaperExecutive,
      };

  String _paperSize(DocPaper p) =>
      '${(p.widthPt / 72 * 2.54).toStringAsFixed(1)} × ${(p.heightPt / 72 * 2.54).toStringAsFixed(1)} cm';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Rebuild when the settings change (undo, for example).
    final s = ref.watch(docsEditorProvider(widget.projectId)).value?.doc.settings ?? const DocSettings();
    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              child,
            ],
          ),
        );
    Widget alignButtons(String key, CanvasTextAlign value, void Function(CanvasTextAlign) onChanged) =>
        SegmentedButton<CanvasTextAlign>(
          key: Key(key),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: CanvasTextAlign.start, icon: Icon(Icons.format_align_left)),
            ButtonSegment(value: CanvasTextAlign.center, icon: Icon(Icons.format_align_center)),
            ButtonSegment(value: CanvasTextAlign.end, icon: Icon(Icons.format_align_right)),
          ],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.first),
        );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        key: const Key('doc-settings-sheet'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.docsPageSetup, style: theme.textTheme.titleMedium)),
              IconButton(
                key: const Key('doc-settings-close'),
                tooltip: l10n.closeAction,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          section(
            l10n.docsView,
            ValueListenableBuilder<DocView>(
              valueListenable: widget.view,
              builder: (context, view, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<DocViewMode>(
                    key: const Key('doc-view-mode'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: DocViewMode.fit, label: Text(l10n.docsViewFit)),
                      ButtonSegment(value: DocViewMode.page, label: Text(l10n.docsViewPage)),
                    ],
                    selected: {view.mode},
                    onSelectionChanged: (v) => widget.view.value = view.copyWith(mode: v.first),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    view.mode == DocViewMode.fit ? l10n.docsViewFitNote : l10n.docsViewPageNote,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          section(
            l10n.docsPaper,
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in DocPaper.values)
                  ChoiceChip(
                    key: Key('doc-paper-${p.name}'),
                    label: Text('${_paperLabel(l10n, p)} · ${_paperSize(p)}'),
                    selected: s.paper == p,
                    onSelected: (_) => _set((x) => x.copyWith(paper: p)),
                  ),
              ],
            ),
          ),
          section(
            l10n.docsOrientation,
            SegmentedButton<bool>(
              key: const Key('doc-orientation'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.crop_portrait), label: Text(l10n.docsPortrait)),
                ButtonSegment(value: true, icon: const Icon(Icons.crop_landscape), label: Text(l10n.docsLandscape)),
              ],
              selected: {s.landscape},
              onSelectionChanged: (v) => _set((x) => x.copyWith(landscape: v.first)),
            ),
          ),
          section(
            l10n.docsMargins,
            SegmentedButton<DocMargin>(
              key: const Key('doc-margins'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: DocMargin.narrow, label: Text(l10n.docsMarginNarrow)),
                ButtonSegment(value: DocMargin.normal, label: Text(l10n.docsMarginNormal)),
                ButtonSegment(value: DocMargin.wide, label: Text(l10n.docsMarginWide)),
              ],
              selected: {s.margin},
              onSelectionChanged: (v) => _set((x) => x.copyWith(margin: v.first)),
            ),
          ),
          section(
            l10n.docsLineSpacingAll,
            SegmentedButton<double>(
              key: const Key('doc-line-spacing'),
              showSelectedIcon: false,
              segments: [
                for (final v in docLineSpacings) ButtonSegment(value: v, label: Text('$v')),
              ],
              selected: {docLineSpacings.contains(s.lineSpacing) ? s.lineSpacing : 1.15},
              onSelectionChanged: (v) => _set((x) => x.copyWith(lineSpacing: v.first)),
            ),
          ),
          section(
            l10n.docsHeaderText,
            Column(
              children: [
                TextField(
                  key: const Key('doc-header-text'),
                  controller: _header,
                  maxLength: 120,
                  decoration: InputDecoration(hintText: l10n.docsHeaderHint, counterText: ''),
                  onChanged: (v) => _set((x) => x.copyWith(header: v.replaceAll('\n', ' '))),
                ),
                const SizedBox(height: 8),
                alignButtons('doc-header-align', s.headerAlign, (a) => _set((x) => x.copyWith(headerAlign: a))),
              ],
            ),
          ),
          section(
            l10n.docsFooterText,
            Column(
              children: [
                TextField(
                  key: const Key('doc-footer-text'),
                  controller: _footer,
                  maxLength: 120,
                  decoration: InputDecoration(hintText: l10n.docsFooterHint, counterText: ''),
                  onChanged: (v) => _set((x) => x.copyWith(footer: v.replaceAll('\n', ' '))),
                ),
                const SizedBox(height: 8),
                alignButtons('doc-footer-align', s.footerAlign, (a) => _set((x) => x.copyWith(footerAlign: a))),
              ],
            ),
          ),
          section(
            l10n.docsPageNumber,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<DocPageNumber>(
                  key: const Key('doc-number-position'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: DocPageNumber.none, label: Text(l10n.docsNumberNone)),
                    ButtonSegment(value: DocPageNumber.header, label: Text(l10n.docsNumberHeader)),
                    ButtonSegment(value: DocPageNumber.footer, label: Text(l10n.docsNumberFooter)),
                  ],
                  selected: {s.pageNumber},
                  onSelectionChanged: (v) => _set((x) => x.copyWith(pageNumber: v.first)),
                ),
                if (s.pageNumber != DocPageNumber.none) ...[
                  const SizedBox(height: 8),
                  SegmentedButton<DocNumberStyle>(
                    key: const Key('doc-number-style'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: DocNumberStyle.plain, label: Text(l10n.docsNumberPlain)),
                      ButtonSegment(value: DocNumberStyle.pageOfTotal, label: Text(l10n.docsNumberOfTotal)),
                    ],
                    selected: {s.numberStyle},
                    onSelectionChanged: (v) => _set((x) => x.copyWith(numberStyle: v.first)),
                  ),
                  const SizedBox(height: 8),
                  alignButtons('doc-number-align', s.numberAlign, (a) => _set((x) => x.copyWith(numberAlign: a))),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('doc-title-page'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.docsTitlePage),
            subtitle: Text(l10n.docsTitlePageNote),
            value: s.titlePage,
            onChanged: (v) => _set((x) => x.copyWith(titlePage: v)),
          ),
        ],
      ),
    );
  }
}
