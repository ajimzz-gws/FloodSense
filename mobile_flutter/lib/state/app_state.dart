import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/stations_data.dart';
import '../l10n/strings.dart';
import '../models/flood_level.dart';
import '../models/station.dart';
import '../services/alert_engine.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/weather_service.dart';
import '../services/prediction_service.dart';
import '../models/prediction.dart';
import '../theme/app_theme.dart';

/// An alert the UI should show full-screen.
class AlertEvent {
  AlertEvent(this.station, this.level, this.metres, {this.demo = false});
  final Station station;
  final FloodLevel level;
  final double metres;

  /// Raised by Demo mode, not by real data.
  final bool demo;
}

/// The whole app's state: stations, the user's settings and location,
/// and the alert logic that ties them together.
class AppState extends ChangeNotifier {
  AppState({
    required SharedPreferences prefs,
    required NotificationService notifications,
    required LocationService location,
    required WeatherService weather,
    required PredictionService predictions,
  })  : _prefs = prefs,
        _notifications = notifications,
        _location = location,
        _weather = weather,
        _predictions = predictions {
    _language = AppLanguage.values[_prefs.getInt('language') ?? 0];
    _textScale = _prefs.getDouble('textScale') ?? 1.0;
    _trackingEnabled = _prefs.getBool('tracking') ?? true;
    _alertMyStation = _prefs.getBool('alertMyStation') ?? true;
    final saved = _prefs.getString('myStation');
    if (saved != null && _all.any((s) => s.id == saved)) _myStationId = saved;
    for (final s in _all) {
      // Remembered across app restarts, so an ongoing flood alerts once per
      // rise rather than on every app open.
      final alerted = _prefs.getInt('alerted_${s.id}');
      _lastNotified[s.id] = alerted != null && alerted < FloodLevel.values.length
          ? FloodLevel.values[alerted]
          : FloodLevel.normal;
    }
  }

  final SharedPreferences _prefs;
  final NotificationService _notifications;
  final LocationService _location;
  final WeatherService _weather;
  final PredictionService _predictions;

  final List<Station> _all = buildStations();
  final Map<String, FloodLevel> _lastNotified = {};

  /// Stations the user can see: sample stations only exist in Demo mode.
  List<Station> get stations =>
      _demoMode ? _all : _all.where((s) => !s.isSample).toList(growable: false);

  // ---------- Settings ----------
  late AppLanguage _language;
  late double _textScale;
  late bool _trackingEnabled;
  late bool _alertMyStation;
  static const _defaultStationId = '_TKTG0002'; // Bukit Tumbuh: live LSTM forecast
  String _myStationId = _defaultStationId;

  AppLanguage get language => _language;
  S get s => S(_language);
  double get textScale => _textScale;
  bool get trackingEnabled => _trackingEnabled;
  bool get alertMyStation => _alertMyStation;
  /// A sample station picked in Demo mode falls back to the default
  /// once Demo mode is off (the choice is kept for next time).
  Station get myStation {
    final st = stationById(_myStationId);
    return st.isSample && !_demoMode ? stationById(_defaultStationId) : st;
  }

  Station stationById(String id) => _all.firstWhere((s) => s.id == id);

  void setLanguage(AppLanguage l) {
    _language = l;
    _prefs.setInt('language', l.index);
    notifyListeners();
    if (_trackingEnabled) _startTracking(); // refresh notification text
  }

  void setTextScale(double v) {
    _textScale = v;
    _prefs.setDouble('textScale', v);
    notifyListeners();
  }

  void setMyStation(String id) {
    _myStationId = id;
    _prefs.setString('myStation', id);
    notifyListeners();
    _evaluateAll();
    loadForecast();
  }

  // ---------- Weather (MET Malaysia) ----------
  final Map<String, ForecastResult> _forecasts = {};
  final Set<String> _forecastLoading = {};
  final Set<String> _forecastFailed = {};

  ForecastResult? forecastFor(Station st) => _forecasts[st.metLocationId];
  bool forecastLoading(Station st) => _forecastLoading.contains(st.metLocationId);
  bool forecastFailed(Station st) => _forecastFailed.contains(st.metLocationId);

  /// Fetch the forecast for my station. Re-uses a result less than
  /// 30 minutes old unless [force] is set.
  /// Pull-to-refresh on Home: river forecast and weather together.
  Future<void> refreshAll() async {
    await Future.wait([loadPredictions(), loadForecast(force: true)]);
  }

  Future<void> loadForecast({bool force = false}) async {
    final id = myStation.metLocationId;
    final have = _forecasts[id];
    if (_forecastLoading.contains(id)) return;
    if (!force &&
        have != null &&
        !have.fromCache &&
        DateTime.now().difference(have.fetchedAt) < const Duration(minutes: 30)) {
      return;
    }
    _forecastLoading.add(id);
    _forecastFailed.remove(id);
    notifyListeners();
    try {
      _forecasts[id] = await _weather.fetch(id);
    } catch (e) {
      debugPrint('[Weather] $e');
      _forecastFailed.add(id);
    } finally {
      _forecastLoading.remove(id);
      notifyListeners();
    }
  }

