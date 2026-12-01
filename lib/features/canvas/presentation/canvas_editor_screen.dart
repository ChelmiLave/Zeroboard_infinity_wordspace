import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_clipboard.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/export/canvas_export_sheet.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_properties_panel.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/canvas_surface.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/note_picker_sheet.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_format_bar.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/tool_glyph.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Width from which the style panel is docked beside the canvas.
const double _dockedPanelBreakpoint = 840;

/// Default, smallest, largest and closing-threshold heights of the phone sheet.
const double _defaultSheetFraction = 0.4;
const double _minSheetFraction = 0.05;
const double _maxSheetFraction = 0.8;
const double _closeBelowFraction = 0.12;

/// Height of the sheet's header (handle, title, close).
const double _sheetHeaderHeight = 52;

/// Things the "Insert" menu can add at the center of the view.
enum InsertKind { sticky, image, note }

/// Canvas editor: surface, tools, undo/redo, autosave indicator and styling.
class CanvasEditorScreen extends ConsumerStatefulWidget {
  /// Creates the editor for [projectId], titled [title].
  const CanvasEditorScreen({
    required this.projectId,
    required this.title,
    super.key,
  });

  /// Project being edited (identity from the route path).
  final String projectId;

  /// Project title for the app bar.
  final String title;

  @override
  ConsumerState<CanvasEditorScreen> createState() => _CanvasEditorScreenState();
}

