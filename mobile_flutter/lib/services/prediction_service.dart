import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/prediction.dart';

class PredictionResult {
  const PredictionResult(this.prediction, {this.fromCache = false});
  final Prediction prediction;
  final bool fromCache;
}

/// Reads what the FloodSense laptop published to Supabase: the latest LSTM
/// forecast (`predictions`) and the latest station readings
/// (`station_readings`). Read-only, with the public anon key.
class PredictionService {
  PredictionService(this._prefs, {http.Client? client}) : _client = client ?? http.Client();

  final SharedPreferences _prefs;
  final http.Client _client;

  bool get configured => AppConfig.forecastConfigured;

  Uri _uri(String table, String override, String stationId, String order) {
    if (override.isNotEmpty) return Uri.parse(override);
    return Uri.parse('${baseUrl(AppConfig.supabaseUrl)}/rest/v1/$table').replace(queryParameters: {
      'station_id': 'eq.$stationId',
      'order': '$order.desc',
      'limit': '1',
      'select': '*',
    });
  }

  /// Project URL without any API path, so both https://ref.supabase.co and
  /// https://ref.supabase.co/rest/v1/ (as the dashboard shows it) work.
  static String baseUrl(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/rest/v1')) u = u.substring(0, u.length - '/rest/v1'.length);
    return u;
  }

  Future<PredictionResult> fetchLatest(String stationId) async {
    final (row, fromCache) = await _fetchRow(
      uri: _uri('predictions', AppConfig.forecastUrlOverride, stationId, 'issued_at'),
      override: AppConfig.forecastUrlOverride.isNotEmpty,
      cacheKey: 'pred_$stationId',
      stationId: stationId,
      newestBy: 'issued_at',
    );
    return PredictionResult(Prediction.fromJson(row), fromCache: fromCache);
  }

  /// Newest reading for a live station (cached for offline use).
  Future<Reading> fetchReading(String stationId) async {
    final (row, _) = await _fetchRow(
      uri: _uri('station_readings', AppConfig.readingsUrlOverride, stationId, 'observed_at'),
      override: AppConfig.readingsUrlOverride.isNotEmpty,
      cacheKey: 'reading_$stationId',
      stationId: stationId,
      newestBy: 'observed_at',
    );
    return Reading.fromJson(row);
  }

  /// One row for this station, saved for offline use; falls back to the
  /// saved row when the network fails.
  Future<(Map<String, dynamic>, bool)> _fetchRow({
    required Uri uri,
    required bool override,
    required String cacheKey,
    required String stationId,
    required String newestBy,
  }) async {
    try {
      final headers = override
          ? <String, String>{}
          : {
              'apikey': AppConfig.supabaseAnonKey,
              'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
            };
      final res = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final row = _pick(res.body, stationId, newestBy);
      if (row == null) throw Exception('Nothing published yet for $stationId');
      await _prefs.setString(cacheKey, jsonEncode(row));
      return (row, false);
    } catch (_) {
      final cached = _prefs.getString(cacheKey);
      if (cached != null) return (jsonDecode(cached) as Map<String, dynamic>, true);
      rethrow;
    }
  }

  /// Newest row for this station from a JSON list (or a single object).
  static Map<String, dynamic>? _pick(String body, String stationId, String newestBy) {
    final decoded = jsonDecode(body);
    final rows = decoded is List ? decoded.cast<Map<String, dynamic>>() : [decoded as Map<String, dynamic>];
    final mine = rows.where((r) => r['station_id'] == stationId).toList()
      ..sort((a, b) => (b[newestBy] as String).compareTo(a[newestBy] as String));
    return mine.isEmpty ? null : mine.first;
  }
}
