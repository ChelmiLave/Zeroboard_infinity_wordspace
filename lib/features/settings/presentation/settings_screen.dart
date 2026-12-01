import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_section.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/settings/presentation/settings_notifier.dart';
import 'package:zeroboard/features/sync/presentation/sync_section.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// App version shown in About; keep in sync with pubspec.yaml.
const String appVersion = '0.1.0';

/// Appearance, language, sync, storage and about.
class SettingsScreen extends ConsumerWidget {
  /// Creates the screen.
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(l10n.appearance, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<AppearanceMode>(
                segments: [
                  ButtonSegment(
                    value: AppearanceMode.system,
                    icon: const Icon(Icons.brightness_auto),
                    label: Text(l10n.themeSystem),
                  ),
                  ButtonSegment(
                    value: AppearanceMode.light,
                    icon: const Icon(Icons.light_mode_outlined),
                    label: Text(l10n.themeLight),
                  ),
                  ButtonSegment(
                    value: AppearanceMode.dark,
                    icon: const Icon(Icons.dark_mode_outlined),
                    label: Text(l10n.themeDark),
                  ),
                ],
                selected: {settings.appearance},
                onSelectionChanged: (s) => notifier.setAppearance(s.first),
              ),
              const SizedBox(height: 24),
              Text(l10n.language, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<LanguagePreference>(
                segments: [
                  ButtonSegment(
                    value: LanguagePreference.system,
                    label: Text(l10n.languageSystem),
                  ),
                  ButtonSegment(
                    value: LanguagePreference.es,
                    label: Text(l10n.languageSpanish),
                  ),
                  ButtonSegment(
                    value: LanguagePreference.en,
                    label: Text(l10n.languageEnglish),
                  ),
                ],
                selected: {settings.language},
                onSelectionChanged: (s) => notifier.setLanguage(s.first),
              ),
              const SizedBox(height: 24),
              Text(l10n.cloudSync, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l10n.cloudSyncBody),
              const SizedBox(height: 8),
              const SyncSection(),
              const SizedBox(height: 24),
              Text(l10n.analyticsTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              const AnalyticsSection(),
              const SizedBox(height: 24),
              Text(l10n.storage, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l10n.storageBody),
              const SizedBox(height: 24),
              Text(l10n.about, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l10n.aboutVersion(appVersion)),
            ],
          ),
        ),
      ),
    );
  }
}
