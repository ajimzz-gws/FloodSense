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

/// Reads the latest LSTM forecast that the FloodSense laptop published to
/// Supabase. Read-only, with the public anon key.
class PredictionService {
  PredictionService(this._prefs, {http.Client? client}) : _client = client ?? http.Client();

  final SharedPreferences _prefs;
  final http.Client _client;

  bool get configured => AppConfig.forecastConfigured;

  Uri _uri(String stationId) {
    if (AppConfig.forecastUrlOverride.isNotEmpty) {
      return Uri.parse(AppConfig.forecastUrlOverride);
    }
    return Uri.parse('${AppConfig.supabaseUrl}/rest/v1/predictions').replace(queryParameters: {
      'station_id': 'eq.$stationId',
      'order': 'issued_at.desc',
      'limit': '1',
      'select': '*',
    });
  }

  Future<PredictionResult> fetchLatest(String stationId) async {
    final key = 'pred_$stationId';
    try {
      final headers = AppConfig.forecastUrlOverride.isNotEmpty
          ? <String, String>{}
          : {
              'apikey': AppConfig.supabaseAnonKey,
              'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
            };
      final res = await _client
          .get(_uri(stationId), headers: headers)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final row = _pick(res.body, stationId);
      if (row == null) throw Exception('No forecast published yet');
      await _prefs.setString(key, jsonEncode(row));
      return PredictionResult(Prediction.fromJson(row));
    } catch (_) {
      final cached = _prefs.getString(key);
      if (cached != null) {
        return PredictionResult(
          Prediction.fromJson(jsonDecode(cached) as Map<String, dynamic>),
          fromCache: true,
        );
      }
      rethrow;
    }
  }

  /// Newest row for this station from a JSON list (or a single object).
  static Map<String, dynamic>? _pick(String body, String stationId) {
    final decoded = jsonDecode(body);
    final rows = decoded is List ? decoded.cast<Map<String, dynamic>>() : [decoded as Map<String, dynamic>];
    final mine = rows.where((r) => r['station_id'] == stationId).toList()
      ..sort((a, b) => (b['issued_at'] as String).compareTo(a['issued_at'] as String));
    return mine.isEmpty ? null : mine.first;
  }
}
