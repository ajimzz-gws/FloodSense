# FloodSense: development handover

**State as of 2026-12-03, ~04:00 (Malaysia time).** This file is a snapshot of where the project stands,
so the next session can pick up without the conversation history. Durable rules and architecture
facts live in [`CLAUDE.md`](CLAUDE.md); read that first. Update this file at the end of each
working session.

---

## 1. Project status

### Completed
| Area | What works |
|---|---|
| **Flutter app** (Android) | Home, Stations, Map, Settings, Demo controls, full-screen alert screen; English / Bahasa Melayu; three text sizes; app icon, splash and notification icon from the logo |
| **Live river stations** | Bukit Tumbuh (`_TKTG0002`): live reading + 12 h LSTM forecast card (chart, plain-language summary, 3/6/12 h tiles, typical error). Drawbridge (`_TKTG0097`, JPS no. 0670341WL): live reading only. Both read from Supabase with the anon key, cached for offline use; the app uses whichever is newer, the 5-min reading or the forecast's hourly level |
| **Demo mode** | Settings switch, off at every app start. Only while on: sample stations, manual levels, "Play rising flood", "Test alert outside the app" (Danger after a 10 s countdown), purple "DEMO MODE" bar on every tab, alerts tagged [DEMO]. Turning it off resets all levels to real data |
| **Alerts (on device)** | Local notification + full-screen alert, once per rise in stage, for users inside a station's 5 km zone (or "my station" if enabled); memory persisted across restarts. Notification title "STAGE: Place" (fits the banner), advice first, coloured stage icon; Danger repeats its sound until tapped or acknowledged in the app |
| **Location** | Continuous tracking via a geolocator foreground service (permanent notification) |
| **Weather** | Live 7-day MET Malaysia forecast (api.data.gov.my, no key), Malay→English translation, heavy-rain note, offline cache |
| **Data pipeline** | `pipeline/floodsense_collect.py`: JPS gauges + Open-Meteo ERA5 + marine → QC → hourly table; 2021–2024 downloaded and built (`pipeline/data/floodsense_hourly.csv`, committed) |
| **LSTM** | PyTorch model trained (`model/artifacts/`, version `lstm-bt-20261202-1024`), report + plot generated |
| **Live forecasting** | `model/predict.py` runs hourly on the laptop via Windows Task Scheduler: upserts the latest reading of Bukit Tumbuh and Drawbridge to `station_readings`, then publishes one forecast row to `predictions` |
| **Supabase** | Project created by the user; `predictions` table + RLS (anon read-only) applied; publish and anon read verified. `station_readings` created by the user on 2026-12-04; hourly runs log `supabase readings: published` |
| **Docs** | README (root, model, app, backend), CLAUDE.md, this file |

### Partially implemented
- **Web evaluation build (2026-12-08, branch `web-evaluation`, not pushed):** Flutter Web target, GitHub Pages workflow (`.github/workflows/deploy.yml`), web-only guards (no system notifications, no "open phone settings", phone-width column on desktop). Release web build tested in a local browser at `/FloodSense/`: live Supabase forecast and readings, MET weather, OSM map, Demo mode and the in-app Danger alert work, no console errors. Not yet tested on a real phone browser or on GitHub Pages. Needs the two repository secrets and Pages enabled; see `mobile_flutter/WEB_DEPLOYMENT.md`.
- **Sample stations:** Besut, Dungun and Kemaman are made up and appear only in Demo mode.
- **UI review:** several decisions are still open (see §9).
- **Bukit Tumbuh location** in the app (5.31, 103.10) is **approximate**, and the 5 km alert zone depends on it.
- **Warning-level forecasting:** the model is accurate overall but rarely predicts Warning peaks (see §5).
- **Background tracking:** works while the app is open or in the background; stops if the app is swiped away or the phone restarts.
- **Backend (`backend/`):** paused. It runs and its smoke test passes, but it is an Expo-era prototype with mock Klang Valley stations, no authentication, and push delivery stubbed out.

### Not started
- Server-side push (Firebase Cloud Messaging topic per alert zone).
- Notifications triggered by the **forecast** (only the observed level triggers alerts today).
- Live data for stations other than Bukit Tumbuh and Drawbridge.
- Testing on a real Android phone; any iOS build.
- Re-evaluation / retraining on 2025/26 monsoon data.
- Automated widget or integration tests; CI.
- Release signing (release builds use the debug key).

---

## 2. Architecture

