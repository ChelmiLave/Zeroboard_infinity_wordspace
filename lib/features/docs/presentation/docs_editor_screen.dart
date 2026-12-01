import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/docs/presentation/doc_view.dart';
import 'package:zeroboard/features/docs/presentation/docs_editor_notifier.dart';
import 'package:zeroboard/features/docs/presentation/export/docs_export_sheet.dart';
import 'package:zeroboard/features/docs/presentation/widgets/block_controller.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_format_bar.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_page.dart';
import 'package:zeroboard/features/docs/presentation/widgets/doc_settings_sheet.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Editor of a Docs project: the page with its blocks and, under it, the
/// format bar (which stays above the keyboard).
class DocsEditorScreen extends ConsumerStatefulWidget {
  /// Creates the editor for [projectId].
  const DocsEditorScreen({required this.projectId, required this.title, super.key});

  /// Project being edited.
  final String projectId;

  /// Project title shown in the app bar.
  final String title;

  @override
  ConsumerState<DocsEditorScreen> createState() => _DocsEditorScreenState();
}

class _DocsEditorScreenState extends ConsumerState<DocsEditorScreen> {
  /// Controller of the text block that was focused last; the format bar acts
  /// on it.
  final ValueNotifier<BlockController?> _active = ValueNotifier(null);

  /// How the sheet is drawn on this device.
  final ValueNotifier<DocView> _view = ValueNotifier(const DocView());

  @override
  void dispose() {
    _active.dispose();
    _view.dispose();
    super.dispose();
  }

  Future<void> _insertImage() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void fail(Failure f) =>
        messenger.showSnackBar(SnackBar(content: Text(failureMessage(l10n, f))));
    final picked = await ref.read(imagePickerGatewayProvider).pickImagePath();
    final String path;
    switch (picked) {
      case Err(:final failure):
        fail(failure);
        return;
      case Ok(:final value):
        if (value == null) return; // cancelled
        path = value;
    }
    final imported = await ref
        .read(assetRepositoryProvider)
        .importImage(projectId: widget.projectId, sourcePath: path);
    final Asset asset;
    switch (imported) {
      case Err(:final failure):
        fail(failure);
        return;
      case Ok(:final value):
        asset = value;
    }
    final image = await ref.read(canvasImageCacheProvider(widget.projectId)).ensure(asset.id);
    if (!mounted) return;
    final aspect = image == null || image.height == 0 ? 1.5 : image.width / image.height;
    final id = ref
        .read(docsEditorProvider(widget.projectId).notifier)
        .insertImage(asset.id, aspect);
    if (id == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.docsLimitBlocks)));
    }
  }

  void _openSettings() => unawaited(
        showDocSettingsSheet(context, projectId: widget.projectId, view: _view),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = docsEditorProvider(widget.projectId);
    final async = ref.watch(provider);
    final state = async.value;
    final notifier = ref.read(provider.notifier);
    final images = ref.watch(canvasImageCacheProvider(widget.projectId));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          if (state != null) ...[
            IconButton(
              tooltip: l10n.undo,
              icon: const Icon(Icons.undo),
              onPressed: state.canUndo ? notifier.undo : null,
            ),
            IconButton(
              tooltip: l10n.redo,
              icon: const Icon(Icons.redo),
              onPressed: state.canRedo ? notifier.redo : null,
            ),
            IconButton(
              key: const Key('doc-page-setup'),
              tooltip: l10n.docsPageSetup,
              icon: const Icon(Icons.tune),
              onPressed: _openSettings,
            ),
            IconButton(
              tooltip: l10n.exportTitle,
              icon: const Icon(Icons.ios_share),
              onPressed: () => unawaited(
                showDocsExportSheet(context, projectId: widget.projectId, title: widget.title),
              ),
            ),
            _SaveIndicator(status: state.status, onRetry: notifier.flush),
          ],
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => StateMessage(
          icon: Icons.error_outline,
          title: e is DocsLoadError ? failureMessage(l10n, e.failure) : l10n.loadError,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(provider),
        ),
        data: (_) => Column(
          children: [
            Expanded(
              child: ValueListenableBuilder<DocView>(
                valueListenable: _view,
                builder: (context, view, _) => Stack(
                  children: [
                    DocPage(
                      projectId: widget.projectId,
                      images: images,
                      active: _active,
                      view: view,
                      onOpenSettings: _openSettings,
                    ),
                    if (state?.range != null)
                      PositionedDirectional(
                        top: 8,
                        start: 16,
                        end: 16,
                        child: IgnorePointer(
                          child: Material(
                            key: const Key('doc-select-hint'),
                            color: Theme.of(context).colorScheme.inverseSurface.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Text(
                                l10n.docsSelectHint,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (view.mode == DocViewMode.page)
                      PositionedDirectional(
                        end: 8,
                        bottom: 8,
                        child: _ZoomControls(view: view, notifier: _view),
                      ),
                  ],
                ),
              ),
            ),
            DocFormatBar(
              projectId: widget.projectId,
              active: _active,
              onInsertImage: () => unawaited(_insertImage()),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveIndicator extends StatelessWidget {
  const _SaveIndicator({required this.status, required this.onRetry});

  final SaveStatus status;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (icon, label) = switch (status) {
      SaveStatus.saved => (Icons.check_circle_outline, l10n.noteSaved),
      SaveStatus.dirty => (Icons.edit_note, l10n.noteSaving),
      SaveStatus.saving => (Icons.sync, l10n.noteSaving),
      SaveStatus.error => (Icons.error_outline, l10n.canvasSaveError),
    };
    return Semantics(
      liveRegion: true,
      label: label,
      child: IconButton(
        key: const Key('save-status'),
        tooltip: label,
        icon: Icon(
          icon,
          color: status == SaveStatus.error ? Theme.of(context).colorScheme.error : null,
        ),
        onPressed: status == SaveStatus.error ? () => unawaited(onRetry()) : null,
      ),
    );
  }
}

/// Zoom buttons of the true-size page view.
class _ZoomControls extends StatelessWidget {
  const _ZoomControls({required this.view, required this.notifier});

  final DocView view;
  final ValueNotifier<DocView> notifier;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('doc-zoom-controls'),
      color: scheme.surface.withValues(alpha: 0.9),
      elevation: 2,
      borderRadius: BorderRadius.circular(20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const Key('doc-zoom-out'),
            tooltip: l10n.slidesZoomOut,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove),
            onPressed: view.zoomIndex > 0
                ? () => notifier.value = view.copyWith(zoomIndex: view.zoomIndex - 1)
                : null,
          ),
          Text('${(view.zoom * 100).round()}%', key: const Key('doc-zoom-label')),
          IconButton(
            key: const Key('doc-zoom-in'),
            tooltip: l10n.slidesZoomIn,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add),
            onPressed: view.zoomIndex < docZooms.length - 1
                ? () => notifier.value = view.copyWith(zoomIndex: view.zoomIndex + 1)
                : null,
          ),
        ],
      ),
    );
  }
}
