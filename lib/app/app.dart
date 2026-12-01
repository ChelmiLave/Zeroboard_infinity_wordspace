import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/app/router.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/services/incoming_file_gateway.dart';
import 'package:zeroboard/core/theme/app_theme.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/analytics/presentation/analytics_notifier.dart';
import 'package:zeroboard/features/projects/presentation/project_labels.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';
import 'package:zeroboard/features/settings/presentation/settings_notifier.dart';
import 'package:zeroboard/features/sync/presentation/sync_notifier.dart';
import 'package:zeroboard/l10n/app_localizations.dart';

/// Root widget: wires theme, locale and router from persisted settings, and
/// opens `.zboard` files sent to the app from outside.
class ZeroBoardApp extends ConsumerStatefulWidget {
  /// Creates the app.
  const ZeroBoardApp({super.key});

  @override
  ConsumerState<ZeroBoardApp> createState() => _ZeroBoardAppState();
}

class _ZeroBoardAppState extends ConsumerState<ZeroBoardApp> {
  final GlobalKey<ScaffoldMessengerState> _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<List<int>>? _incoming;

  /// Strings for messages shown outside any screen; refreshed on every build.
  AppLocalizations? _l10n;

  @override
  void initState() {
    super.initState();
    final gateway = ref.read(incomingFileGatewayProvider);
    _incoming = gateway.files.listen((bytes) => unawaited(_open(bytes)));
    unawaited(_openInitial(gateway));
  }

  @override
  void dispose() {
    unawaited(_incoming?.cancel());
    super.dispose();
  }

  Future<void> _openInitial(IncomingFileGateway gateway) async {
    final bytes = await gateway.takeInitial();
    if (bytes != null && mounted) await _open(bytes);
  }

  Future<void> _open(List<int> bytes) async {
    final result = await ref.read(zboardServiceProvider).import(bytes);
    final l10n = _l10n;
    if (!mounted || l10n == null) return;
    if (result is Ok<String>) {
      ref.read(analyticsProvider.notifier).record(UsageEvent.zboardImport);
    }
    final text = switch (result) {
      Ok(:final value) => l10n.importedProject(value),
      Err(:final failure) => failureMessage(l10n, failure),
    };
    _messenger.currentState?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(routerProvider);
    // Keeps automatic sync alive for the whole session.
    ref.watch(syncProvider.select((s) => s.signedIn));
    // Keeps the usage clock running for the whole session (only if the user agreed).
    ref.watch(analyticsProvider.select((s) => s.consent));
    return MaterialApp.router(
      scaffoldMessengerKey: _messenger,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      routerConfig: router,
      builder: (context, child) {
        final l10n = AppLocalizations.of(context);
        _l10n = l10n;
        ref.read(syncProvider.notifier).copySuffix = l10n.syncConflictCopy;
        return child ?? const SizedBox.shrink();
      },
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: switch (settings.appearance) {
        AppearanceMode.system => ThemeMode.system,
        AppearanceMode.light => ThemeMode.light,
        AppearanceMode.dark => ThemeMode.dark,
      },
      locale: switch (settings.language) {
        LanguagePreference.system => null,
        LanguagePreference.es => const Locale('es'),
        LanguagePreference.en => const Locale('en'),
      },
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