```
JPS PublicInfoBanjir ─┐                       ┌─────────────── laptop (Windows) ───────────────┐
(6 JPS req/h, polite) ├──► pipeline/floodsense_collect.py ──► model/predict.py (LSTM, CPU) ────┼──► Supabase `predictions` (1 row/run)
Open-Meteo marine ────┘     (fetch, cache, QC, hourly)         hourly via Task Scheduler       │  + `station_readings` (1 row/station, upsert)
                                                                                               └──────────────┬─────────
                                                                                                              │ anon key (read-only)
api.data.gov.my (MET) ─────────────────────────────────────────────────────────────────► Flutter app ◄────────┘
OpenStreetMap tiles ───────────────────────────────────────────────────────────────────►  (Android)
```

| Layer | Tech | Key files |
|---|---|---|
| **App** | Flutter 3.41.6 / Dart 3.11, `provider` (one `AppState` ChangeNotifier), `flutter_map` + OSM, `geolocator`, `flutter_local_notifications`, `shared_preferences`, `http` | `lib/state/app_state.dart`, `lib/screens/*`, `lib/widgets/*`, `lib/services/*`, `lib/data/stations_data.dart`, `lib/l10n/strings.dart`, `lib/config.dart` |
| **App config** | Build-time `--dart-define-from-file=env.json` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`; optional `FORECAST_URL` / `READINGS_URL` for local testing) | `mobile_flutter/env.example.json` |
| **Pipeline** | Python 3.14, `requests`, `pandas` | `pipeline/floodsense_collect.py` |
| **Model** | PyTorch 2.15 (CPU), numpy, pandas, matplotlib | `model/features.py` (shared train/live features), `model/net.py`, `model/train.py`, `model/predict.py` |
| **Scheduling** | Windows Task Scheduler task "FloodSense hourly forecast", at :10 past each hour, only while logged in | `model/run_hourly.ps1`, `model/register_task.ps1` |
| **Database** | Supabase Postgres, tables `public.predictions` and `public.station_readings`, RLS: anon/authenticated SELECT only; the laptop writes with service_role | `supabase/schema.sql` |
| **Backend** | FastAPI + SQLite (paused, not used by the app) | `backend/` |

**Data contract (`predictions` row):** `station_id, station_name, model_version, issued_at, based_on,
observed_level_m, observed_stage, peak_level_m, peak_time, peak_stage, forecast[{time, level_m, stage}×12],
recent[{time, level_m}], thresholds, test_rmse_m`. Built by `predict.to_row()`; parsed by
`lib/models/prediction.dart`.

**Data contract (`station_readings` row, primary key `station_id`):** `station_id, station_name,
observed_at, level_m, stage, thresholds (the station's own JPS thresholds, from the response's info),
recent[{time, level_m}] (hourly, 24 h), updated_at`. Built by `predict.latest_reading()`; parsed by
`Reading` in `lib/models/prediction.dart`. Times are stored with zones; the app shows Malaysian time (`myt()`).

**Model I/O:** inputs are the past 48 h of level, level change, catchment rain (mean of 4 gauges), 24 h / 72 h
rain sums, tide and hour of day, plus the forecast tide for t+1…t+12. The output is the level change for t+1…t+12.

---

## 3. Recent changes (commit history)

| Commit | Summary |
|---|---|
| `5e4196b` | Drawbridge live via `station_readings`; sample stations Demo-only behind a Settings switch with a DEMO bar; notification title/icon/insistent Danger sound; "Test alert outside the app". Drawbridge's app id changed from `0670341WL` to `_TKTG0097`. **Not pushed.** |
| `5c07263` | Development handover added; CLAUDE.md trimmed to durable rules |
| `2c7e6b5` | Quality audit: crash-safe forecast peak, Malaysian time everywhere, removed background-location permission, shared `NoteBox` / `fmtTime` / `LevelStyle.outline`, dead code and unused dependencies removed |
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
| Hourly forecast | Every 3 h | Matches the model's hourly steps; about 145 JPS requests per day (6 per run) |
| Sample stations only in Demo mode, not saved across restarts | Always visible with a "Sample data" tag | Fake stations beside real ones in a flood app hurt trust; every start is real data only |
| Drawbridge live via the laptop + `station_readings` (upsert, latest only) | Phones fetch JPS directly; reuse `predictions` with an empty forecast | Keeps JPS traffic to one polite client; a separate table keeps forecast rows meaningful |
| Notification title "STAGE: Place" with a coloured large icon | Full station name in the title; colourised notification | The banner shows only ~18 title characters; Android ignores colour on ordinary notifications |
| Danger repeats its sound (FLAG_INSISTENT) | Full-screen intent | Full-screen intents are restricted to alarm/calling apps on newer Android |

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
- Live stations show a placeholder level until their first live reading arrives (alerts are not judged on it, but it is displayed). Drawbridge's placeholder is −0.30 m from 24/11.
- Even the short notification title is cut on a narrow banner ("DANGER: Bukit Tum…"); the full text shows when expanded.
- Demo mode is not saved, so after an app restart during a presentation it has to be switched on again.
- Thresholds are defined twice (Python: `features.THRESHOLDS` and the JPS `info` per reading; Dart: `stations_data.dart`); Supabase rows carry them, but the app ignores them.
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
| `flutter test` (33 tests: thresholds, alert rules, MET translation, prediction and reading parsing / time zone, demo Normal, live/sample station flags) | 33 / 33 pass | 2026-12-03 |
| `predict.py --no-publish` with Drawbridge (6 JPS requests) | Bukit Tumbuh 1.19 m (02:45), Drawbridge 1.17 m (03:00), JPS thresholds read correctly | 2026-12-03 |
| Emulator, app reading `station_readings` from a local server (`READINGS_URL`) | Real mode shows the 2 live stations; Demo on shows the DEMO bar + samples; Turn off restores real data | 2026-12-03 |
| Emulator, background notifications (auto-play and "Test alert outside the app") | Banners at Alert/Warning/Danger with the app in the background; coloured icon; `INSISTENT` flag on Danger; "I understand" cancels it | 2026-12-03 |
| LSTM output unchanged by the audit (same frozen input) | 12 values + stages identical | 2026-12-03 |
| Training windows unchanged (11,068, fingerprint `cdd590b3adef0514`) | Identical | 2026-12-03 |
| Hourly table rebuilt from cache vs committed CSV | Byte-identical | 2026-12-03 |
| Backend smoke test (FastAPI TestClient, temporary DB) | 9 / 9 pass | 2026-12-03 |
| Supabase publish → anon read → anon write | published / 200 / 401 | 2026-12-03 |
| Hourly scheduled run | Result 0, `supabase: published` at 02:10 | 2026-12-03 |
| Emulator walk-through (Home, Stations, Map, Settings, Demo, flood scenario with served test data, restart without repeat alert) | Passed | 2026-12-02/03 |
| UI refinement (uncommitted): release build on `Medium_Phone`, real Supabase data, English + Malay, Normal size and Extra large × phone font 1.3 (2× cap), Demo → Danger alert screen, About page, TalkBack node per row | No overflow or clipping seen; fixed Stations level layout at XL and merged TalkBack nodes in sections | 2026-12-03 |

**Not yet verified**
- On a **real phone**: notifications, background tracking over hours, battery use.
- Behaviour when the app is swiped away or after a reboot.
- Drawbridge in the app against the real `station_readings` table (the laptop side publishes; the app was only checked against a local test server).
- The repeating Danger sound and vibration on a real phone (the emulator does not vibrate).
- Supabase's new-style API keys (`sb_publishable_` / `sb_secret_`); only the legacy JWT keys were tested.
- The **no-reading** state (live station before its first reading) and the **stale-reading** warning (> 3 h) were not seen on screen; the live data was fresh.
- Map screen and the Demo screen at Extra large text.
- Long-run reliability of the scheduled task (sleep, reboot, network loss).
- The backend has no test suite of its own.

---

## 7. Git status (at handover)

- Branch: `main`, tracking `origin/main` (https://github.com/ajimzz-gws/FloodSense).
- Everything up to `707c69a` is committed and pushed (2026-12-04).
- Uncommitted: README updates (root and app) and this handover update.
- Nothing was discarded or reset.

---

## 8. Next steps (priority order)

0. **Web evaluation:** add the `SUPABASE_URL` / `SUPABASE_ANON_KEY` repository secrets, set Pages source to GitHub Actions, push `web-evaluation`, then test the live URL on Android Chrome and iPhone Safari (location prompt, layout, alert) before sending it to SUS respondents.
1. **Check Drawbridge live in the app** (the `station_readings` table now exists and publishes).
2. **Commit and push** the README and handover updates, after the user approves.
3. **Decide the open UI items** (§9); decide the two open items there, and the Home layout proposal (§9, after the user's second opinion).
4. **Verify Bukit Tumbuh's coordinates** against the JPS station list, then update `stations_data.dart` (the alert zone depends on it).
5. **Test on a real Android phone:** alerts and notifications (including the repeating Danger sound), background tracking for several hours, battery.
6. **Collect 2025 data and re-evaluate:** `history --start 2025-01 --end 2025-12` and `weather` for 2025 (mind the per-year Open-Meteo cache), `build`, re-test the current model on the 2025/26 season, then retrain if warranted. Report Warning-level skill honestly.
7. **Check the tide datum** (Open-Meteo `sea_level_height_msl` averaging ~1.04 m).
8. **Forecast-based early warning in the app** (e.g. notify when the forecast reaches Warning), clearly labelled as a forecast.
9. **Report work:** related-work comparison with JPS MyPublicInfoBanjir (verify its current features first).
10. **Distribution readiness:** a real signing key, and a production tile provider if the app is shared widely.
11. **Backend decision:** add authentication or retire it; FCM topic-per-zone push if server-side alerts are needed.
12. **Tests:** a widget test for the forecast card (empty and inconsistent forecasts); consider CI for `flutter analyze` / `flutter test`.

---

## 9. UI refinement (2026-12-03, committed as `f5797ca` and `707c69a`)

Design system in `lib/theme/app_theme.dart`: `JpsStage` holds the official JPS stage colours
(Bahaya `#C00F0C`, Amaran `#DE6408`, Waspada `#F4E119`, Normal `#28C6E4`), used only for stages,
never as text colour; dark text on all but Bahaya (white fails contrast on the other three).
Brand navy `#102C40` / teal `#248B78` (`tealText` `#1D7464` for small text), neutrals, `Space`
(4/8/12/16/24), `Radii` (4/8/12), weights 400-600 (700 for the reading). Shared widgets in
`level_widgets.dart`: `Section`, `SectionHeader`, `SourceLine`, `StageSwatch`, `LevelChip`, `NoteBox(strong:)`.
Notification icons `ic_level_*.png` recoloured to the JPS values.

