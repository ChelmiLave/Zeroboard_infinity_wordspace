import 'package:zeroboard/core/utilities/result.dart';

/// Interface appearance (PRD 14.4). Automatic follows the OS; on Android
/// API 26-28 the OS reports light, which satisfies decision D-17.
enum AppearanceMode { system, light, dark }

/// Interface language preference. [system] follows the device when supported.
enum LanguagePreference { system, es, en }

/// Immutable device preferences.
final class AppSettings {
  /// Creates settings.
  const AppSettings({
    this.appearance = AppearanceMode.system,
    this.language = LanguagePreference.system,
    this.autoSync = true,
  });

  /// Theme mode.
  final AppearanceMode appearance;

  /// Language preference.
  final LanguagePreference language;

  /// Whether projects sync by themselves while a Google account is linked.
  final bool autoSync;

  /// Returns a modified copy.
  AppSettings copyWith({
    AppearanceMode? appearance,
    LanguagePreference? language,
    bool? autoSync,
  }) =>
      AppSettings(
        appearance: appearance ?? this.appearance,
        language: language ?? this.language,
        autoSync: autoSync ?? this.autoSync,
      );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.appearance == appearance &&
      other.language == language &&
      other.autoSync == autoSync;

  @override
  int get hashCode => Object.hash(appearance, language, autoSync);
}

/// Persists [AppSettings] on the device.
abstract interface class SettingsRepository {
  /// Loads stored settings; falls back to defaults for missing/invalid values.
  Future<AppSettings> load();

  /// Stores [settings].
  Future<Result<void>> save(AppSettings settings);
}
