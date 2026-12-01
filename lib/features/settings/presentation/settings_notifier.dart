import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeroboard/core/providers/providers.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/settings/domain/app_settings.dart';

/// Owns device preferences (appearance, language).
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(initialSettingsProvider);

  /// Changes the theme mode; applies immediately and persists.
  Future<void> setAppearance(AppearanceMode mode) =>
      _apply(state.copyWith(appearance: mode));

  /// Changes the language; applies immediately and persists.
  Future<void> setLanguage(LanguagePreference language) =>
      _apply(state.copyWith(language: language));

  /// Turns automatic sync on or off; applies immediately and persists.
  Future<void> setAutoSync({required bool enabled}) =>
      _apply(state.copyWith(autoSync: enabled));

  Future<void> _apply(AppSettings next) async {
    final result = await ref.read(settingsRepositoryProvider).save(next);
    // A cosmetic preference still applies for this session if persisting fails.
    if (result is Err<void>) {
      debugPrint('settings not persisted: ${result.failure.code}');
    }
    state = next;
  }
}

/// Settings provider.
final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