Done from the open list: (4) place name first, official JPS name small on Home levels section and
map sheet; (1) per-section source lines, bottom footers removed, Settings > About & data sources
with credits + disclaimer + version (`AppConfig.appVersion`, keep in step with pubspec);
(2) Settings grouped Display / Alerts / About, whole-row toggles, one-line hints + Learn more,
tracking explanation in full; (3) no fixed widths in weather rows, forecast and station rows stack
at large text (`AppTheme.largeText`); (5) forecast caveat line, 6 h trend line, stale-reading
warning (> 3 h). Also: a live station without its first reading now shows "No live reading yet"
instead of its placeholder level and time (`Station.hasReading`).

**Screenshot audit pass (2026-12-03, in `707c69a`):** JPS soft tints as tokens (status card body,
current threshold row); forecast now opens with an observed-vs-predicted-in-6 h comparison, the
chart shades the predicted area and draws a typical-error band from the model's test RMSE (6 h value
for hours 1-6, 12 h for 7-12; the average error, not a guaranteed range); Demo mode notes that the
forecast still uses real data; Stations marks "My station" with a pin (the Normal icon is already a
check); map pins carry station names when zoomed in (>= 10) and draw the most severe stage on top;
alert-screen button uses the screen's foreground colour. Before/after pairs:
`demo-video/ui-comparison/` (local, git-ignored).