  void setAlertMyStation(bool v) {
    _alertMyStation = v;
    _prefs.setBool('alertMyStation', v);
    notifyListeners();
    _evaluateAll();
  }

  // ---------- Location ----------
  LocationStatus _locationStatus = LocationStatus.off;
  LatLng? _realPosition;
  String? _pretendAtStationId; // demo: put the user at a station

  LocationStatus get locationStatus => _locationStatus;
  String? get pretendAtStationId => _pretendAtStationId;

  /// Where the app thinks the user is (demo override wins).
  LatLng? get position => _pretendAtStationId != null
      ? stationById(_pretendAtStationId!).location
      : _realPosition;

  double? distanceKm(Station st) {
    final p = position;
    if (p == null) return null;
    return const Distance().as(LengthUnit.Meter, p, st.location) / 1000.0;
  }

  bool isInZone(Station st) {
    final d = distanceKm(st);
    return d != null && d <= st.zoneRadiusKm;
  }

  /// Who should be alerted for this station: people in its zone, plus
  /// (optionally) anyone who picked it as their station.
  bool isAffected(Station st) =>
      isInZone(st) || (_alertMyStation && st.id == _myStationId);

  Future<void> initPermissionsAndTracking() async {
    loadForecast();
    loadPredictions();
    _predictionTimer ??=
        Timer.periodic(const Duration(minutes: 10), (_) => loadPredictions());
    await _notifications.requestPermission();
    if (_trackingEnabled) await _enableTracking();
    _evaluateAll();
  }

  Future<void> setTrackingEnabled(bool v) async {
    _trackingEnabled = v;
    _prefs.setBool('tracking', v);
    if (v) {
      await _enableTracking();
    } else {
      _location.stop();
      _realPosition = null;
      _locationStatus = LocationStatus.off;
      notifyListeners();
    }
  }

  Future<void> _enableTracking() async {
    _locationStatus = LocationStatus.waiting;
    notifyListeners();
    final status = await _location.requestPermission();
    if (status != LocationStatus.on) {
      _locationStatus = status;
      notifyListeners();
      return;
    }
    _startTracking();
  }

  void _startTracking() {
    if (_locationStatus == LocationStatus.denied ||
        _locationStatus == LocationStatus.serviceDisabled) {
      return;
    }
    _location.start(
      notificationTitle: s.trackingNotifTitle,
      notificationText: s.trackingNotifBody,
      onPosition: (p) {
        _realPosition = p;
        _locationStatus = LocationStatus.on;
        notifyListeners();
        _evaluateAll();
      },
      onError: (e) {
        debugPrint('[Location] $e');
      },
    );
  }

  Future<void> openPhoneSettings() => _location.openPhoneSettings();

  // ---------- Demo controls ----------
  /// Demo mode shows the sample stations and allows made-up levels. It is
  /// not saved: every app start is real data only.
  bool _demoMode = false;
  bool get demoMode => _demoMode;

  void setDemoMode(bool on) {
    if (on == _demoMode) return;
    if (!on) resetAll(); // leave demo with real readings only
    _demoMode = on;
    notifyListeners();
    loadForecast();
  }

  Timer? _scenario;
  String? _scenarioStationId;
  bool get scenarioRunning => _scenario != null;
  String? get scenarioStationId => _scenarioStationId;

  void setLevel(String stationId, double metres) {
    final st = stationById(stationId);
    st.currentLevel = double.parse(metres.toStringAsFixed(2));
    st.updatedAt = DateTime.now();
    notifyListeners();
    _evaluate(st);
  }

  /// Jump to just inside a level (normal = back to the real reading).
  void jumpTo(String stationId, FloodLevel level) {
    final st = stationById(stationId);
    setLevel(stationId, level == FloodLevel.normal ? st.demoNormalLevel : st.thresholdFor(level) + 0.05);
  }

  void setPretendAtStation(String? stationId) {
    _pretendAtStationId = stationId;
    notifyListeners();
    _evaluateAll();
  }

  /// Raise the water in steps from its current level to just past Danger.
  void playScenario(String stationId) {
    stopScenario();
    final st = stationById(stationId);
    final target = st.dangerLevel + 0.15;
    if (st.currentLevel >= target) st.resetToReal();
    const steps = 16;
    final step = (target - st.currentLevel) / steps;
    var i = 0;
    _scenarioStationId = stationId;
    _scenario = Timer.periodic(const Duration(milliseconds: 1500), (t) {
      i++;
      setLevel(stationId, st.currentLevel + step);
      if (i >= steps) stopScenario();
    });
    notifyListeners();
  }

  void stopScenario() {
    _scenario?.cancel();
    _scenario = null;
    _scenarioStationId = null;
    _testAlert?.cancel();
    _testAlert = null;
    _testAlertDue = null;
    notifyListeners();
  }

  /// "Test alert outside the app": start the station at Normal, then after
  /// [delay] jump it to [level], so the user has time to leave the app and
  /// see the real notification arrive.
  Timer? _testAlert;
  DateTime? _testAlertDue;
  DateTime? get testAlertDue => _testAlertDue;

