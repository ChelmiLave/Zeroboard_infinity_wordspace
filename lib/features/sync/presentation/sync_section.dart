import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/settings/presentation/settings_notifier.dart';
import 'package:zeroboard/features/sync/presentation/sync_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Google account and manual sync controls, shown in Settings.
class SyncSection extends ConsumerWidget {
  /// Creates the section.
  const SyncSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final sync = ref.watch(syncProvider);
    final notifier = ref.read(syncProvider.notifier);
    final report = sync.report;
    final at = sync.lastSyncAt;
    final failure = sync.failure;
    final suffix = l10n.syncConflictCopy;
    return Column(
      key: const Key('sync-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!sync.signedIn)
          FilledButton.icon(
            key: const Key('sync-sign-in'),
            onPressed: sync.busy ? null : () => notifier.signIn(copySuffix: suffix),
            icon: const Icon(Icons.login),
            label: Text(l10n.syncSignIn),
          )
        else ...[
          Text(l10n.syncAccountLine(sync.account!.email), key: const Key('sync-account')),
          SwitchListTile(
            key: const Key('sync-auto'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.syncAuto),
            subtitle: Text(l10n.syncAutoBody),
            value: ref.watch(settingsProvider).autoSync,
            onChanged: (v) => ref.read(settingsProvider.notifier).setAutoSync(enabled: v),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('sync-now'),
                onPressed: sync.busy ? null : () => notifier.syncNow(copySuffix: suffix),
                icon: const Icon(Icons.sync),
                label: Text(sync.busy ? l10n.syncRunning : l10n.syncNow),
              ),
              OutlinedButton(
                key: const Key('sync-sign-out'),
                onPressed: sync.busy ? null : notifier.signOut,
                child: Text(l10n.syncSignOut),
              ),
            ],
          ),
        ],
        if (sync.busy && !sync.signedIn) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        if (failure != null) ...[
          const SizedBox(height: 8),
          Text(
            failureMessage(l10n, failure),
            key: const Key('sync-failure'),
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        if (report != null && failure == null) ...[
          const SizedBox(height: 8),
          Text(
            report.isEmpty
                ? l10n.syncUpToDate
                : l10n.syncSummary('${report.uploaded}', '${report.downloaded}', '${report.deleted}'),
            key: const Key('sync-summary'),
          ),
          if (report.conflicts > 0) Text(l10n.syncConflictsNote('${report.conflicts}')),
          if (report.failed > 0) Text(l10n.syncFailedNote('${report.failed}')),
        ],
        if (at != null) ...[
          const SizedBox(height: 4),
          Text(l10n.syncLastAt(formatModified(context, at)), style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
