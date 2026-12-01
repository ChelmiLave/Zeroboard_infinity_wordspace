import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/core/theme/canvas_colors.dart';
import 'package:zeroboard/features/canvas/domain/canvas_element.dart';
import 'package:zeroboard/features/canvas/domain/canvas_selection.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_providers.dart';
import 'package:zeroboard/features/canvas/presentation/widgets/text_format_bar.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

String _colorName(AppLocalizations l10n, int argb) => switch (argb) {
      0xFF172033 => l10n.colorBlack,
      0xFF9AA3B2 => l10n.colorGray,
      0xFFE5484D => l10n.colorRed,
      0xFFF5A524 => l10n.colorOrange,
      0xFFFFD60A => l10n.colorYellow,
      0xFF3DA35D => l10n.colorGreen,
      0xFF0F9F91 => l10n.colorTeal,
      0xFF3B82F6 => l10n.colorBlue,
      0xFF7C5CE6 => l10n.colorViolet,
      _ => l10n.colorWhite,
    };

/// Style and arrange controls for the selection. Docked as a side panel on
/// wide screens, or [embedded] in the resizable sheet on phones (which brings
/// its own title); stays live via the provider.
class CanvasPropertiesPanel extends ConsumerWidget {
  /// Creates the panel for [projectId].
  const CanvasPropertiesPanel({
    required this.projectId,
    this.onNavigate,
    this.embedded = false,
    super.key,
  });

  /// Project being edited.
  final String projectId;

  /// Called before leaving this panel's context (e.g. to close the sheet).
  final VoidCallback? onNavigate;

  /// Whether the panel lives inside the sheet: no title, fills its height and
  /// scrolls on its own whatever size the sheet has.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final selection =
        ref.watch(canvasEditorProvider(projectId).select((a) => a.value?.selection)) ??
            const <CanvasElement>[];
    return ListView(
      key: const Key('style-panel'),
      shrinkWrap: !embedded,
      padding: EdgeInsets.fromLTRB(16, embedded ? 4 : 16, 16, 16),
      children: [
        if (!embedded) ...[
          Text(l10n.styleTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
        ],
        if (selection.isEmpty)
          Text(l10n.selectToStyle)
        else ...[
          if (selection.length == 1)
            _SingleStyle(projectId: projectId, element: selection.single, onNavigate: onNavigate)
          else
            Text(l10n.selectedCount(selection.length), style: theme.textTheme.titleSmall),
          const Divider(height: 32),
          _ArrangeActions(projectId: projectId, selection: selection),
        ],
      ],
    );
  }
}

/// Style controls of one element.
class _SingleStyle extends ConsumerWidget {
  const _SingleStyle({
    required this.projectId,
    required this.element,
    required this.onNavigate,
  });

  final String projectId;
  final CanvasElement element;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final notifier = ref.read(canvasEditorProvider(projectId).notifier);
    final kind = element.kind;
    final hasText = element.hasText;
    final hasFill = element.isShape || kind == ElementKind.sticky;
    final hasStroke = element.isShape || kind == ElementKind.line || kind == ElementKind.pen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasFill) ...[
          Text(l10n.fillColor, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          _ColorRow(
            selected: element.fill,
            allowNone: kind != ElementKind.sticky,
            onPick: (c) => notifier.updateSelected(
              (e) => c == null ? e.copyWith(clearFill: true) : e.copyWith(fill: c),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (hasStroke) ...[
          Text(l10n.strokeColor, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          _ColorRow(
            selected: element.stroke,
            onPick: (c) => notifier.updateSelected((e) => e.copyWith(stroke: c)),
          ),
          const SizedBox(height: 16),
          Text('${l10n.strokeWidth}: ${element.strokeWidth.round()}',
              style: theme.textTheme.labelLarge),
          Slider(
            value: element.strokeWidth.clamp(1, 12).toDouble(),
            min: 1,
            max: 12,
            divisions: 11,
            label: element.strokeWidth.round().toString(),
            onChanged: (v) =>
                notifier.updateSelected((e) => e.copyWith(strokeWidth: v.roundToDouble())),
          ),
        ],
        if (kind == ElementKind.pen || kind == ElementKind.line)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.arrowHeadToggle),
            value: element.arrowHead,
            onChanged: (v) => notifier.updateSelected((e) => e.copyWith(arrowHead: v)),
          ),
        if (hasText) ...[
          Text(l10n.textColor, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          _ColorRow(
            selected: element.textColor,
            onPick: (c) => notifier.updateSelected((e) => e.copyWith(textColor: c)),
          ),
          const SizedBox(height: 8),
          TextFormatBar(element: element, onChange: notifier.updateSelected, wrap: true),
          const SizedBox(height: 8),
          Text('${l10n.fontSize}: ${element.fontSize.round()}',
              style: theme.textTheme.labelLarge),
          Slider(
            value: element.fontSize.clamp(10, 96).toDouble(),
            min: 10,
            max: 96,
            divisions: 43,
            label: element.fontSize.round().toString(),
            onChanged: (v) =>
                notifier.updateSelected((e) => e.copyWith(fontSize: v.roundToDouble())),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: Text(l10n.editText),
            onPressed: () {
              onNavigate?.call();
              notifier.startEditing(element.id);
            },
          ),
        ],
        if (kind == ElementKind.noteRef) _NoteSection(element: element, onNavigate: onNavigate),
      ],
    );
  }
}