class _CanvasEditorScreenState extends ConsumerState<CanvasEditorScreen>
    with WidgetsBindingObserver {
  /// Whether the phone style sheet is shown.
  bool _sheetOpen = false;

  /// Current sheet height as a fraction of the available height. It is the
  /// size the user chose and is never changed by scrolling or navigating.
  double _sheetFraction = _defaultSheetFraction;

  /// Last fraction the user released above the closing threshold.
  double _sheetKept = _defaultSheetFraction;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The app may be killed in the background: persist pending edits now.
    if (state != AppLifecycleState.resumed) {
      unawaited(ref.read(canvasEditorProvider(widget.projectId).notifier).flush());
    }
  }

  /// Opens the style sheet with the size the user left it at.
  void _openStyleSheet() {
    if (_sheetOpen) return;
    setState(() {
      _sheetFraction = _sheetKept;
      _sheetOpen = true;
    });
  }

  void _closeStyleSheet() {
    if (!_sheetOpen) return;
    setState(() {
      _sheetOpen = false;
      _sheetFraction = _sheetKept;
    });
  }

  void _resizeSheet(double deltaPixels, double availableHeight) {
    setState(() {
      _sheetFraction = (_sheetFraction - deltaPixels / availableHeight)
          .clamp(_minSheetFraction, _maxSheetFraction);
    });
  }

  void _endResize() {
    if (_sheetFraction < _closeBelowFraction) {
      _closeStyleSheet(); // too small to be useful: put it away
    } else {
      _sheetKept = _sheetFraction;
    }
  }

  CanvasEditorNotifier get _notifier =>
      ref.read(canvasEditorProvider(widget.projectId).notifier);

  void _showLimit() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).canvasLimitReached)),
    );
  }

  void _showFailure(Failure failure) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(failureMessage(AppLocalizations.of(context), failure))),
    );
  }

  Future<void> _insert(InsertKind kind) {
    return switch (kind) {
      InsertKind.sticky => Future.sync(_insertSticky),
      InsertKind.image => _insertImage(),
      InsertKind.note => _insertNote(),
    };
  }

  void _insertSticky() {
    final id = _notifier.placeAndEdit(ElementKind.sticky, _notifier.viewCenterWorld());
    if (id == null) _showLimit();
  }

  Future<void> _insertNote() async {
    final noteId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const NotePickerSheet(),
    );
    if (!mounted || noteId == null) return;
    final id = _notifier.place(
      ElementKind.noteRef,
      _notifier.viewCenterWorld(),
      noteId: noteId,
    );
    if (id == null) _showLimit();
  }

  Future<void> _insertImage() async {
    final picked = await ref.read(imagePickerGatewayProvider).pickImagePath();
    if (!mounted) return;
    final String path;
    switch (picked) {
      case Err(:final failure):
        _showFailure(failure);
        return;
      case Ok(:final value):
        if (value == null) return; // cancelled
        path = value;
    }
    final imported = await ref
        .read(assetRepositoryProvider)
        .importImage(projectId: widget.projectId, sourcePath: path);
    if (!mounted) return;
    final Asset asset;
    switch (imported) {
      case Err(:final failure):
        _showFailure(failure);
        return;
      case Ok(:final value):
        asset = value;
    }
    final image = await ref.read(canvasImageCacheProvider(widget.projectId)).ensure(asset.id);
    if (!mounted) return;
    var width = 240.0;
    var height = 180.0;
    if (image != null) {
      // Longest side 320 world units, aspect ratio preserved.
      final k = 320 / math.max(image.width, image.height);
      width = image.width * k;
      height = image.height * k;
    }
    final id = _notifier.place(
      ElementKind.image,
      _notifier.viewCenterWorld(),
      assetId: asset.id,
      width: width,
      height: height,
    );
    if (id == null) _showLimit();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(canvasEditorProvider(widget.projectId));
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _dockedPanelBreakpoint;
    final landscape = size.width > size.height;
    // Nothing left to style: put the sheet away.
    ref.listen(
      canvasEditorProvider(widget.projectId)
          .select((a) => a.value?.selectedIds.isEmpty ?? true),
      (_, empty) {
        if (empty) _closeStyleSheet();
      },
    );
    // Editing on the canvas takes over from the sheet.
    ref.listen(
      canvasEditorProvider(widget.projectId).select((a) => a.value?.editingId),
      (_, id) {
        if (id != null) _closeStyleSheet();
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: async.value == null
            ? null
            : [
                _UndoRedo(projectId: widget.projectId),
                IconButton(
                  tooltip: l10n.resetView,
                  icon: const Icon(Icons.center_focus_strong_outlined),
                  onPressed: ref
                      .read(canvasEditorProvider(widget.projectId).notifier)
                      .resetView,
                ),
                IconButton(
                  tooltip: l10n.exportTitle,
                  icon: const Icon(Icons.ios_share),
                  onPressed: () => unawaited(
                    showCanvasExportSheet(
                      context,
                      projectId: widget.projectId,
                      title: widget.title,
                    ),
                  ),
                ),
                _SaveIndicator(projectId: widget.projectId),
              ],
      ),
      // Landscape keeps the tools on the side (see _Body) to leave the height
      // to the canvas.
      bottomNavigationBar: async.value == null || landscape
          ? null
          : SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(height: 1),
                  _QuickActions(
                    projectId: widget.projectId,
                    showStyleButton: !wide,
                    onOpenStyle: _openStyleSheet,
                  ),
                  _ToolBar(projectId: widget.projectId, onInsert: _insert),
                ],
              ),
            ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => StateMessage(
          icon: Icons.error_outline,
          title: e is CanvasLoadError
              ? failureMessage(l10n, e.failure)
              : l10n.loadError,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(canvasEditorProvider(widget.projectId)),
        ),
        data: (_) => LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              Positioned.fill(
                child: _Body(
                  projectId: widget.projectId,
                  landscape: landscape,
                  showStyleButton: !wide,
                  onInsert: _insert,
                  onOpenStyle: _openStyleSheet,
                ),
              ),
              if (_sheetOpen && !wide)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _StyleSheet(
                        projectId: widget.projectId,
                        height: math.max(
                          _sheetHeaderHeight,
                          _sheetFraction * box.maxHeight,
                        ),
                        onResize: (dy) => _resizeSheet(dy, box.maxHeight),
                        onResizeEnd: _endResize,
                        onClose: _closeStyleSheet,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.projectId,
    required this.landscape,
    required this.showStyleButton,
    required this.onInsert,
    required this.onOpenStyle,
  });

  final String projectId;

  /// Whether the tools go in a column on the right edge.
  final bool landscape;
  final bool showStyleButton;
  final void Function(InsertKind kind) onInsert;
  final VoidCallback onOpenStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= _dockedPanelBreakpoint;
    final isEmpty = ref.watch(
      canvasEditorProvider(projectId).select((a) => a.value?.doc.elements.isEmpty ?? true),
    );
    final surface = Stack(
      children: [
        Positioned.fill(
          child: CanvasSurface(projectId: projectId),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _EditFormatBar(projectId: projectId),
        ),
        if (isEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Text(
                  l10n.canvasEmptyHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF687386)),
                ),
              ),
            ),
          ),
      ],
    );
    // The docked panel only takes room while something is selected.
    final hasSelection = ref.watch(
      canvasEditorProvider(projectId).select((a) => a.value?.selectedIds.isNotEmpty ?? false),
    );
    final editing = ref.watch(
      canvasEditorProvider(projectId).select((a) => a.value?.editingId != null),
    );
    final showPanel = wide && hasSelection;
    // Selection actions share the rail with the tools while something is
    // selected (and nothing is being typed).
    final showQuick = hasSelection && !editing;
    if (!showPanel && !landscape) return SafeArea(bottom: false, child: surface);
    return SafeArea(
      bottom: false,
      child: Row(
        children: [
          Expanded(child: surface),
          if (showPanel) ...[
            const VerticalDivider(width: 1),
            SizedBox(width: 300, child: CanvasPropertiesPanel(projectId: projectId)),
          ],
          if (landscape) ...[
            const VerticalDivider(width: 1),
            // Tools and selection actions in one column on the right edge,
            // beside the style panel.
            SafeArea(
              left: false,
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: SizedBox(
                  key: const Key('side-rail'),
                  width: 64,
                  child: Column(
                    children: [
                      if (showQuick)
                        Expanded(
                          child: _QuickActions(
                            projectId: projectId,
                            showStyleButton: showStyleButton,
                            onOpenStyle: onOpenStyle,
                            axis: Axis.vertical,
                          ),
                        ),
                      Expanded(
                        child: _ToolBar(
                          projectId: projectId,
                          onInsert: onInsert,
                          axis: Axis.vertical,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The phone style panel: a sheet whose height the user sets by dragging its
/// header. The body scrolls on its own at any height and the sheet never
/// resizes by itself.
class _StyleSheet extends StatelessWidget {
  const _StyleSheet({
    required this.projectId,
    required this.height,
    required this.onResize,
    required this.onResizeEnd,
    required this.onClose,
  });

  final String projectId;
  final double height;
  final void Function(double deltaPixels) onResize;
  final VoidCallback onResizeEnd;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: Material(
        key: const Key('style-sheet'),
        color: theme.colorScheme.surface,
        elevation: 8,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            GestureDetector(
              key: const Key('style-sheet-handle'),
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => onResize(d.delta.dy),
              onVerticalDragEnd: (_) => onResizeEnd(),
              onVerticalDragCancel: onResizeEnd,
              child: SizedBox(
                height: _sheetHeaderHeight,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.styleTitle,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.closePanel,
                      icon: const Icon(Icons.keyboard_arrow_down),
                      onPressed: onClose,
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: CanvasPropertiesPanel(
                projectId: projectId,
                embedded: true,
                onNavigate: onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text format shown at the bottom of the canvas area (so just above the
/// keyboard) while a text is being typed. Closing the keyboard ends the edit
/// and the usual actions come back.
class _EditFormatBar extends ConsumerWidget {
  const _EditFormatBar({required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = canvasEditorProvider(projectId);
    final state = ref.watch(provider.select((a) => a.value));
    final editing = state?.editingId == null ? null : state!.doc.byId(state.editingId);
    if (editing == null) return const SizedBox.shrink();
    return Material(
      key: const Key('format-bar'),
      elevation: 3,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: TextFormatBar(element: editing, onChange: ref.read(provider.notifier).updateSelected),
      ),
    );
  }
}

/// Bar above the tools with the actions most used on a selection.
class _QuickActions extends ConsumerWidget {
  const _QuickActions({
    required this.projectId,
    required this.showStyleButton,
    required this.onOpenStyle,
    this.axis = Axis.horizontal,
  });

  /// Direction of the bar: a column on the side when the phone is landscape.
  final Axis axis;

  final String projectId;
  final bool showStyleButton;
  final VoidCallback onOpenStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = canvasEditorProvider(projectId);
    final state = ref.watch(provider.select((a) => a.value));
    final clipboardEmpty = ref.watch(canvasClipboardProvider.select((c) => c.isEmpty));
    if (state == null || state.selectedIds.isEmpty) return const SizedBox.shrink();
    final notifier = ref.read(provider.notifier);
    // While typing, the format bar floats above the keyboard instead.
    if (state.editingId != null) return const SizedBox.shrink();
    final selection = state.selection;
    final single = selection.length == 1 ? selection.single : null;
    final anyGrouped = selection.any((e) => e.groupId != null);
    return Container(
      key: const Key('quick-actions'),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: axis == Axis.horizontal
          ? const EdgeInsets.symmetric(horizontal: 8)
          : const EdgeInsets.symmetric(vertical: 8),
      child: Flex(
        direction: axis,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: axis,
              child: Flex(
                direction: axis,
                children: [
                  IconButton(
                    tooltip: l10n.deleteSelection,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: notifier.deleteSelected,
                  ),
                  IconButton(
                    tooltip: l10n.duplicate,
                    icon: const Icon(Icons.control_point_duplicate),
                    onPressed: notifier.duplicateSelected,
                  ),
                  IconButton(
                    tooltip: l10n.copy,
                    icon: const Icon(Icons.copy),
                    onPressed: notifier.copySelected,
                  ),
                  IconButton(
                    tooltip: l10n.paste,
                    icon: const Icon(Icons.content_paste),
                    onPressed: clipboardEmpty ? null : notifier.pasteClipboard,
                  ),
                  if (single != null && single.hasText)
                    IconButton(
                      tooltip: l10n.editText,
                      icon: const Icon(Icons.edit_note),
                      onPressed: () => notifier.startEditing(single.id),
                    ),
                  if (selection.length > 1)
                    IconButton(
                      tooltip: l10n.groupAction,
                      icon: const Icon(Icons.group_work_outlined),
                      onPressed: notifier.groupSelected,
                    ),
                  if (anyGrouped)
                    IconButton(
                      tooltip: l10n.ungroupAction,
                      icon: const Icon(Icons.layers_clear_outlined),
                      onPressed: notifier.ungroupSelected,
                    ),
                ],
              ),
            ),
          ),
          if (showStyleButton)
            IconButton.filledTonal(
              tooltip: l10n.styleTitle,
              icon: const Icon(Icons.tune),
              onPressed: onOpenStyle,
            ),
        ],
      ),
    );
  }
}

class _ToolBar extends ConsumerWidget {
  const _ToolBar({
    required this.projectId,
    required this.onInsert,
    this.axis = Axis.horizontal,
  });

  /// Direction of the bar: a column on the side when the phone is landscape.
  final Axis axis;

  final String projectId;
  final void Function(InsertKind kind) onInsert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = canvasEditorProvider(projectId);
    final tool = ref.watch(provider.select((a) => a.value?.tool ?? CanvasTool.select));
    final lastShape =
        ref.watch(provider.select((a) => a.value?.lastShape ?? CanvasTool.rectangle));
    final notifier = ref.read(provider.notifier);
    final stylusSeen = ref.watch(provider.select((a) => a.value?.stylusSeen ?? false));
    final fingerDraws = ref.watch(provider.select((a) => a.value?.fingerDraws ?? false));
    final tools = [
      (CanvasTool.select, Icons.near_me_outlined, l10n.toolSelect),
      (CanvasTool.multi, Icons.select_all, l10n.toolMulti),
      (CanvasTool.text, Icons.title, l10n.toolText),
      (CanvasTool.pen, Icons.edit_outlined, l10n.toolPen),
    ];
    final shapeActive = shapeTools.contains(tool);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Flex(
        direction: axis,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: axis,
              child: Flex(
                direction: axis,
                children: [
                  for (final (t, icon, label) in tools)
                    _ToolButton(
                      icon: icon,
                      label: label,
                      selected: t == tool,
                      onPressed: () => notifier.setTool(t),
                    ),
                  if (stylusSeen && (tool == CanvasTool.pen || tool == CanvasTool.arrow))
                    _ToolButton(
                      icon: Icons.touch_app_outlined,
                      label: l10n.fingerDraws,
                      selected: fingerDraws,
                      onPressed: () => notifier.setFingerDraws(value: !fingerDraws),
                    ),
                  Semantics(
                    selected: shapeActive,
                    child: PopupMenuButton<CanvasTool>(
                      tooltip: l10n.shapesTitle,
                      style: shapeActive
                          ? IconButton.styleFrom(
                              backgroundColor: Theme.of(context).colorScheme.primary,
                              foregroundColor: Theme.of(context).colorScheme.onPrimary,
                            )
                          : null,
                      icon: ToolGlyph(
                        tool: lastShape,
                        color: shapeActive ? Theme.of(context).colorScheme.onPrimary : null,
                      ),
                      onSelected: notifier.setTool,
                      itemBuilder: (_) => [
                        for (final t in shapeTools) ...[
                          if (t == CanvasTool.line) const PopupMenuDivider(),
                          PopupMenuItem(
                            value: t,
                            child: Row(
                              children: [
                                ToolGlyph(tool: t),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    _shapeLabel(l10n, t),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          PopupMenuButton<InsertKind>(
            tooltip: l10n.insertTitle,
            icon: const Icon(Icons.add_box_outlined),
            onSelected: onInsert,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: InsertKind.sticky,
                child: Text(l10n.insertSticky),
              ),
              PopupMenuItem(
                value: InsertKind.image,
                child: Text(l10n.insertImage),
              ),
              PopupMenuItem(
                value: InsertKind.note,
                child: Text(l10n.insertNote),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _shapeLabel(AppLocalizations l10n, CanvasTool tool) => switch (tool) {
      CanvasTool.rectangle => l10n.toolRectangle,
      CanvasTool.roundedRect => l10n.toolRounded,
      CanvasTool.ellipse => l10n.toolEllipse,
      CanvasTool.diamond => l10n.toolDiamond,
      CanvasTool.parallelogram => l10n.toolParallelogram,
      CanvasTool.triangle => l10n.toolTriangle,
      CanvasTool.hexagon => l10n.toolHexagon,
      CanvasTool.line => l10n.toolLine,
      CanvasTool.lineArrow => l10n.toolLineArrow,
      CanvasTool.arrow => l10n.toolArrow,
      CanvasTool.select => l10n.toolSelect,
      CanvasTool.text => l10n.toolText,
      CanvasTool.pen => l10n.toolPen,
      CanvasTool.multi => l10n.toolMulti,
    };

/// One tool: filled when active (shape and semantics, not only color).
class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: selected
          ? IconButton.filled(tooltip: label, icon: Icon(icon), onPressed: onPressed)
          : IconButton(tooltip: label, icon: Icon(icon), onPressed: onPressed),
    );
  }
}

class _UndoRedo extends ConsumerWidget {
  const _UndoRedo({required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = canvasEditorProvider(projectId);
    final canUndo = ref.watch(provider.select((a) => a.value?.canUndo ?? false));
    final canRedo = ref.watch(provider.select((a) => a.value?.canRedo ?? false));
    final notifier = ref.read(provider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.undo,
          icon: const Icon(Icons.undo),
          onPressed: canUndo ? notifier.undo : null,
        ),
        IconButton(
          tooltip: l10n.redo,
          icon: const Icon(Icons.redo),
          onPressed: canRedo ? notifier.redo : null,
        ),
      ],
    );
  }
}

class _SaveIndicator extends ConsumerWidget {
  const _SaveIndicator({required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = canvasEditorProvider(projectId);
    final status = ref.watch(provider.select((a) => a.value?.status));
    if (status == null) return const SizedBox.shrink();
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
        tooltip: label,
        icon: Icon(
          icon,
          color: status == SaveStatus.error ? Theme.of(context).colorScheme.error : null,
        ),
        onPressed: status == SaveStatus.error
            ? () => unawaited(ref.read(provider.notifier).flush())
            : null,
      ),
    );
  }
}
