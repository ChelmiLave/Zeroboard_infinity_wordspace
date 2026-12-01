import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_consent_dialog.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Width at which the bottom bar becomes a side rail (Material 3 "medium").
const double railBreakpoint = 600;

/// Width at which the rail shows labels beside icons ("expanded").
const double extendedRailBreakpoint = 1200;

/// Adaptive navigation: bottom bar on phones, rail on tablets/landscape. Also
/// asks, once, whether to share anonymous usage statistics.
class AppShell extends ConsumerStatefulWidget {
  /// Creates the shell around the active branch.
  const AppShell({required this.shell, super.key});

  /// Router-managed branch container.
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  bool _asking = false;

  StatefulNavigationShell get shell => widget.shell;

  void _select(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  void initState() {
    super.initState();
    // Preferences may already be read by the time the shell first builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(analyticsProvider).needsPrompt) _ask();
    });
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    await showAnalyticsConsentDialog(context);
    _asking = false;
  }

  @override
  Widget build(BuildContext context) {
    // The answer is asked the first time preferences are ready and unanswered.
    ref.listen(analyticsProvider.select((s) => s.needsPrompt), (_, due) {
      if (!due) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask();
      });
    });
    final l10n = AppLocalizations.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final items = [
      (Icons.folder_outlined, Icons.folder, l10n.navProjects),
      (Icons.sticky_note_2_outlined, Icons.sticky_note_2, l10n.navNotes),
      (Icons.settings_outlined, Icons.settings, l10n.navSettings),
    ];
    if (width < railBreakpoint) {
      return Scaffold(
        body: shell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _select,
          destinations: [
            for (final (icon, selectedIcon, label) in items)
              NavigationDestination(
                icon: Icon(icon),
                selectedIcon: Icon(selectedIcon),
                label: label,
              ),
          ],
        ),
      );
    }
    final extended = width >= extendedRailBreakpoint;
    return Scaffold(
      body: Row(
        children: [
          SafeArea(
            child: NavigationRail(
              extended: extended,
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _select,
              labelType: extended
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: [
                for (final (icon, selectedIcon, label) in items)
                  NavigationRailDestination(
                    icon: Icon(icon),
                    selectedIcon: Icon(selectedIcon),
                    label: Text(label),
                  ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: shell),
        ],
      ),
    );
  }
}