  void scheduleTestAlert(String stationId, FloodLevel level,
      {Duration delay = const Duration(seconds: 10)}) {
    stopScenario();
    _pretendAtStationId = stationId; // make sure the user is affected
    jumpTo(stationId, FloodLevel.normal);
    _testAlertDue = DateTime.now().add(delay);
    _testAlert = Timer(delay, () {
      _testAlert = null;
      _testAlertDue = null;
      jumpTo(stationId, level);
    });
    notifyListeners();
  }

  void resetAll() {
    stopScenario();
    for (final st in _all) {
      st.resetToReal();
      _setLastNotified(st.id, st.level);
    }
    _pretendAtStationId = null;
    notifyListeners();
  }

  // ---------- Alerts ----------
  AlertEvent? _pendingAlert;
  AlertEvent? get pendingAlert => _pendingAlert;

  /// The UI calls this once it has shown the pending alert.
  AlertEvent? takePendingAlert() {
    final a = _pendingAlert;
    _pendingAlert = null;
    return a;
  }

  void _setLastNotified(String id, FloodLevel level) {
    if (_lastNotified[id] == level) return;
    _lastNotified[id] = level;
    _prefs.setInt('alerted_$id', level.index);
  }

  void _evaluateAll() {
    for (final st in stations) {
      _evaluate(st);
    }
  }

  void _evaluate(Station st) {
    if (st.isSample && !_demoMode) return;
    // A live station shows a placeholder reading until the first live one
    // arrives. Judging alerts on it would look like "the water fell" and
    // wipe the saved alert memory, so wait for real data (or a demo value).
    if (st.live && !st.hasLiveReading && !st.isDemoValue) return;
    final decision = AlertEngine.decide(
      current: st.level,
      lastNotified: _lastNotified[st.id]!,
      inZone: isAffected(st),
    );
    _setLastNotified(st.id, decision.lastNotified);
    if (decision.notify) _fireAlert(st);
  }

  void _fireAlert(Station st) {
    final lvl = st.level;
    final metres = st.currentLevel.toStringAsFixed(2);
    // The banner shows only ~18 characters of title beside the stage icon,
    // so the title is just the stage and the place ("DANGER: Bukit Tumbuh").
    // The advice comes first in the body; the level and full name after it.
    final demo = _demoMode ? '${s.demoTag} ' : '';
    _notifications.showFloodAlert(
      id: notificationId(st),
      level: lvl,
      title: '${s.levelName(lvl).toUpperCase()}: ${st.shortName}',
      body: '$demo${s.levelAdvice(lvl)}\n${s.alertBody(st.shortName, s.levelName(lvl), metres)}',
      color: LevelStyle.of(lvl).background,
    );
    _pendingAlert = AlertEvent(st, lvl, st.currentLevel, demo: _demoMode);
    notifyListeners();
  }

  static int notificationId(Station st) => st.id.hashCode & 0x7fffffff;

  /// The user has seen the alert in the app: stop a repeating Danger sound.
  void acknowledgeAlert(Station st) => _notifications.cancel(notificationId(st));

  // ---------- Live data (published by the FloodSense laptop) ----------
  final Map<String, PredictionResult> _predictionResults = {};
  final Set<String> _predictionLoading = {};
  Timer? _predictionTimer;

  bool get predictionsConfigured => _predictions.configured;
  PredictionResult? predictionFor(Station st) => _predictionResults[st.id];
  bool predictionLoading(Station st) => _predictionLoading.contains(st.id);

  /// Fetch the newest reading (and forecast, where there is one) for every
  /// live station. The newer of the two observed levels becomes the
  /// station's current reading, so alerts run on live data.
  Future<void> loadPredictions() async {
    if (!_predictions.configured) return;
    for (final st in _all.where((s) => s.live)) {
      if (_predictionLoading.contains(st.id)) continue;
      _predictionLoading.add(st.id);
      notifyListeners();
      try {
        final (reading, pred) = await (
          _orNull('Reading', _predictions.fetchReading(st.id)),
          st.liveForecast ? _orNull('Prediction', _predictions.fetchLatest(st.id)) : Future.value(null),
        ).wait;
        if (pred != null) _predictionResults[st.id] = pred;
        // Whichever is newer: the 5-minute reading, or the hourly level the
        // forecast was based on.
        final candidates = [
          if (reading != null) (reading.observedAt, reading.level),
          if (pred != null) (pred.prediction.basedOn, pred.prediction.observedLevel),
        ]..sort((a, b) => b.$1.compareTo(a.$1));
        if (candidates.isNotEmpty) {
          st.applyLiveReading(candidates.first.$2, myt(candidates.first.$1));
        }
      } finally {
        _predictionLoading.remove(st.id);
        notifyListeners();
        _evaluate(st);
      }
    }
  }

  static Future<T?> _orNull<T>(String what, Future<T> f) async {
    try {
      return await f;
    } catch (e) {
      debugPrint('[$what] $e');
      return null;
    }
  }

  @override
  void dispose() {
    _testAlert?.cancel();
    _predictionTimer?.cancel();
    _scenario?.cancel();
    _location.stop();
    super.dispose();
  }
}
