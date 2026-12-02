import 'package:latlong2/latlong.dart';

import 'flood_level.dart';

/// A river water-level station and its alert thresholds (in metres),
/// in the same shape InfoBanjir publishes them.
class Station {
  Station({
    required this.id,
    required this.name,
    required this.shortName,
    required this.district,
    required this.river,
    required this.basin,
    required this.location,
    required this.normalLevel,
    required this.alertLevel,
    required this.warningLevel,
    required this.dangerLevel,
    required this.realLevel,
    required this.realReadingTime,
    required this.metLocationId,
    this.zoneRadiusKm = 5.0,
    this.isSample = false,
    this.live = false,
    this.liveForecast = false,
  })  : currentLevel = realLevel,
        updatedAt = realReadingTime;

  final String id;
  final String name;

  /// The place name people know (e.g. "Bukit Tumbuh"), for notifications
  /// and other tight spaces.
  final String shortName;
  final String district;
  final String river;
  final String basin;
  final LatLng location;

  /// Thresholds in metres.
  final double normalLevel;
  final double alertLevel;
  final double warningLevel;
  final double dangerLevel;

  /// The reading taken from the data source (kept so the demo can reset).
  /// Updated from the live forecast for live stations, so not final.
  double realLevel;
  DateTime realReadingTime;

  /// MET Malaysia forecast location (district ID, e.g. "Ds048").
  final String metLocationId;

  /// Everyone within this distance of the station is in its impact zone.
  final double zoneRadiusKm;

  /// True for made-up stations that only exist to fill the demo.
  final bool isSample;

  /// True when the FloodSense laptop publishes this station's latest JPS
  /// reading (Supabase `station_readings`).
  final bool live;

  /// True when the laptop also publishes a 12 h LSTM forecast (`predictions`).
  final bool liveForecast;

  /// Set once a live reading has actually arrived.
  bool hasLiveReading = false;

  /// Apply a new live reading. A demo value set by hand is kept until reset.
  void applyLiveReading(double metres, DateTime at) {
    final wasDemo = isDemoValue;
    realLevel = metres;
    realReadingTime = at;
    hasLiveReading = true;
    if (!wasDemo) {
      currentLevel = metres;
      updatedAt = at;
    }
  }

  /// Current water level in metres. Changed by the demo controls.
  double currentLevel;
  DateTime updatedAt;

  bool get isDemoValue => currentLevel != realLevel;

  /// False for a live station whose first live reading has not arrived: its
  /// level and time are placeholders and must never be shown as a reading.
  /// (A demo value set by hand counts; it is labelled as such.)
  bool get hasReading => !live || hasLiveReading || isDemoValue;

  FloodLevel get level => classify(currentLevel);

  /// Map a water level to a status. A level at or above a threshold
  /// takes that status (e.g. exactly 1.80 m is Danger).
  FloodLevel classify(double metres) {
    if (metres >= dangerLevel) return FloodLevel.danger;
    if (metres >= warningLevel) return FloodLevel.warning;
    if (metres >= alertLevel) return FloodLevel.alert;
    return FloodLevel.normal;
  }

  /// The threshold value where [lvl] starts (normal uses the normal level).
  double thresholdFor(FloodLevel lvl) => switch (lvl) {
        FloodLevel.normal => normalLevel,
        FloodLevel.alert => alertLevel,
        FloodLevel.warning => warningLevel,
        FloodLevel.danger => dangerLevel,
      };

  /// Level the demo "Normal" button jumps to: the real reading if it is
  /// Normal, otherwise the station's usual (normal) level. A live station
  /// that is really at Alert must still be able to demo Normal.
  double get demoNormalLevel =>
      classify(realLevel) == FloodLevel.normal ? realLevel : normalLevel;

  void resetToReal() {
    currentLevel = realLevel;
    updatedAt = realReadingTime;
  }
}
