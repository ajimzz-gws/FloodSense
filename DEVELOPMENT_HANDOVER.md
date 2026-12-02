# FloodSense: development handover

**State as of 2026-12-03 (Malaysia time).** This file is a snapshot of where the project stands,
so the next session can pick up without the conversation history. Durable rules and architecture
facts live in [`CLAUDE.md`](CLAUDE.md); read that first. Update this file at the end of each
working session.

---

## 1. Project status

### Completed
| Area | What works |
|---|---|
| **Flutter app** (Android) | Home, Stations, Map, Settings, Demo controls, full-screen alert screen; English / Bahasa Melayu; three text sizes; app icon, splash and notification icon from the logo |
| **Live river station** | Bukit Tumbuh (`_TKTG0002`): live reading + 12 h LSTM forecast card (chart, plain-language summary, 3/6/12 h tiles, typical error), read from Supabase with the anon key, cached for offline use |
| **Alerts (on device)** | Local notification + full-screen alert, once per rise in stage, for users inside a station's 5 km zone (or "my station" if enabled); memory persisted across restarts |
| **Location** | Continuous tracking via a geolocator foreground service (permanent notification) |
| **Weather** | Live 7-day MET Malaysia forecast (api.data.gov.my, no key), Malay→English translation, heavy-rain note, offline cache |
| **Data pipeline** | `pipeline/floodsense_collect.py`: JPS gauges + Open-Meteo ERA5 + marine → QC → hourly table; 2021–2024 downloaded and built (`pipeline/data/floodsense_hourly.csv`, committed) |
| **LSTM** | PyTorch model trained (`model/artifacts/`, version `lstm-bt-20261202-1024`), report + plot generated |
| **Live forecasting** | `model/predict.py` runs hourly on the laptop via Windows Task Scheduler and publishes one row per run to Supabase |
| **Supabase** | Project created by the user; `predictions` table + RLS (anon read-only) applied; publish and anon read verified |
| **Docs** | README (root, model, app, backend), CLAUDE.md, this file |

### Partially implemented
- **Other stations:** Drawbridge (`0670341WL`) uses one hardcoded real InfoBanjir reading (24/11/2026 14:00). Besut, Dungun and Kemaman are **sample data**, labelled as such in the app.
- **Bukit Tumbuh location** in the app (5.31, 103.10) is **approximate**, and the 5 km alert zone depends on it.
- **Warning-level forecasting:** the model is accurate overall but rarely predicts Warning peaks (see §5).
- **Background tracking:** works while the app is open or in the background; stops if the app is swiped away or the phone restarts.
- **Backend (`backend/`):** paused. It runs and its smoke test passes, but it is an Expo-era prototype with mock Klang Valley stations, no authentication, and push delivery stubbed out.
- **README demo video:** the YouTube link is a placeholder (`VIDEO_ID`).

### Not started
- Server-side push (Firebase Cloud Messaging topic per alert zone).
- Notifications triggered by the **forecast** (only the observed level triggers alerts today).
- Live data for stations other than Bukit Tumbuh.
- Testing on a real Android phone; any iOS build.
- Re-evaluation / retraining on 2025/26 monsoon data.
- Automated widget or integration tests; CI.
- Release signing (release builds use the debug key).

---

## 2. Architecture

```
JPS PublicInfoBanjir ─┐                       ┌─────────────── laptop (Windows) ───────────────┐
(5 JPS req/h, polite) ├──► pipeline/floodsense_collect.py ──► model/predict.py (LSTM, CPU) ────┼──► Supabase `predictions`
Open-Meteo marine ────┘     (fetch, cache, QC, hourly)         hourly via Task Scheduler       │     (one row per run)
                                                                                               └──────────────┬─────────
                                                                                                              │ anon key (read-only)
api.data.gov.my (MET) ─────────────────────────────────────────────────────────────────► Flutter app ◄────────┘
OpenStreetMap tiles ───────────────────────────────────────────────────────────────────►  (Android)
```