**Still open (user's call):** default language (Bahasa Melayu or follow the phone);
a one-tap Call 999 / nearest PPS on the Danger screen.

### Proposal: a less crowded Home (undecided; the user wants a second opinion first)

The user finds Home too crowded. Today it stacks: station header, status card, area line,
forecast card (summary, chart, 3/6/12 h tiles, typical error), weather card (today in detail +
3-7 days), river levels (gauge + folded threshold table). Do not implement until the user decides.

Proposal discussed:
- **Home answers only "am I safe, and what do I do?"**: station header; the status card with the
  area line merged into it; then two one-line previews, each tappable: *Forecast (prediction):
  stays Normal for 12 h* with a small sparkline, and *Weather today: ..., heavy rain tomorrow*;
  then a large "See full details" button.
- **New station detail page** (one level deep, big back button): full forecast chart + tiles +
  caveat, 7-day weather, gauge + thresholds, official JPS name. Reached from the Home previews,
  a Stations list tap and a Map pin tap, with a "Set as my station" button (today a tap in the
  list or on the map silently changes "my station").
- **Previews escalate:** a forecast reaching Waspada or higher, or a MET heavy-rain flag, turns the
  line into a highlighted note with the stage colour, icon and word.
- Rejected: deleting the forecast from Home (it is the FYP's core, needed for the viva); a fifth
  bottom tab (splits one station across places; 4 tabs is enough for older users); collapsing
  cards on Home (folded content gets missed).
- If adopted, update the Home-order rule in `CLAUDE.md` (App conventions).

Open questions for the user: (1) station detail page, or another split? (2) weather on Home as a
one-line preview, or only on the detail page? (3) commit the §9 UI refinement before building this?

---

## What remains uncertain
- Exact Bukit Tumbuh station coordinates.
- The Open-Meteo tide datum, and whether modelled tide is good enough near the estuary mouth.
- Whether the JPS endpoints and their data formats stay stable.
- How the model performs on unseen seasons (2025/26).
- MyPublicInfoBanjir's current feature set (described from general knowledge, not checked).
- Whether desktop-app sessions can be resumed from the VS Code extension.