class _NoteSection extends ConsumerWidget {
  const _NoteSection({required this.element, required this.onNavigate});

  final CanvasElement element;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final available =
        ref.watch(notePreviewsProvider).value?.containsKey(element.noteId) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(available ? l10n.noteReferenceHint : l10n.noteUnavailable),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: Text(l10n.openNote),
          onPressed: available
              ? () {
                  onNavigate?.call();
                  unawaited(GoRouter.of(context).push<void>('/notes/${element.noteId}'));
                }
              : null,
        ),
      ],
    );
  }
}

/// Duplicate, layer order, group and delete: work for one or many elements.
class _ArrangeActions extends ConsumerWidget {
  const _ArrangeActions({required this.projectId, required this.selection});

  final String projectId;
  final List<CanvasElement> selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(canvasEditorProvider(projectId).notifier);
    final many = selection.length > 1;
    final anyGrouped = selection.any((e) => e.groupId != null);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (many)
          OutlinedButton.icon(
            icon: const Icon(Icons.group_work_outlined),
            label: Text(l10n.groupAction),
            onPressed: notifier.groupSelected,
          ),
        if (anyGrouped)
          OutlinedButton.icon(
            icon: const Icon(Icons.layers_clear_outlined),
            label: Text(l10n.ungroupAction),
            onPressed: notifier.ungroupSelected,
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_outlined),
          label: Text(l10n.duplicate),
          onPressed: () {
            if (!notifier.duplicateSelected()) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(l10n.canvasLimitReached)));
            }
          },
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.flip_to_front),
          label: Text(l10n.bringToFront),
          onPressed: notifier.bringToFront,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.arrow_upward),
          label: Text(l10n.bringForward),
          onPressed: () => notifier.reorderSelected(ReorderMode.forward),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.arrow_downward),
          label: Text(l10n.sendBackward),
          onPressed: () => notifier.reorderSelected(ReorderMode.backward),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.flip_to_back),
          label: Text(l10n.sendToBack),
          onPressed: notifier.sendToBack,
        ),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.delete_outline),
          label: Text(many ? l10n.deleteSelection : l10n.deleteElement),
          onPressed: notifier.deleteSelected,
        ),
      ],
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.selected,
    required this.onPick,
    this.allowNone = false,
  });

  final int? selected;
  final bool allowNone;
  final void Function(int? argb) onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final outline = Theme.of(context).colorScheme.outline;
    final primary = Theme.of(context).colorScheme.primary;
    Widget swatch({
      required String label,
      required bool isSelected,
      required Color color,
      required VoidCallback onTap,
      Widget? child,
    }) {
      return Semantics(
        button: true,
        selected: isSelected,
        label: label,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? primary : outline,
                width: isSelected ? 3 : 1,
              ),
            ),
            // Check mark, not color alone, marks the selection.
            child: isSelected ? const Icon(Icons.check, color: Colors.black54) : child,
          ),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (allowNone)
          swatch(
            label: l10n.noFill,
            isSelected: selected == null,
            color: CanvasColors.paper,
            onTap: () => onPick(null),
            child: const Icon(Icons.block, color: Colors.black45),
          ),
        for (final c in CanvasColors.palette)
          swatch(
            label: _colorName(l10n, c),
            isSelected: selected == c,
            color: Color(c),
            onTap: () => onPick(c),
          ),
      ],
    );
  }
}
