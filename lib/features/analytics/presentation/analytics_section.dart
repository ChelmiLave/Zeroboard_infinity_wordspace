import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_labels.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Consent, profile, own-use summary and "what would be sent", shown in
/// Settings.
class AnalyticsSection extends ConsumerWidget {
  /// Creates the section.
  const AnalyticsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = ref.watch(analyticsProvider);
    final notifier = ref.read(analyticsProvider.notifier);
    if (!state.ready) return const SizedBox.shrink();
    final sharing = state.consent == true;
    final canUpload = ref.watch(analyticsServiceProvider).canUpload;
    final last = state.lastUploadAt;
    final failure = state.failure;
    return Column(
      key: const Key('analytics-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('analytics-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.analyticsShare),
          subtitle: Text(l10n.analyticsBody),
          value: sharing,
          onChanged: (v) => notifier.setConsent(share: v, profile: state.profile),
        ),
        if (sharing) ...[
          const SizedBox(height: 8),
          Text(l10n.analyticsProfile, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final p in UsageProfile.values)
                ChoiceChip(
                  key: Key('profile-${p.name}'),
                  label: Text(profileLabel(l10n, p)),
                  selected: state.profile == p,
                  onSelected: (v) => notifier.setProfile(v ? p : null),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const _Summary(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('analytics-preview'),
                onPressed: () => _showPreview(context),
                icon: const Icon(Icons.visibility_outlined),
                label: Text(l10n.analyticsPreview),
              ),
              if (canUpload)
                FilledButton.icon(
                  key: const Key('analytics-send'),
                  onPressed: state.busy ? null : notifier.uploadNow,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(state.busy ? l10n.analyticsSending : l10n.analyticsSendNow),
                ),
            ],
          ),
          if (!canUpload) ...[
            const SizedBox(height: 8),
            Text(l10n.analyticsNoServer, key: const Key('analytics-no-server'), style: theme.textTheme.bodySmall),
          ],
          if (failure != null) ...[
            const SizedBox(height: 8),
            Text(
              failureMessage(l10n, failure),
              key: const Key('analytics-failure'),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          if (last != null) ...[
            const SizedBox(height: 4),
            Text(l10n.analyticsLastAt(formatModified(context, last)), style: theme.textTheme.bodySmall),
          ],
        ],
      ],
    );
  }

  Future<void> _showPreview(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const _PreviewDialog(),
    );
  }
}

class _Summary extends ConsumerWidget {
  const _Summary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final summary = ref.watch(analyticsSummaryProvider).value;
    if (summary == null) return const SizedBox.shrink();
    return Card(
      key: const Key('analytics-summary'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.analyticsSummaryProjects(
                '${summary.projects}',
                '${summary.simple}',
                '${summary.average}',
                '${summary.complex}',
              ),
            ),
            Text(
              l10n.analyticsSummaryTime(
                formatDuration(summary.secondsOnline),
                formatDuration(summary.secondsOffline),
              ),
            ),
            Text(l10n.analyticsSummaryExports('${summary.exports}')),
          ],
        ),
      ),
    );
  }
}

class _PreviewDialog extends ConsumerWidget {
  const _PreviewDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final json = ref.watch(analyticsPreviewProvider);
    return AlertDialog(
      key: const Key('analytics-preview-dialog'),
      title: Text(l10n.analyticsPreviewTitle),
      content: SizedBox(
        width: 560,
        child: json.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Text(l10n.errGeneric),
          data: (text) => SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.close)),
      ],
    );
  }
}
