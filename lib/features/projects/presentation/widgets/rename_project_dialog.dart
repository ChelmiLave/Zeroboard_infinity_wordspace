import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/projects_providers.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Dialog that renames [project].
class RenameProjectDialog extends ConsumerStatefulWidget {
  /// Creates the dialog.
  const RenameProjectDialog({required this.project, super.key});

  /// Project being renamed.
  final Project project;

  @override
  ConsumerState<RenameProjectDialog> createState() =>
      _RenameProjectDialogState();
}

class _RenameProjectDialogState extends ConsumerState<RenameProjectDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title =
      TextEditingController(text: widget.project.title);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final navigator = Navigator.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final result =
        await ref.read(projectActionsProvider).rename(widget.project.id, _title.text);
    if (!mounted) return;
    switch (result) {
      case Ok():
        navigator.pop();
      case Err(:final failure):
        setState(() {
          _saving = false;
          _error = failureMessage(l10n, failure);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.renameProject),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _title,
              autofocus: true,
              maxLength: maxProjectTitleLength,
              decoration: InputDecoration(labelText: l10n.projectTitleLabel),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return l10n.errTitleEmpty;
                if (t.length > maxProjectTitleLength) return l10n.errTitleTooLong;
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(l10n.rename),
        ),
      ],
    );
  }
}
