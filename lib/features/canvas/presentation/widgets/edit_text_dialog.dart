import 'package:flutter/material.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Asks for text (multi-line). Returns null when cancelled.
Future<String?> showEditTextDialog(BuildContext context, String initial) {
  return showDialog<String>(
    context: context,
    builder: (_) => _EditTextDialog(initial: initial),
  );
}

class _EditTextDialog extends StatefulWidget {
  const _EditTextDialog({required this.initial});

  final String initial;

  @override
  State<_EditTextDialog> createState() => _EditTextDialogState();
}

class _EditTextDialogState extends State<_EditTextDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.editText),
      content: TextField(
        key: const Key('canvas-text-field'),
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 6,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
