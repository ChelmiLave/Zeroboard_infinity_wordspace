import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/theme/canvas_colors.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/canvas/domain/asset.dart';
import 'package:zeroboard/core/utilities/save_status.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_image_cache.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_format_bar.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/widgets/state_message.dart';
import 'package:zeroboard/features/slides/domain/slide_document.dart';
import 'package:zeroboard/features/slides/presentation/export/slides_export_sheet.dart';
import 'package:zeroboard/features/slides/presentation/slides_editor_notifier.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_templates_sheet.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_presentation_screen.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_surface.dart';
import 'package:zeroboard/features/slides/presentation/widgets/slide_view.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Editor of a Slides project: page, tools and the slide strip.
class SlidesEditorScreen extends ConsumerStatefulWidget {
  /// Creates the editor for [projectId].
  const SlidesEditorScreen({required this.projectId, required this.title, super.key});

  /// Project being edited.
  final String projectId;

  /// Project title shown in the app bar.
  final String title;

  @override
  ConsumerState<SlidesEditorScreen> createState() => _SlidesEditorScreenState();
}

class _SlidesEditorScreenState extends ConsumerState<SlidesEditorScreen> {
  void _present(SlidesEditorState s, CanvasImageCache images) {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => SlidePresentationScreen(
        slides: s.doc.slides,
        images: images,
        initialIndex: s.index,
      ),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = slidesEditorProvider(widget.projectId);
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
              tooltip: l10n.exportTitle,
              icon: const Icon(Icons.ios_share),
              onPressed: () => unawaited(showSlidesExportSheet(
                context,
                projectId: widget.projectId,
                title: widget.title,
                images: images,
              )),
            ),
            IconButton(
              tooltip: l10n.slidesPresent,
              icon: const Icon(Icons.slideshow),
              onPressed: () => _present(state, images),
            ),
            _SaveIndicator(status: state.status, onRetry: notifier.flush),
          ],
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => StateMessage(
          icon: Icons.error_outline,
          title: e is SlidesLoadError ? failureMessage(l10n, e.failure) : l10n.loadError,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(provider),
        ),
        data: (s) => _EditorBody(
          projectId: widget.projectId,
          state: s,
          images: images,
        ),
      ),
    );
  }
}

/// Lays the page, tools and slide strip out for the available space: stacked
/// on portrait, side by side (strip left, tools right) on landscape so the
/// page keeps as much room as possible.
class _EditorBody extends StatelessWidget {
  const _EditorBody({
    required this.projectId,
    required this.state,
    required this.images,
  });

  final String projectId;
  final SlidesEditorState state;
  final CanvasImageCache images;

  @override
  Widget build(BuildContext context) {
    // The page takes every pixel the tools leave: zooming grows the slide
    // over all of that room, not inside a small rectangle.
    final page = SlideSurface(projectId: projectId, images: images);
    final sel = state.selected;
    final editing = state.editingId != null;
    final format = sel != null && sel.hasText
        ? _FormatRow(projectId: projectId, element: sel)
        : null;
    // The room under the page stays the same whether or not the text tools
    // show, so the page does not change size (and the slide does not move)
    // when something gets selected.
    final reserved = format ?? const SizedBox(height: _formatRowHeight);
    // While typing, the keyboard needs the room: only the page and the text
    // format stay. Closing the keyboard ends the edit and everything returns.
    if (editing) {
      return Column(children: [Expanded(child: page), ?format]);
    }
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    if (!landscape) {
      return Column(
        children: [
          Expanded(child: page),
          reserved,
          _ElementBar(projectId: projectId, state: state, axis: Axis.horizontal),
          _SlideStrip(
            projectId: projectId,
            state: state,
            images: images,
            axis: Axis.horizontal,
          ),
        ],
      );
    }
    return Row(
      children: [
        _SlideStrip(
          projectId: projectId,
          state: state,
          images: images,
          axis: Axis.vertical,
        ),
        Expanded(
          child: Column(children: [Expanded(child: page), reserved]),
        ),
        _ElementBar(projectId: projectId, state: state, axis: Axis.vertical),
      ],
    );
  }
}

/// Text format of the selected element, under the page (above the keyboard
/// while typing).
/// Fixed height of the text tools row (also the room kept for it).
const double _formatRowHeight = 56;

class _FormatRow extends ConsumerWidget {
  const _FormatRow({required this.projectId, required this.element});

