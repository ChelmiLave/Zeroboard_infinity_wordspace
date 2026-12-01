import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/canvas_export.dart';
import 'package:zeroboard/features/canvas/domain/canvas_geometry.dart';
import 'package:zeroboard/features/canvas/domain/note_preview.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_area_picker.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_exporter.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Opens the export sheet for the canvas [projectId], titled [title].
Future<void> showCanvasExportSheet(
  BuildContext context, {
  required String projectId,
  required String title,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => CanvasExportSheet(projectId: projectId, title: title),
  );
}

enum _Phase { idle, running, done, failed }

/// Chooses format, area and resolution, exports with progress and then offers
/// to share or save the file.
class CanvasExportSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const CanvasExportSheet({required this.projectId, required this.title, super.key});

  /// Canvas being exported.
  final String projectId;

  /// Project title (file name).
  final String title;

  @override
  ConsumerState<CanvasExportSheet> createState() => _CanvasExportSheetState();
}

class _CanvasExportSheetState extends ConsumerState<CanvasExportSheet> {
  CanvasExportFormat _format = CanvasExportFormat.png;
  CanvasExportScope _scope = CanvasExportScope.all;

  /// Area the user drew, in world units, once chosen.
  Rect2? _customArea;
  CanvasExportQuality _quality = CanvasExportQuality.high;
  _Phase _phase = _Phase.idle;
  double _progress = 0;
  Failure? _failure;
  ExportedFile? _file;
  final GlobalKey _shareKey = GlobalKey();

  CanvasEditorNotifier get _notifier =>
      ref.read(canvasEditorProvider(widget.projectId).notifier);

  Rect2? _region() {
    final doc = ref.read(canvasEditorProvider(widget.projectId)).value?.doc;
    if (doc == null) return null;
    final view = _notifier.viewSize;
    return exportRegion(
      scope: _scope,
      elements: doc.elements,
      viewport: doc.viewport,
      viewWidth: view.width,
      viewHeight: view.height,
      custom: _customArea,
    );
  }

  /// Opens the area picker; keeps the previous area when it is cancelled.
  Future<void> _pickArea() async {
    final picked = await showCanvasAreaPicker(
      context,
      projectId: widget.projectId,
      initial: _customArea,
    );
    if (picked == null || !mounted) return;
    _edit(() {
      _customArea = picked;
      _scope = CanvasExportScope.custom;
    });
  }

  /// Applies an option change; a finished or failed export goes back to idle.
  void _edit(VoidCallback change) {
    setState(() {
      change();
      if (_phase == _Phase.done || _phase == _Phase.failed) {
        _phase = _Phase.idle;
        _failure = null;
        _file = null;
      }
    });
  }

  Future<void> _run() async {
    final l10n = AppLocalizations.of(context);
    final direction = Directionality.of(context);
    final doc = ref.read(canvasEditorProvider(widget.projectId)).value?.doc;
    final region = _region();
    if (doc == null || region == null) {
      setState(() {
        _phase = _Phase.failed;
        _failure = const ExportFailure('export_empty');
      });
      return;
    }
    setState(() {
      _phase = _Phase.running;
      _progress = 0;
      _failure = null;
    });
    final job = CanvasExportJob(
      title: widget.title,
      elements: doc.elements,
      region: region,
      format: _format,
      quality: _quality,
      trim: _scope == CanvasExportScope.all,
      images: ref.read(canvasImageCacheProvider(widget.projectId)),
      notes: ref.read(notePreviewsProvider).value ?? const <String, NotePreview>{},
      textDirection: direction,
      noteUnavailableLabel: l10n.noteUnavailable,
      imageUnavailableLabel: l10n.imageUnavailable,
    );
    final result = await ref.read(canvasExportServiceProvider).export(
      job,
      onProgress: (v) {
        if (mounted) setState(() => _progress = v);
      },
    );
    if (!mounted) return;
    switch (result) {
      case Err(:final failure):
        setState(() {
          _phase = _Phase.failed;
          _failure = failure;
        });
      case Ok(:final value):
        setState(() {
          _phase = _Phase.done;
          _file = value;
        });
    }
  }

