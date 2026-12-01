import 'package:zeroboard/features/analytics/domain/analytics_models.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Localized name of a usage profile.
String profileLabel(AppLocalizations l10n, UsageProfile p) => switch (p) {
      UsageProfile.student => l10n.analyticsProfileStudent,
      UsageProfile.educator => l10n.analyticsProfileEducator,
      UsageProfile.designer => l10n.analyticsProfileDesigner,
      UsageProfile.business => l10n.analyticsProfileBusiness,
    };

/// `1 h 05 min` / `7 min` / `0 min` for a number of seconds.
String formatDuration(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes min';
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '${minutes ~/ 60} h $m min';
}
