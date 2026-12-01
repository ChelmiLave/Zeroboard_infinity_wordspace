import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/domain/project_repository.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/projects/presentation/projects_providers.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Bottom sheet to create a project (type, title, optional description).
class CreateProjectSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const CreateProjectSheet({super.key});

  @override
  ConsumerState<CreateProjectSheet> createState() => _CreateProjectSheetState();
}

class _CreateProjectSheetState extends ConsumerState<CreateProjectSheet> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _titleFocus = FocusNode();
  ProjectType _type = ProjectType.canvas;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _titleFocus.dispose();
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
    final result = await ref.read(projectActionsProvider).create(
          title: _title.text,
          type: _type,
          description: _description.text,
        );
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
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.newProject, style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              Text(l10n.projectTypeLabel, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              SegmentedButton<ProjectType>(
                showSelectedIcon: false,
                segments: [
                  for (final t in ProjectType.values)
                    ButtonSegment(
                      value: t,
                      icon: Icon(projectTypeIcon(t)),
                      label: Text(projectTypeLabel(l10n, t)),
                    ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                focusNode: _titleFocus,
                autofocus: true,
                maxLength: maxProjectTitleLength,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: l10n.projectTitleLabel),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return l10n.errTitleEmpty;
                  if (t.length > maxProjectTitleLength) {
                    return l10n.errTitleTooLong;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _description,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration:
                    InputDecoration(labelText: l10n.projectDescriptionLabel),
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: Text(l10n.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _submit,
                    child: Text(l10n.create),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
