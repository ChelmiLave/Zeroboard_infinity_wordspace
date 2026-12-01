import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/theme/note_palette.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/notes/domain/note.dart';
import 'package:zeroboard/features/notes/presentation/notes_providers.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

String _colorLabel(AppLocalizations l10n, NoteColor c) => switch (c) {
      NoteColor.none => l10n.colorNone,
      NoteColor.yellow => l10n.colorYellow,
      NoteColor.mint => l10n.colorMint,
      NoteColor.blue => l10n.colorBlue,
      NoteColor.pink => l10n.colorPink,
      NoteColor.violet => l10n.colorViolet,
    };

/// Color, category and tags controls for the open note.
class NoteOptionsPanel extends ConsumerStatefulWidget {
  /// Creates the panel.
  const NoteOptionsPanel({
    required this.draft,
    required this.onChanged,
    super.key,
  });

  /// Current draft.
  final NoteDraft draft;

  /// Reports an edit.
  final void Function(NoteDraft Function(NoteDraft current) change) onChanged;

  @override
  ConsumerState<NoteOptionsPanel> createState() => _NoteOptionsPanelState();
}

class _NoteOptionsPanelState extends ConsumerState<NoteOptionsPanel> {
  late final TextEditingController _tags =
      TextEditingController(text: widget.draft.tags.join(', '));

  @override
  void dispose() {
    _tags.dispose();
    super.dispose();
  }

  Future<void> _newCategory() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CategoryNameDialog(),
    );
    if (name == null) return;
    final result = await ref.read(noteActionsProvider).createCategory(name);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        widget.onChanged((d) => d.withCategory(value.id));
      case Err(:final failure):
        messenger.showSnackBar(
          SnackBar(content: Text(_categoryError(l10n, failure))),
        );
    }
  }

  String _categoryError(AppLocalizations l10n, Failure f) => switch (f) {
        ValidationFailure(code: 'category_empty') => l10n.errCategoryEmpty,
        ValidationFailure(code: 'category_too_long') => l10n.errCategoryTooLong,
        _ => failureMessage(l10n, f),
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final categories = ref.watch(noteCategoriesProvider).value ?? const [];
    final selectedCategory = categories.any((c) => c.id == widget.draft.categoryId)
        ? widget.draft.categoryId
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.noteColor, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in NoteColor.values)
              _Swatch(
                color: c,
                label: _colorLabel(l10n, c),
                selected: widget.draft.color == c,
                onTap: () => widget.onChanged((d) => d.copyWith(color: c)),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(l10n.noteCategory, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                // initialValue is read once, so re-key when the category changes.
                key: ValueKey(selectedCategory),
                initialValue: selectedCategory,
                isExpanded: true,
                items: [
                  DropdownMenuItem<String?>(
                    child: Text(l10n.noCategory),
                  ),
                  for (final c in categories)
                    DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                ],
                onChanged: (id) => widget.onChanged((d) => d.withCategory(id)),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: l10n.newCategory,
              icon: const Icon(Icons.add),
              onPressed: _newCategory,
            ),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _tags,
          decoration: InputDecoration(
            labelText: l10n.noteTags,
            helperText: l10n.noteTagsHint,
          ),
          onChanged: (v) => widget.onChanged((d) => d.copyWith(tags: parseTags(v))),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final NoteColor color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: NotePalette.swatch(context, color),
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outline,
              width: selected ? 3 : 1,
            ),
          ),
          // Shape (check / slash), not color alone, marks state.
          child: selected
              ? Icon(Icons.check, color: NotePalette.foreground(context, color))
              : color == NoteColor.none
                  ? Icon(Icons.block, color: Theme.of(context).colorScheme.onSurfaceVariant)
                  : null,
        ),
      ),
    );
  }
}

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog();

  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.newCategory),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: maxCategoryNameLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: l10n.categoryNameLabel),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.create),
        ),
      ],
    );
  }
}