  final String projectId;
  final CanvasElement element;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(slidesEditorProvider(projectId).notifier);
    return Material(
      key: const Key('format-bar'),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SizedBox(
        height: _formatRowHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextFormatBar(element: element, onChange: notifier.updateSelected),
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

/// Tools to add things and, when something is selected, to change it.
class _ElementBar extends ConsumerWidget {
  const _ElementBar({required this.projectId, required this.state, required this.axis});

  final String projectId;
  final SlidesEditorState state;
  final Axis axis;

  void _add(BuildContext context, WidgetRef ref, ElementKind kind) {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final id = ref.read(slidesEditorProvider(projectId).notifier).addElement(kind);
    if (id == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.slidesLimitElements)));
    }
  }

  Future<void> _addImage(BuildContext context, WidgetRef ref) async {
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
        .importImage(projectId: projectId, sourcePath: path);
    final Asset asset;
    switch (imported) {
      case Err(:final failure):
        fail(failure);
        return;
      case Ok(:final value):
        asset = value;
    }
    final image = await ref.read(canvasImageCacheProvider(projectId)).ensure(asset.id);
    final id = ref
        .read(slidesEditorProvider(projectId).notifier)
        .addImage(asset.id, image?.width.toDouble() ?? 0, image?.height.toDouble() ?? 0);
    if (id == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.slidesLimitElements)));
    }
  }

  Future<void> _color(BuildContext context, void Function(int argb) apply) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (_) => const _ColorDialog(),
    );
    if (picked != null) apply(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(slidesEditorProvider(projectId).notifier);
    final sel = state.selected;
    final insert = <Widget>[
      _ToolButton(
        key: const Key('add-text'),
        icon: Icons.title,
        label: l10n.slidesAddTextShort,
        tooltip: l10n.slidesAddText,
        onPressed: () => _add(context, ref, ElementKind.text),
      ),
      _ToolButton(
        key: const Key('add-rectangle'),
        icon: Icons.crop_square,
        label: l10n.slidesShapeRectangleShort,
        tooltip: l10n.slidesShapeRectangle,
        onPressed: () => _add(context, ref, ElementKind.rectangle),
      ),
      _ToolButton(
        key: const Key('add-rounded'),
        icon: Icons.rounded_corner,
        label: l10n.slidesShapeRoundedShort,
        tooltip: l10n.slidesShapeRounded,
        onPressed: () => _add(context, ref, ElementKind.roundedRect),
      ),
      _ToolButton(
        key: const Key('add-ellipse'),
        icon: Icons.circle_outlined,
        label: l10n.slidesShapeEllipseShort,
        tooltip: l10n.slidesShapeEllipse,
        onPressed: () => _add(context, ref, ElementKind.ellipse),
      ),
      _ToolButton(
        key: const Key('add-image'),
        icon: Icons.image_outlined,
        label: l10n.slidesAddImageShort,
        tooltip: l10n.slidesAddImage,
        onPressed: () => unawaited(_addImage(context, ref)),
      ),
    ];
    final actions = <Widget>[
      if (sel != null && sel.hasText) ...[
        _ToolButton(
          key: const Key('edit-text'),
          icon: Icons.edit,
          label: l10n.slidesEditTextShort,
          tooltip: l10n.slidesEditText,
          onPressed: () => notifier.startEditing(sel.id),
        ),
        _ToolButton(
          icon: Icons.format_color_text,
          label: l10n.slidesTextColorShort,
          tooltip: l10n.slidesTextColor,
          onPressed: () => unawaited(_color(context, notifier.setTextColor)),
        ),
      ],
      if (sel != null && sel.isShape) ...[
        _ToolButton(
          icon: Icons.format_color_fill,
          label: l10n.slidesFillColorShort,
          tooltip: l10n.slidesFillColor,
          onPressed: () => unawaited(_color(context, notifier.setFill)),
        ),
        _ToolButton(
          key: const Key('outline'),
          icon: Icons.border_color,
          label: l10n.slidesOutlineShort,
          tooltip: l10n.slidesOutline,
          onPressed: () => unawaited(showDialog<void>(
            context: context,
            builder: (_) => _OutlineDialog(
              initialColor: sel.stroke,
              initialWidth: sel.strokeWidth,
              onColor: notifier.setStroke,
              onWidth: notifier.setStrokeWidth,
            ),
          )),
        ),
      ],
      if (sel != null && sel.canRotate)
        _ToolButton(
          key: const Key('rotate-90'),
          icon: Icons.rotate_right,
          label: l10n.slidesRotateShort,
          tooltip: l10n.slidesRotate,
          onPressed: () => notifier.rotateSelected(90),
        ),
      if (sel != null) ...[
        _ToolButton(
          key: const Key('bring-front'),
          icon: Icons.flip_to_front,
          label: l10n.slidesBringForwardShort,
          tooltip: l10n.slidesBringForward,
          onPressed: notifier.bringToFront,
        ),
        _ToolButton(
          key: const Key('send-back'),
          icon: Icons.flip_to_back,
          label: l10n.slidesSendBackShort,
          tooltip: l10n.slidesSendBack,
          onPressed: notifier.sendToBack,
        ),
        _ToolButton(
          key: const Key('delete-element'),
          icon: Icons.delete_outline,
          label: l10n.slidesDeleteElementShort,
          tooltip: l10n.slidesDeleteElement,
          danger: true,
          onPressed: notifier.deleteSelected,
        ),
      ],
    ];
    final scheme = Theme.of(context).colorScheme;
    final horizontal = axis == Axis.horizontal;
    Widget group(List<Widget> children, {Color? color, Key? key}) => Container(
          key: key,
          color: color,
          child: SingleChildScrollView(
            scrollDirection: axis,
            child: Flex(direction: axis, children: children),
          ),
        );
    // The selection's actions sit apart from the insert tools: on top in
    // portrait, beside them in landscape.
    final selectionGroup = actions.isEmpty
        ? null
        : group(actions, color: scheme.secondaryContainer, key: const Key('object-actions'));
    final insertGroup = group(insert, key: const Key('insert-tools'));
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        left: false,
        child: horizontal
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [?selectionGroup, insertGroup],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (selectionGroup != null) SizedBox(width: 64, child: selectionGroup),
                  SizedBox(width: 64, child: insertGroup),
                ],
              ),
      ),
    );
  }
}

