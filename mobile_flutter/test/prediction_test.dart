import 'package:floodsense/data/stations_data.dart';
import 'package:floodsense/models/flood_level.dart';
import 'package:floodsense/models/prediction.dart';
import 'package:flutter_test/flutter_test.dart';

/// A row shaped exactly like model/predict.py publishes to Supabase.
Map<String, dynamic> row() => {
      'station_id': '_TKTG0002',
      'model_version': 'lstm-bt-test',
      'issued_at': '2026-12-02T09:12:00+00:00',
      'based_on': '2026-12-02T17:00:00+08:00',
      'observed_level_m': 0.32,
      'peak_level_m': 1.17,
      'peak_time': '2026-12-03T03:00:00+08:00',
      'forecast': [
        for (var i = 1; i <= 12; i++)
          {'time': '2026-12-02T${(17 + i) % 24 < 10 ? '0' : ''}${(17 + i) % 24}:00:00+08:00', 'level_m': 0.3 + i * 0.05, 'stage': 'normal'},
      ],
      'recent': [
        {'time': '2026-12-02T16:00:00+08:00', 'level_m': 0.30},
        {'time': '2026-12-02T17:00:00+08:00', 'level_m': 0.32},
      ],
      'test_rmse_m': {'6h': 0.096, '12h': 0.132},
    };

void main() {
  test('parses a published prediction row', () {
    final p = Prediction.fromJson(row());
    expect(p.stationId, '_TKTG0002');
    expect(p.forecast, hasLength(12));
    expect(p.at(6)!.level, closeTo(0.6, 1e-9));
    expect(p.testRmse['6h'], 0.096);
  });

  test('times are shown in Malaysian time whatever the phone zone', () {
    final p = Prediction.fromJson(row());
    expect(p.basedOn.isUtc, isTrue);
    expect(myt(p.basedOn), DateTime(2026, 12, 2, 17, 0));
    expect(myt(p.issuedAt), DateTime(2026, 12, 2, 17, 12));
  });

  test('live reading updates the station but keeps a demo value', () {
    final st = buildStations().firstWhere((s) => s.id == '_TKTG0002');
    expect(st.liveForecast, isTrue);
    st.applyLiveReading(1.7, DateTime(2026, 12, 2, 18));
    expect(st.currentLevel, 1.7);
    expect(st.level, FloodLevel.alert);
    expect(st.hasLiveReading, isTrue);

    st.currentLevel = 2.6; // demo override
    st.applyLiveReading(0.4, DateTime(2026, 12, 2, 19));
    expect(st.currentLevel, 2.6, reason: 'demo value must survive a live refresh');
    st.resetToReal();
    expect(st.currentLevel, 0.4);
  });

  test('demo Normal button gives a Normal level even when live is at Alert', () {
    final st = buildStations().firstWhere((s) => s.id == '_TKTG0002');
    st.applyLiveReading(1.65, DateTime(2026, 12, 2, 18)); // live = Alert
    expect(st.classify(st.demoNormalLevel), FloodLevel.normal);
    st.applyLiveReading(0.32, DateTime(2026, 12, 2, 19)); // live = Normal
    expect(st.demoNormalLevel, 0.32, reason: 'use the real reading when it is Normal');
  });

  test('parses a published station reading (Drawbridge)', () {
    final r = Reading.fromJson({
      'station_id': '_TKTG0097',
      'station_name': 'Sg. Terengganu di Drawbridge (F1)',
      'observed_at': '2026-12-03T03:00:00+08:00',
      'level_m': 1.17,
      'stage': 'normal',
      'thresholds': {'normal': 0.3, 'alert': 1.4, 'warning': 1.6, 'danger': 1.8},
      'recent': [],
    });
    expect(r.stationId, '_TKTG0097');
    expect(r.level, 1.17);
    expect(myt(r.observedAt), DateTime(2026, 12, 3, 3, 0));
  });

  test('Bukit Tumbuh and Drawbridge are live; sample stations are demo-only', () {
    final all = buildStations();
    final live = all.where((s) => s.live).map((s) => s.id).toList();
    expect(live, ['_TKTG0002', '_TKTG0097']);
    expect(all.where((s) => s.liveForecast).map((s) => s.id), ['_TKTG0002']);
    for (final s in all.where((s) => s.isSample)) {
      expect(s.live, isFalse, reason: s.id);
    }
    for (final s in all) {
      expect(s.shortName.length, lessThan(16), reason: 'short enough for a notification title');
    }
  });
}
