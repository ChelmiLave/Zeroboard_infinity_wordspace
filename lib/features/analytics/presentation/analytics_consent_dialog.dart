import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_labels.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Shows the one-time question about sharing anonymous statistics. Either
/// button answers it; the answer can be changed later in Settings.
Future<void> showAnalyticsConsentDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ConsentDialog(),
  );
}

class _ConsentDialog extends ConsumerStatefulWidget {
  const _ConsentDialog();

  @override
  ConsumerState<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends ConsumerState<_ConsentDialog> {
  UsageProfile? _profile;

  Future<void> _answer({required bool share}) async {
    final navigator = Navigator.of(context);
    await ref
        .read(analyticsProvider.notifier)
        .setConsent(share: share, profile: share ? _profile : null);
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const Key('analytics-consent'),
      title: Text(l10n.analyticsPromptTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.analyticsPromptBody),
            const SizedBox(height: 16),
            Text(l10n.analyticsProfile, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in UsageProfile.values)
                  ChoiceChip(
                    key: Key('consent-profile-${p.name}'),
                    label: Text(profileLabel(l10n, p)),
                    selected: _profile == p,
                    onSelected: (v) => setState(() => _profile = v ? p : null),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('analytics-no'),
          onPressed: () => _answer(share: false),
          child: Text(l10n.analyticsPromptNo),
        ),
        FilledButton(
          key: const Key('analytics-yes'),
          onPressed: () => _answer(share: true),
          child: Text(l10n.analyticsPromptYes),
        ),
      ],
    );
  }
}
