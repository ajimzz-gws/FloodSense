/// One forecast published by the FloodSense laptop (a Supabase row).
///
/// Times are stored with time zones; the app shows them in Malaysian time
/// (UTC+8) whatever the phone's own zone is (see [myt]).
class Prediction {
  Prediction({
    required this.stationId,
    required this.modelVersion,
    required this.issuedAt,
    required this.basedOn,
    required this.observedLevel,
    required this.peakLevel,
    required this.peakTime,
    required this.forecast,
    required this.recent,
    required this.testRmse,
  });

  final String stationId;
  final String modelVersion;
  final DateTime issuedAt; // UTC
  final DateTime basedOn; // UTC
  final double observedLevel;
  final double peakLevel;
  final DateTime peakTime; // UTC
  final List<LevelPoint> forecast; // t+1 .. t+12
  final List<LevelPoint> recent; // last 24 h observed
  final Map<String, double> testRmse; // e.g. {"6h": 0.096}

  factory Prediction.fromJson(Map<String, dynamic> j) {
    List<LevelPoint> pts(dynamic v) => ((v as List?) ?? const [])
        .map((e) => LevelPoint(
              DateTime.parse(e['time'] as String).toUtc(),
              (e['level_m'] as num).toDouble(),
            ))
        .toList();
    final rmse = <String, double>{};
    final r = j['test_rmse_m'];
    if (r is Map) {
      r.forEach((k, v) {
        if (v is num) rmse['$k'] = v.toDouble();
      });
    }
    return Prediction(
      stationId: j['station_id'] as String,
      modelVersion: (j['model_version'] ?? '') as String,
      issuedAt: DateTime.parse(j['issued_at'] as String).toUtc(),
      basedOn: DateTime.parse(j['based_on'] as String).toUtc(),
      observedLevel: (j['observed_level_m'] as num).toDouble(),
      peakLevel: (j['peak_level_m'] as num).toDouble(),
      peakTime: DateTime.parse(j['peak_time'] as String).toUtc(),
      forecast: pts(j['forecast']),
      recent: pts(j['recent']),
      testRmse: rmse,
    );
  }

  /// Level at roughly [hours] ahead of [basedOn], if forecast.
  LevelPoint? at(int hours) =>
      hours >= 1 && hours <= forecast.length ? forecast[hours - 1] : null;

  Duration age(DateTime nowUtc) => nowUtc.difference(issuedAt);
}

class LevelPoint {
  const LevelPoint(this.time, this.level);
  final DateTime time; // UTC
  final double level;
}

/// A UTC instant as a plain Malaysian-local DateTime (UTC+8, no DST), for
/// display and for the station's "updated" time.
DateTime myt(DateTime utc) {
  final d = utc.toUtc().add(const Duration(hours: 8));
  return DateTime(d.year, d.month, d.day, d.hour, d.minute);
}

/// The newest reading of a live station (a Supabase `station_readings` row,
/// upserted hourly by the FloodSense laptop from JPS).
class Reading {
  Reading({required this.stationId, required this.observedAt, required this.level});

  final String stationId;
  final DateTime observedAt; // UTC
  final double level;

  factory Reading.fromJson(Map<String, dynamic> j) => Reading(
        stationId: j['station_id'] as String,
        observedAt: DateTime.parse(j['observed_at'] as String).toUtc(),
        level: (j['level_m'] as num).toDouble(),
      );
}