| Layer | Tech | Key files |
|---|---|---|
| **App** | Flutter 3.41.6 / Dart 3.11, `provider` (one `AppState` ChangeNotifier), `flutter_map` + OSM, `geolocator`, `flutter_local_notifications`, `shared_preferences`, `http` | `lib/state/app_state.dart`, `lib/screens/*`, `lib/widgets/*`, `lib/services/*`, `lib/data/stations_data.dart`, `lib/l10n/strings.dart`, `lib/config.dart` |
| **App config** | Build-time `--dart-define-from-file=env.json` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`; optional `FORECAST_URL` for local testing) | `mobile_flutter/env.example.json` |
| **Pipeline** | Python 3.14, `requests`, `pandas` | `pipeline/floodsense_collect.py` |
| **Model** | PyTorch 2.15 (CPU), numpy, pandas, matplotlib | `model/features.py` (shared train/live features), `model/net.py`, `model/train.py`, `model/predict.py` |
| **Scheduling** | Windows Task Scheduler task "FloodSense hourly forecast", at :10 past each hour, only while logged in | `model/run_hourly.ps1`, `model/register_task.ps1` |
| **Database** | Supabase Postgres, table `public.predictions`, RLS: anon/authenticated SELECT only; the laptop writes with service_role | `supabase/schema.sql` |
| **Backend** | FastAPI + SQLite (paused, not used by the app) | `backend/` |

**Data contract (Supabase row):** `station_id, station_name, model_version, issued_at, based_on,
observed_level_m, observed_stage, peak_level_m, peak_time, peak_stage, forecast[{time, level_m, stage}×12],
recent[{time, level_m}], thresholds, test_rmse_m`. Built by `predict.to_row()`; parsed by
`lib/models/prediction.dart`. Times are stored with zones; the app shows Malaysian time (`myt()`).

**Model I/O:** inputs are the past 48 h of level, level change, catchment rain (mean of 4 gauges), 24 h / 72 h
rain sums, tide and hour of day, plus the forecast tide for t+1…t+12. The output is the level change for t+1…t+12.

---

## 3. Recent changes (commit history)

| Commit | Summary |
|---|---|
| `2c7e6b5` | Quality audit: crash-safe forecast peak, Malaysian time everywhere, removed background-location permission, shared `NoteBox` / `fmtTime` / `LevelStyle.outline`, dead code and unused dependencies removed. **Not pushed.** |
| `a858f19` | CLAUDE.md: conventions, status, next steps |
| `cdbb8b7` | Live fetch reduced to 5 JPS + 1 Open-Meteo request; Supabase URL accepted with or without `/rest/v1` |
| `7eb47d6` | LSTM training + hourly prediction + Supabase publishing; app forecast card; 12 UI review fixes |
| `daf1d8c` | Data pipeline with QC; 2021–2024 hourly table |
| `5f03601` | Expo app and its UI mockup deleted; README rewritten for Flutter |
| `316e676` | Flutter prototype, MET weather card, app icon |
| `6c1494c` | Baseline: original Expo app + FastAPI backend |

**Deleted:** `mobile/` (Expo / React Native app), `preview_ui.html`, the backend's Expo push code, the `AlertArea` Pydantic model.
**Local-only (git-ignored) state that matters:** `model/.env`, `mobile_flutter/env.json`, `model/output/`,
`pipeline/data/raw/` (~397 MB) and `pipeline/data/csv/` (~119 MB), `backend/floodsense.db`, `demo-video/`.

---

## 4. Technical decisions

| Decision | Rejected alternative | Reason |
|---|---|---|
| Flutter app | Keep Expo / React Native | Flutter is in the project methodology; Expo push cannot reach a Flutter app |
| `flutter_map` + OpenStreetMap | Google Maps | No API key or billing; the user may revisit |
| Supabase for delivering predictions | FastAPI on the laptop over Wi-Fi; local-only | Works from anywhere (mobile data); matches the plan in CLAUDE.md |
| Model runs only on the laptop; only numbers are published | Cloud inference | User requirement |
| Bukit Tumbuh as the forecast station | Drawbridge (the app's original station) | ~80% coverage vs 62% missing; on-site rain gauge; known thresholds |
| PyTorch (CPU) | TensorFlow | TensorFlow does not support Python 3.14; the dataset is small enough for CPU |
| Forecast tide as a known future input | Past-only inputs | Bukit Tumbuh is tide-dominated (r = 0.90 with sea level) |
| No ERA5 inputs | Using ERA5 rain / soil | Not available live; forecast-model rain is biased against it |
| Train on Dec 2022 onward | Reconstruct older tide with `utide` | Simpler; tide data only exists from Dec 2022 |
| Tide-aware baseline added | Persistence only | Persistence is unfairly weak at a tidal station |
| Loss weights alert ×10, warning ×40 | ×5 / ×5 | Better peak RMSE and warning detection (chosen after seeing test results, so the scores are slightly optimistic) |
| Rain QC: ≥ 3 readings per hour | ≥ 10 of 12 | Some loggers report every 15 min; skipped rain carries into the next reading |
| Alerts on device (local notifications) | FCM push now | Prototype first; FCM topics planned |
| Removed `permission_handler` | Keep it | Its Android plugin would not build with this Flutter version; the foreground service makes "always" location unnecessary |
| Release builds and 4 GB RAM on the emulator | Debug builds, 2 GB | The 2 GB emulator's low-memory killer kept closing the app |
| Demo video outside git, linked from YouTube | Commit the videos | `presenter.MP4` is 109 MB, over GitHub's per-file limit |
| Hourly forecast | Every 3 h | Matches the model's hourly steps; about 120 JPS requests per day |

---

## 5. Current issues, limitations and technical debt

**Model**
- **Weak at Warning peaks:** in the test period it caught only 12% (6 h) and 23% (12 h) of Warning hours, and it under-predicted the 1 Dec 2024 peak (2.2 m observed vs ~2.0 m forecast). Too few Warning events in 2022–2024 to learn from.
- The test metrics are slightly optimistic: the loss weights were chosen after seeing them.
- The tide is modelled data (Open-Meteo), not measured. The series averages ~1.04 m, not ~0, so its **datum is unverified**.

**Data**
- Coverage gaps: 2022 is poor at most gauges; `26666` has no data before Dec 2023.
- Pulau Bahagia's −1.88 m readings: real drawdown or a fault? Unverified.
- Some live rain gauges return very few rows (e.g. TOKADIS ~35 rows for 7 days); catchment rain averages whichever gauges report.
- The JPS endpoints are undocumented and could change without notice.

**App**
- Bukit Tumbuh's coordinates are approximate, so its alert zone may be off.
- Bukit Tumbuh's thresholds are defined twice (Python `features.THRESHOLDS`, Dart `stations_data.dart`); each Supabase row also carries them, but the app ignores them.
- Location tracking stops when the app is swiped away or the phone reboots.
- Weather "Updated" times cached before commit `2c7e6b5` may show in the phone's own zone until the next refresh (cosmetic).
- OpenStreetMap's public tiles are acceptable for a demo only.

**Operations**
- The forecast only runs while the laptop is on and the user is logged in. Free Supabase projects pause after about a week without activity.
- Release builds are signed with the debug key.

**Backend (paused)**
- No authentication: `GET /users/` exposes emails, home addresses, locations and push tokens. CORS allows any origin with credentials. **Do not deploy as-is.**
- Mock Klang Valley stations, unrelated to the app; push delivery returns 501.

---

## 6. Testing

| Test | Result | Last run |
|---|---|---|
| `flutter analyze` | No issues | 2026-12-03 |
| `flutter test` (31 tests: thresholds, alert rules, MET translation, prediction parsing / time zone, demo Normal) | 31 / 31 pass | 2026-12-03 |
| LSTM output unchanged by the audit (same frozen input) | 12 values + stages identical | 2026-12-03 |
| Training windows unchanged (11,068, fingerprint `cdd590b3adef0514`) | Identical | 2026-12-03 |
| Hourly table rebuilt from cache vs committed CSV | Byte-identical | 2026-12-03 |
| Backend smoke test (FastAPI TestClient, temporary DB) | 9 / 9 pass | 2026-12-03 |
| Supabase publish → anon read → anon write | published / 200 / 401 | 2026-12-03 |
| Hourly scheduled run | Result 0, `supabase: published` at 02:10 | 2026-12-03 |
| Emulator walk-through (Home, Stations, Map, Settings, Demo, flood scenario with served test data, restart without repeat alert) | Passed | 2026-12-02/03 |

**Not yet verified**
- On a **real phone**: notifications, background tracking over hours, battery use.
- Behaviour when the app is swiped away or after a reboot.
- Supabase's new-style API keys (`sb_publishable_` / `sb_secret_`); only the legacy JWT keys were tested.
- Large text size (×1.4) on every screen after the UI changes.
- Long-run reliability of the scheduled task (sleep, reboot, network loss).
- The backend has no test suite of its own.

---

## 7. Git status (at handover)

- Branch: `main`, tracking `origin/main` (https://github.com/ajimzz-gws/FloodSense).
- **1 local commit not pushed:** `2c7e6b5`.
- No stashes. The only uncommitted changes are this handover file and the related `CLAUDE.md` edit.
- Nothing was discarded or reset during the handover.

---

## 8. Next steps (priority order)

1. **Push** `2c7e6b5` and the handover commit, after the user approves.
2. **Verify Bukit Tumbuh's coordinates** against the JPS station list, then update `stations_data.dart` (the alert zone depends on it).
3. **Test on a real Android phone:** alerts and notifications, background tracking for several hours, battery.
4. **Collect 2025 data and re-evaluate:** `history --start 2025-01 --end 2025-12` and `weather` for 2025 (mind the per-year Open-Meteo cache), `build`, re-test the current model on the 2025/26 season, then retrain if warranted. Report Warning-level skill honestly.
5. **Check the tide datum** (Open-Meteo `sea_level_height_msl` averaging ~1.04 m).
6. **Forecast-based early warning in the app** (e.g. notify when the forecast reaches Warning), clearly labelled as a forecast.
7. **Report work:** related-work comparison with JPS MyPublicInfoBanjir (verify its current features first); fill in the README YouTube link.
8. **Distribution readiness:** a real signing key, and a production tile provider if the app is shared widely.
9. **Backend decision:** add authentication or retire it; FCM topic-per-zone push if server-side alerts are needed.
10. **Tests:** a widget test for the forecast card (empty and inconsistent forecasts); consider CI for `flutter analyze` / `flutter test`.

---

## What remains uncertain
- Exact Bukit Tumbuh station coordinates.
- The Open-Meteo tide datum, and whether modelled tide is good enough near the estuary mouth.
- Whether the JPS endpoints and their data formats stay stable.
- How the model performs on unseen seasons (2025/26).
- MyPublicInfoBanjir's current feature set (described from general knowledge, not checked).
- Whether desktop-app sessions can be resumed from the VS Code extension.
