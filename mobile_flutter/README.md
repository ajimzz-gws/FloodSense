# FloodSense (Flutter prototype)

Flood alert app for Terengganu river stations. **Prototype:** Bukit Tumbuh and Drawbridge are live.
Three sample stations appear only in Demo mode, and the app does not use the FastAPI backend.

**Live data:** the weather forecast comes from MET Malaysia via the government open data API,
so it needs internet. If the request fails, the app shows the last forecast it saved.

**Live readings and LSTM forecast:** Bukit Tumbuh's and Drawbridge's latest readings
(`station_readings`) and Bukit Tumbuh's 12 h forecast (`predictions`) come from Supabase. The
forecasting laptop publishes them every hour (see `../model/README.md`). Copy `env.example.json` to `env.json`, fill in the
Supabase URL and the **anon** key (read-only, safe in an app), and pass it at build time. `env.json`
is git-ignored. For a local test without Supabase,
`--dart-define=FORECAST_URL=http://10.0.2.2:8765/predictions.json` and
`--dart-define=READINGS_URL=http://10.0.2.2:8765/readings.json` read JSON files instead.

## Run

```powershell
flutter emulators --launch Medium_Phone
Copy-Item env.example.json env.json      # first time only; then fill in the values
flutter run --release --dart-define-from-file=env.json
```

Use `--release` on the emulator, and give `Medium_Phone` 4 GB of RAM. Debug builds use about twice
the memory and Android's low-memory killer may close the app. If the emulator hangs, cold boot it:
`emulator -avd Medium_Phone -no-snapshot-load`.

**Web (evaluation build):** the same code builds for browsers and is published to GitHub Pages from the
`web-evaluation` branch. What works on web, configuration and the manual publishing steps are in
[`WEB_DEPLOYMENT.md`](WEB_DEPLOYMENT.md).

## Demo script

1. **Home** shows your station's live reading (Bukit Tumbuh by default) and its 12 h forecast.
2. **Settings → Demo mode** (switch). A purple *DEMO MODE · not real data* bar appears on every
   tab, and the sample stations appear. Tap **Demo controls**.
3. Tap **Alert / Warning / Danger**, or press **Play rising flood**. Each time the level moves *up*
   a stage, users in the impact zone get a full-screen alert and a phone notification. Turn on
   **Pretend I am at this station** if the phone is far away. In the emulator you can also set the
   GPS: `adb emu geo fix 103.1000 5.3100` (at Bukit Tumbuh).
4. **Test alert outside the app:** tap it, then leave the app or lock the phone. After 10 s the
   station goes to Danger and the real notification arrives (Danger keeps sounding until tapped).
5. Switch Demo mode off (or tap **Turn off** on the bar): every level goes back to real data.
6. **Settings:** English / Bahasa Melayu, three text sizes, location tracking.

## Thresholds: Drawbridge (JPS `_TKTG0097`, station no. 0670341WL)

| Level | Range | Colour (official JPS) |
|---|---|---|
| Normal (Normal) | < 1.40 m (usual level 0.30 m) | cyan `#28C6E4` |
| Alert (Waspada) | ≥ 1.40 m | yellow `#F4E119` |
| Warning (Amaran) | ≥ 1.60 m | orange `#DE6408` |
| Danger (Bahaya) | ≥ 1.80 m | red `#C00F0C` |

Bukit Tumbuh (`_TKTG0002`): Alert 1.60 m, Warning 2.00 m, Danger 2.50 m (usual level 0.50 m).
The other three stations (Besut, Dungun, Kemaman) are **sample data**, shown only in Demo mode.

## Code map

| Path | What |
|---|---|
| `lib/data/stations_data.dart` | Stations and thresholds (`live` / `liveForecast` / `isSample` flags, `shortName`). Edit here to add stations |
| `lib/models/station.dart` | Station model and `classify()` (level → status); `hasReading` hides a live station's placeholder |
| `lib/services/alert_engine.dart` | Alert rules (pure Dart, unit tested) |
| `lib/state/app_state.dart` | App state: settings, location, demo controls, firing alerts |
| `lib/services/location_service.dart` | Continuous GPS via a foreground service |
| `lib/services/notification_service.dart` | System notifications: coloured stage icon, repeating Danger sound, cancel on "I understand" |
| `lib/services/weather_service.dart` | 7-day MET Malaysia forecast from `api.data.gov.my/weather/forecast` (no key), cached for offline use |
| `lib/models/weather.dart` | Forecast model, Malay→English translation of MET phrases, rain severity |
| `lib/widgets/weather_card.dart` | Forecast card on Home (below the water level) |
| `lib/widgets/forecast_card.dart` | LSTM river-level forecast: observed vs 6 h prediction, chart (shaded prediction, typical-error band), 3/6/12 h values, caveat |
| `lib/widgets/level_widgets.dart` | Shared widgets: `Section`, `SectionHeader`, `SourceLine`, `StageSwatch`, `LevelChip`, `LevelGauge`, `ThresholdTable`, `NoteBox` |
| `lib/services/prediction_service.dart` | Reads the latest forecast (`predictions`) and reading (`station_readings`) from Supabase with the anon key, cached offline |
| `lib/models/prediction.dart` | `Prediction` and `Reading` rows; `myt()` shows every time in Malaysian time |
| `lib/theme/app_theme.dart` | Official JPS stage colours (`JpsStage`), tints, brand colours, `Space` / `Radii` tokens, text sizes |
| `lib/config.dart` | Build-time config (`--dart-define-from-file=env.json`) |
| `assets/icon/` | App icon source (logo). Regenerate with `dart run flutter_launcher_icons` |
| `lib/l10n/strings.dart` | All English and Malay text |
| `lib/screens/` | Home, Stations, Map, Settings, About & data sources, Demo, full-screen Alert |
| `android/app/src/main/res/drawable-nodpi/ic_level_*.png` | Coloured stage icons for notifications (kept in release builds by `res/raw/keep.xml`) |
| `test/` | 33 tests (`flutter test`): thresholds and alert rules, MET translation, Supabase rows, time zones, demo |

## Design rules

- Stage colours are the official JPS values, used only for stages and never as text colour (text on
  them is dark, white on Bahaya). Every stage is colour + icon + word.
- Every data block has a source line; LSTM output is always labelled as a prediction.
- A live station with no reading yet shows "No live reading yet", never its placeholder values.
- All text is in `lib/l10n/strings.dart`, in English and Bahasa Melayu.

## Alert rule

Alert once per step up (Normal → Alert → Warning → Danger), only for people in the station's
5 km zone (plus anyone who picked it as their station, if that setting is on). Falling water
resets this, so a second rise alerts again.

**Production path (not built yet):** each zone becomes a Firebase Cloud Messaging topic. The phone
subscribes to a zone's topic when it enters the zone and unsubscribes when it leaves. The server sends
one message per topic when a station crosses a threshold. The UI and alert screen stay the same.