/// Icon over a short label, so tools can be told apart without long-pressing.
class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.danger = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = danger ? scheme.error : null;
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onPressed,
        child: SizedBox(
          width: 64,
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Outline color and width of a shape. Changes apply as they are chosen; the
/// dialog stays open until closed.
class _OutlineDialog extends StatefulWidget {
  const _OutlineDialog({
    required this.initialColor,
    required this.initialWidth,
    required this.onColor,
    required this.onWidth,
  });

  final int initialColor;
  final double initialWidth;
  final void Function(int argb) onColor;
  final void Function(double width) onWidth;

  @override
  State<_OutlineDialog> createState() => _OutlineDialogState();
}

class _OutlineDialogState extends State<_OutlineDialog> {
  late int _color = widget.initialColor;
  late double _width = widget.initialWidth;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('outline-dialog'),
      title: Text(l10n.slidesOutline),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.slidesOutlineWidth, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final w in const [0.0, 1.0, 2.0, 4.0, 8.0, 12.0])
                  ChoiceChip(
                    key: Key('outline-width-${w.round()}'),
                    label: Text(w == 0 ? l10n.slidesOutlineNone : '${w.round()}'),
                    selected: _width == w,
                    onSelected: (_) {
                      setState(() => _width = w);
                      widget.onWidth(w);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(l10n.slidesPickColor, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final argb in [0xFFFFFFFF, ...CanvasColors.palette])
                  Semantics(
                    button: true,
                    selected: _color == argb,
                    label: '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                    child: InkWell(
                      key: Key('outline-color-$argb'),
                      customBorder: const CircleBorder(),
                      onTap: () {
                        setState(() => _color = argb);
                        widget.onColor(argb);
                        if (_width == 0) {
                          // Picking a color for a missing outline brings it back.
                          setState(() => _width = 2);
                          widget.onWidth(2);
                        }
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Color(argb),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == argb ? scheme.primary : Theme.of(context).dividerColor,
                            width: _color == argb ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('outline-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.closeAction),
        ),
      ],
    );
  }
}

class _ColorDialog extends StatelessWidget {
  const _ColorDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.slidesPickColor),
      content: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final argb in [0xFFFFFFFF, ...CanvasColors.palette])
            Semantics(
              button: true,
              label: '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
              child: InkWell(
                key: Key('color-$argb'),
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).pop(argb),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Color(argb),
                    shape: BoxShape.circle,
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Thumbnails of every slide plus the actions that act on the current one.
/// A row under the page on portrait, a column on its left on landscape.
/// Every action is a visible button (none hides in a menu).
class _SlideStrip extends ConsumerWidget {
  const _SlideStrip({
    required this.projectId,
    required this.state,
    required this.images,
    required this.axis,
  });

  final String projectId;
  final SlidesEditorState state;
  final CanvasImageCache images;
  final Axis axis;

  static Future<void> _pickBackground(BuildContext context, SlidesEditorNotifier notifier) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (_) => const _ColorDialog(),
    );
    if (picked != null) notifier.setBackground(picked);
  }

  static const double _thumbWidth = 128;
  static const double _sideWidth = 152;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(slidesEditorProvider(projectId).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final slides = state.doc.slides;
    final vertical = axis == Axis.vertical;

    void limit() => messenger.showSnackBar(SnackBar(content: Text(l10n.slidesLimitSlides)));

    final actions = <Widget>[
      IconButton(
        key: const Key('add-slide'),
        visualDensity: VisualDensity.compact,
        tooltip: l10n.slidesAddSlide,
        icon: const Icon(Icons.add_box_outlined),
        onPressed: () {
          if (!notifier.addSlide()) limit();
        },
      ),
      IconButton(
        key: const Key('duplicate-slide'),
        visualDensity: VisualDensity.compact,
        tooltip: l10n.slidesDuplicate,
        icon: const Icon(Icons.copy_all_outlined),
        onPressed: () {
          if (!notifier.duplicateSlide()) limit();
        },
      ),
      IconButton(
        key: const Key('slides-templates'),
        visualDensity: VisualDensity.compact,
        tooltip: l10n.slidesTemplates,
        icon: const Icon(Icons.dashboard_customize_outlined),
        onPressed: () => unawaited(showSlideTemplatesSheet(context, projectId: projectId)),
      ),
      IconButton(
        key: const Key('move-slide-earlier'),
        tooltip: l10n.slidesMoveEarlier,
        visualDensity: VisualDensity.compact,
        icon: Icon(vertical ? Icons.arrow_upward : Icons.arrow_back),
        onPressed: state.index > 0 ? () => notifier.moveSlide(-1) : null,
      ),
      IconButton(
        key: const Key('move-slide-later'),
        tooltip: l10n.slidesMoveLater,
        visualDensity: VisualDensity.compact,
        icon: Icon(vertical ? Icons.arrow_downward : Icons.arrow_forward),
        onPressed: state.index < slides.length - 1 ? () => notifier.moveSlide(1) : null,
      ),
      IconButton(
        key: const Key('slide-background'),
        tooltip: l10n.slidesBackground,
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.format_color_fill),
        onPressed: () => unawaited(_pickBackground(context, notifier)),
      ),
      IconButton(
        key: const Key('delete-slide'),
        visualDensity: VisualDensity.compact,
        tooltip: l10n.slidesDelete,
        icon: const Icon(Icons.delete_sweep_outlined),
        onPressed: slides.length > 1 ? notifier.deleteSlide : null,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Text(
          l10n.slidesCounter(state.index + 1, slides.length),
          key: const Key('slide-counter'),
        ),
      ),
    ];

    final list = ListView.builder(
      key: const Key('slide-strip'),
      scrollDirection: axis,
      padding: const EdgeInsets.all(4),
      itemCount: slides.length,
      itemBuilder: (context, i) => _Thumbnail(
        slide: slides[i],
        number: i + 1,
        selected: i == state.index,
        images: images,
        width: vertical ? _sideWidth - 24 : _thumbWidth,
        onTap: () => notifier.goTo(i),
      ),
    );

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: vertical
          ? SafeArea(
              right: false,
              child: SizedBox(
                width: _sideWidth,
                child: Column(
                  children: [
                    Wrap(alignment: WrapAlignment.center, children: actions),
                    Expanded(child: list),
                  ],
                ),
              ),
            )
          : SafeArea(
              top: false,
              child: SizedBox(
                height: _thumbWidth * slideHeight / slideWidth + 64,
                child: Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: actions),
                    ),
                    Expanded(child: list),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.slide,
    required this.number,
    required this.selected,
    required this.images,
    required this.width,
    required this.onTap,
  });

  final Slide slide;
  final int number;
  final bool selected;
  final CanvasImageCache images;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Semantics(
        button: true,
        selected: selected,
        label: l10n.slidesSlideLabel(number),
        child: InkWell(
          key: Key('thumb-$number'),
          onTap: onTap,
          child: Container(
            width: width,
            decoration: BoxDecoration(
              border: Border.all(
                color: selected ? color : Theme.of(context).dividerColor,
                width: selected ? 3 : 1,
              ),
            ),
            child: ExcludeSemantics(
              child: RepaintBoundary(child: SlideView(slide: slide, images: images)),
            ),
          ),
        ),
      ),
    );
  }
}
