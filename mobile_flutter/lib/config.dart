/// Build-time configuration, passed with --dart-define-from-file=env.json
/// (copy env.example.json to env.json; env.json is git-ignored).
///
/// Only the Supabase *anon* (public) key belongs here. It can only read
/// predictions and readings: row level security blocks every write. The secret
/// service_role key stays on the forecasting laptop (model/.env).
class AppConfig {
  /// Shown in Settings > About. Keep in step with `version:` in pubspec.yaml
  /// (no package_info dependency just for this).
  static const appVersion = '1.0.0';

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Testing only: read predictions from this URL instead of Supabase.
  /// It must return the same JSON as the Supabase REST API (a list of rows).
  static const forecastUrlOverride = String.fromEnvironment('FORECAST_URL');

  /// Testing only: read station readings from this URL instead of Supabase.
  static const readingsUrlOverride = String.fromEnvironment('READINGS_URL');

  static bool get forecastConfigured =>
      forecastUrlOverride.isNotEmpty ||
      readingsUrlOverride.isNotEmpty ||
      (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty);
}
