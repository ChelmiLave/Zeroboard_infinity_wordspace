import 'package:flutter/material.dart';
import 'package:zeroboard/core/theme/zb_colors.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Icon + text sync state; never relies on color alone.
class SyncBadge extends StatelessWidget {
  /// Creates the badge.
  const SyncBadge({required this.status, super.key});

  /// State to show.
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = ZbColors.of(context);
    final label = syncStatusLabel(l10n, status);
    final isProblem =
        status == SyncStatus.conflict || status == SyncStatus.error;
    final color = isProblem ? c.danger : c.textSecondary;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(syncStatusIcon(status), size: 16, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
