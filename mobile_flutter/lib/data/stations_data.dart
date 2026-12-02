import 'package:latlong2/latlong.dart';

import '../models/station.dart';

/// Hardcoded station data for the prototype.
///
/// Bukit Tumbuh and Drawbridge are LIVE: the FloodSense laptop publishes
/// their latest JPS reading every hour (and an LSTM forecast for Bukit
/// Tumbuh). The others are SAMPLE stations with made-up readings and
/// thresholds. They only appear in Demo mode, labelled "Sample data".
///
/// metLocationId is the MET Malaysia forecast district for each station
/// (from api.data.gov.my/weather/forecast).
List<Station> buildStations() => [
      // LIVE: readings and a 12 h LSTM forecast come from the FloodSense
      // laptop via Supabase (model/predict.py). The level and time below are
      // only placeholders until the first live reading arrives.
      // Coordinates are approximate - verify against the JPS station list.
      Station(
        id: '_TKTG0002',
        name: 'Sg. Terengganu di Bukit Tumbuh (F1)',
        shortName: 'Bukit Tumbuh',
        district: 'Kuala Terengganu',
        river: 'Sungai Terengganu',
        basin: 'Sg. Terengganu',
        location: const LatLng(5.3100, 103.1000),
        normalLevel: 0.50,
        alertLevel: 1.60,
        warningLevel: 2.00,
        dangerLevel: 2.50,
        realLevel: 0.32,
        realReadingTime: DateTime(2026, 12, 2, 17, 0),
        metLocationId: 'Ds048',
        live: true,
        liveForecast: true,
      ),
      // LIVE reading only (no forecast). JPS station no. 0670341WL.
      Station(
        id: '_TKTG0097',
        name: 'Sg. Terengganu di Drawbridge (F1)',
        shortName: 'Drawbridge',
        district: 'Kuala Terengganu',
        river: 'Sungai Terengganu',
        basin: 'Sg. Terengganu',
        location: const LatLng(5.3344, 103.1418),
        normalLevel: 0.30,
        alertLevel: 1.40,
        warningLevel: 1.60,
        dangerLevel: 1.80,
        realLevel: -0.30,
        realReadingTime: DateTime(2026, 11, 24, 14, 0),
        metLocationId: 'Ds048',
        live: true,
      ),
      Station(
        id: 'SAMPLE-01',
        name: 'Sg. Besut di Jerteh',
        shortName: 'Jerteh',
        district: 'Besut',
        river: 'Sungai Besut',
        basin: 'Sg. Besut',
        location: const LatLng(5.7370, 102.4910),
        normalLevel: 1.00,
        alertLevel: 2.50,
        warningLevel: 3.00,
        dangerLevel: 3.50,
        realLevel: 1.20,
        realReadingTime: DateTime(2026, 11, 24, 14, 0),
        metLocationId: 'Ds037',
        isSample: true,
      ),
      Station(
        id: 'SAMPLE-02',
        name: 'Sg. Dungun di Bandar Dungun',
        shortName: 'Dungun',
        district: 'Dungun',
        river: 'Sungai Dungun',
        basin: 'Sg. Dungun',
        location: const LatLng(4.7570, 103.4140),
        normalLevel: 0.50,
        alertLevel: 1.60,
        warningLevel: 2.00,
        dangerLevel: 2.40,
        realLevel: 1.75,
        realReadingTime: DateTime(2026, 11, 24, 14, 0),
        metLocationId: 'Ds056',
        isSample: true,
      ),
      Station(
        id: 'SAMPLE-03',
        name: 'Sg. Kemaman di Chukai',
        shortName: 'Chukai',
        district: 'Kemaman',
        river: 'Sungai Kemaman',
        basin: 'Sg. Kemaman',
        location: const LatLng(4.2330, 103.4240),
        normalLevel: 0.80,
        alertLevel: 2.00,
        warningLevel: 2.60,
        dangerLevel: 3.10,
        realLevel: 0.95,
        realReadingTime: DateTime(2026, 11, 24, 14, 0),
        metLocationId: 'Ds065',
        isSample: true,
      ),
    ];