  Future<void> _share() async {
    final file = _file;
    if (file == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final box = _shareKey.currentContext?.findRenderObject();
    final origin = box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null;
    final result = await ref.read(exportShareGatewayProvider).shareFile(
          path: file.path,
          mimeType: file.format.mimeType,
          subject: widget.title,
          origin: origin,
        );
    if (result is Err<void> && mounted) {
      messenger.showSnackBar(SnackBar(content: Text(failureMessage(l10n, result.failure))));
    }
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final name = file.path.split(RegExp(r'[\\/]')).last;
    final result = await ref.read(exportShareGatewayProvider).saveFileAs(path: file.path, fileName: name);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        if (value != null) messenger.showSnackBar(SnackBar(content: Text(l10n.exportSaved)));
      case Err(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failureMessage(l10n, failure))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Rebuild when the document changes (e.g. elements added meanwhile).
    ref.watch(canvasEditorProvider(widget.projectId).select((a) => a.value?.doc.elements));
    final busy = _phase == _Phase.running;
    final region = _region();
    final size = region == null ? null : exportSize(region, _quality);
    return PopScope(
      canPop: !busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          key: const Key('export-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.exportTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Text(l10n.exportFormat, style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<CanvasExportFormat>(
              key: const Key('export-format'),
              segments: [
                for (final f in CanvasExportFormat.canvasFormats)
                  ButtonSegment(value: f, label: Text(f.extension.toUpperCase())),
              ],
              selected: {_format},
              onSelectionChanged:
                  busy ? null : (s) => _edit(() => _format = s.first),
            ),
            const SizedBox(height: 16),
            Text(l10n.exportScope, style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<CanvasExportScope>(
              key: const Key('export-scope'),
              segments: [
                ButtonSegment(
                  value: CanvasExportScope.all,
                  label: Text(l10n.exportScopeAll),
                ),
                ButtonSegment(
                  value: CanvasExportScope.visible,
                  label: Text(l10n.exportScopeVisible),
                ),
                ButtonSegment(
                  value: CanvasExportScope.custom,
                  label: Text(l10n.exportScopeCustom),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: busy
                  ? null
                  : (s) {
                      final next = s.first;
                      // Nothing chosen yet: go straight to drawing the area.
                      if (next == CanvasExportScope.custom && _customArea == null) {
                        unawaited(_pickArea());
                      } else {
                        _edit(() => _scope = next);
                      }
                    },
            ),
            if (_scope == CanvasExportScope.custom)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('export-change-area'),
                  onPressed: busy ? null : () => unawaited(_pickArea()),
                  icon: const Icon(Icons.crop),
                  label: Text(l10n.exportAreaChange),
                ),
              ),
            const SizedBox(height: 16),
            Text(l10n.exportQuality, style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<CanvasExportQuality>(
              key: const Key('export-quality'),
              segments: [
                ButtonSegment(
                  value: CanvasExportQuality.low,
                  label: Text(l10n.exportQualityLow),
                ),
                ButtonSegment(
                  value: CanvasExportQuality.medium,
                  label: Text(l10n.exportQualityMedium),
                ),
                ButtonSegment(
                  value: CanvasExportQuality.high,
                  label: Text(l10n.exportQualityHigh),
                ),
              ],
              selected: {_quality},
              onSelectionChanged: busy ? null : (s) => _edit(() => _quality = s.first),
            ),
            const SizedBox(height: 12),
            if (size == null)
              Text(l10n.exportEmpty, key: const Key('export-empty'))
            else ...[
              Text(l10n.exportSizeInfo(size.width > size.height ? size.width : size.height)),
              if (size.reduced) Text(l10n.exportReduced, style: theme.textTheme.bodySmall),
            ],
            if (_format == CanvasExportFormat.pdf)
              Text(l10n.exportPdfNote, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            ..._footer(l10n, theme, canExport: size != null),
          ],
        ),
      ),
    );
  }

  List<Widget> _footer(AppLocalizations l10n, ThemeData theme, {required bool canExport}) {
    switch (_phase) {
      case _Phase.running:
        return [
          Text(l10n.exportWorking),
          const SizedBox(height: 8),
          LinearProgressIndicator(key: const Key('export-progress'), value: _progress),
        ];
      case _Phase.done:
        final file = _file!;
        final name = file.path.split(RegExp(r'[\\/]')).last;
        return [
          Text(l10n.exportReady, style: theme.textTheme.titleSmall),
          Text(
            l10n.exportReadyBody(name, file.width, file.height, _formatBytes(file.sizeBytes)),
            key: const Key('export-result'),
          ),
          if (file.reduced) Text(l10n.exportReduced, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: _shareKey,
            onPressed: () => unawaited(_share()),
            icon: const Icon(Icons.ios_share),
            label: Text(l10n.exportShare),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('export-save'),
            onPressed: () => unawaited(_save()),
            icon: const Icon(Icons.save_alt),
            label: Text(l10n.exportSave),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.exportClose),
          ),
        ];
      case _Phase.idle:
      case _Phase.failed:
        return [
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                failureMessage(l10n, _failure!),
                key: const Key('export-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          FilledButton(
            key: const Key('export-run'),
            onPressed: canExport ? () => unawaited(_run()) : null,
            child: Text(l10n.exportAction),
          ),
        ];
    }
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
