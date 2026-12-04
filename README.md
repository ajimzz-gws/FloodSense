# FloodSense 🌊

> **A flood early-warning app for river communities in Kuala Terengganu, Malaysia.**
> A **Flutter** (Android) app shows live river levels from JPS and a **12-hour LSTM forecast** that
> runs on the developer's laptop and is delivered through **Supabase**.

## 🎬 Demo Video

<!-- Replace VIDEO_ID with the YouTube video ID (the part after "v=" in the URL). -->
[![FloodSense demo video](https://img.youtube.com/vi/VIDEO_ID/maxresdefault.jpg)](https://www.youtube.com/watch?v=VIDEO_ID)

▶️ **[Watch the demo on YouTube](https://www.youtube.com/watch?v=VIDEO_ID)** *(link coming soon)*

---

## Table of Contents
1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Features](#features)
4. [Project Status](#project-status)
5. [Repository Structure](#repository-structure)
6. [Getting Started](#getting-started)
7. [Demo Walkthrough](#demo-walkthrough)
8. [Data Sources](#data-sources)
9. [How Alerts Work](#how-alerts-work)
10. [Accessibility](#accessibility)
11. [Data Pipeline](#data-pipeline)
12. [LSTM Forecast](#lstm-forecast-runs-on-the-laptop)
13. [Deployment and the Laptop](#deployment-and-the-laptop)
14. [Security](#security)
15. [Testing](#testing)
16. [Backend (paused)](#backend-paused)
17. [Development History](#development-history)
18. [Roadmap](#roadmap)

---

## Overview

FloodSense watches river water levels and warns people **in the affected area** when a river
rises toward flood levels. It uses the four-stage scale and the **official stage colours of JPS /
InfoBanjir**:

| Stage | Malay | Colour | Meaning for the user |
|---|---|---|---|
| Normal | Normal | Cyan `#28C6E4` | No action needed |
| Alert | Waspada | Yellow `#F4E119` | Water is rising: stay alert |
| Warning | Amaran | Orange `#DE6408` | Get ready to leave |
| Danger | Bahaya | Red `#C00F0C` | Leave now, go to the nearest relief centre (PPS) |

Every stage is always shown as **colour + icon + word**, never by colour alone.

---

## Architecture

```
                         ┌──────────── forecasting laptop (Windows) ────────────┐
JPS PublicInfoBanjir ──► │ pipeline/floodsense_collect.py   fetch, cache, QC    │
(6 requests per hour)    │ model/predict.py                 LSTM on CPU         │ ──► Supabase (Postgres)
Open-Meteo marine ─────► │ Task Scheduler, every hour at :10                    │      • station_readings
(tide forecast)          └──────────────────────────────────────────────────────┘      • predictions
                                                                                            │ anon key
MET Malaysia (api.data.gov.my) ────────────────────────────────────────────────► Flutter app ◄┘ (read-only)
OpenStreetMap tiles ───────────────────────────────────────────────────────────►  (Android)
```

| Layer | Technology |
|---|---|
| **App** | Flutter 3.41 / Dart 3.11, `provider`, `flutter_map` + OpenStreetMap, `geolocator` (foreground service), `flutter_local_notifications`, `shared_preferences`, `http` |
| **Model** | Python 3.14, PyTorch 2.15 (CPU), numpy, pandas, matplotlib |
| **Pipeline** | Python, `requests`, `pandas` |
| **Storage / API** | Supabase: Postgres + auto-generated REST API, row level security |
| **Scheduling** | Windows Task Scheduler |
| **Backend** | FastAPI + SQLite (paused, not used by the app) |

The **model never leaves the laptop**: only the predicted numbers are published. The app reads them
with Supabase's public **anon** key, which can only read.

---

## Features

| Screen | What it does |
|---|---|
| **Home** | The place name first (e.g. **Bukit Tumbuh**, river underneath). A status card in the stage colour with the level, *when* and *where* it was read (JPS), and what to do. A warning if the reading is over 3 h old. Whether you are inside the station's 5 km alert zone. The **LSTM forecast**, always labelled as a prediction: observed level next to the 6 h prediction and trend, a chart with the predicted period shaded and a typical-error band, 3/6/12 h values, and a caveat that it may miss sudden rises. The **MET Malaysia weather** forecast. River levels with a gauge and the threshold table. Pull down to refresh |
| **Stations** | One list of stations with their current level and stage; "My station" is marked with a pin. Tap one to make it your station |
| **Map** | OpenStreetMap with stage-coloured pins (the most severe drawn on top), station names when zoomed in, 5 km alert zones, your location and a station sheet |
| **Settings** | Grouped into **Display** (English / Bahasa Melayu, three text sizes), **Alerts** (location tracking, "always alert me about my station") and **About** (data sources, disclaimer, version). Whole rows are tappable; short hints with "Learn more" |
| **Demo mode** | A switch in Settings, off at every start. While on: sample stations appear, a purple **DEMO MODE · not real data** bar shows on every tab, and the Demo controls let you set any level, play a rising flood, pretend to be at a station, or send a **test alert outside the app** |
| **Alerts** | A full-screen alert in the stage colour, plus a phone notification with a coloured stage icon. Danger keeps sounding until it is acknowledged |

---

## Project Status

This is a **prototype** for a university final-year project.

| Part | Status |
|---|---|
| River levels | **Live** for Bukit Tumbuh (`_TKTG0002`) and Drawbridge (`_TKTG0097`), published hourly by the laptop via Supabase. Three sample stations exist only in Demo mode |
| River forecast | **LSTM, 12 h ahead** for Bukit Tumbuh, updated hourly |
| Weather forecast | **Live** from MET Malaysia, with an offline fallback |
| Alerts | Decided **on the phone** (local notifications); server push is planned |
| Location tracking | Continuous, as an Android foreground service |
| Backend | Paused; the app does not call it |
| Platforms | Android (tested on the Android emulator; a real-phone test is still to do) |

The detailed state, known issues and next steps are in
[`DEVELOPMENT_HANDOVER.md`](DEVELOPMENT_HANDOVER.md).

---

## Repository Structure

```
FloodSense/
├── README.md                    ← this file
├── CLAUDE.md                    ← durable project rules: data sources, data traps, QC, conventions
├── DEVELOPMENT_HANDOVER.md      ← current state, decisions, issues, next steps
├── mobile_flutter/              ← Flutter app
│   ├── lib/
│   │   ├── main.dart            # entry, bottom navigation, DEMO bar, alert pop-up
│   │   ├── config.dart          # build-time config (Supabase URL + anon key)
│   │   ├── data/                # station list and thresholds
│   │   ├── models/              # station, flood level, prediction + reading, weather
│   │   ├── services/            # alert rules, location, notifications, Supabase, MET weather
│   │   ├── state/               # app state (Provider)
│   │   ├── screens/             # Home, Stations, Map, Settings, About, Demo, Alert
│   │   ├── widgets/             # forecast card, weather card, shared level widgets
│   │   ├── l10n/                # English and Bahasa Melayu text
│   │   └── theme/               # JPS stage colours, design tokens, text sizes
│   ├── android/…/res/drawable-nodpi/   # coloured stage icons for notifications
│   ├── test/                    # unit tests
│   └── README.md                # app notes
├── pipeline/                    ← data collection and cleaning
│   ├── floodsense_collect.py    # JPS gauges + Open-Meteo → hourly model table
│   └── data/floodsense_hourly.csv   # merged 2021–2024 table (raw cache is git-ignored)
├── model/                       ← LSTM training and the hourly live forecast (laptop only)
│   ├── train.py, predict.py, features.py, net.py
│   ├── artifacts/               # trained model, config, report, test plot
│   └── README.md
├── supabase/schema.sql          ← `predictions` + `station_readings` tables and read-only policies
└── backend/                     ← FastAPI backend (paused)
```

---

## Getting Started

### Prerequisites
- **Flutter 3.41+** (Dart 3.11+): check with `flutter doctor`
- **Android Studio** with an Android emulator, or an Android phone with USB debugging
- For the forecast side: **Python 3.14** and a **Supabase** project (see [`model/README.md`](model/README.md))

### Run the app

```bash
cd mobile_flutter
flutter pub get
flutter emulators --launch Medium_Phone   # or plug in a phone
cp env.example.json env.json            # then paste your Supabase URL + anon key
flutter run --release --dart-define-from-file=env.json
```

Without `env.json` the app still runs: weather, map and Demo mode work, and the live stations say
"No live reading yet".

> **Tip:** use `--release` on the emulator, and give the emulator 4 GB of RAM. Debug builds use
> about twice the memory, and Android may close the app.

### Build an APK to share

```bash
cd mobile_flutter
flutter build apk --release --dart-define-from-file=env.json
# → build/app/outputs/flutter-apk/app-release.apk
```

On first launch the app asks for **location** and **notification** permission. Both are needed
for area alerts.

### Run the forecast side (laptop)

```bash
cd model
pip install -r requirements.txt --extra-index-url https://download.pytorch.org/whl/cpu
python predict.py            # fetch, predict, publish once
```

Then register the hourly task with `register_task.ps1`. Full steps, including the one-time
Supabase setup (run `supabase/schema.sql` in the SQL Editor), are in [`model/README.md`](model/README.md).

---

## Demo Walkthrough

1. **Home** shows your station (Bukit Tumbuh by default): its live reading and the 12 h forecast.
2. **Settings → Demo mode** (switch). A purple *DEMO MODE · not real data* bar appears on every tab,
   and the sample stations appear. Tap **Demo controls**.
3. Tap **Alert**, **Warning** or **Danger**, or press **Play rising flood** to raise the water step by step.
   Each time the river moves *up* a stage, a **full-screen alert** and a **notification** appear.
4. Not near the station? Turn on **Pretend I am at this station**. On the emulator you can also set
   the GPS: `adb emu geo fix 103.1000 5.3100` (at Bukit Tumbuh).
5. **Test alert outside the app:** tap it, then leave the app or lock the phone. After 10 seconds the
   station goes to Danger and the real notification arrives, as it would for a real flood.
6. Turn Demo mode off (or tap **Turn off** on the bar): every level goes back to real data.

---

## Data Sources

### River levels: JPS PublicInfoBanjir
Water level readings from [publicinfobanjir.water.gov.my](https://publicinfobanjir.water.gov.my),
fetched hourly by the laptop and published to Supabase. Thresholds are JPS's own, read from the
same responses:

| JPS ID | Station | Normal | Alert | Warning | Danger |
|---|---|---|---|---|---|
| `_TKTG0002` | Bukit Tumbuh (F1) | 0.50 m | 1.60 m | 2.00 m | 2.50 m |
| `_TKTG0097` | Sg. Terengganu di Drawbridge (F1), station no. 0670341WL | 0.30 m | 1.40 m | 1.60 m | 1.80 m |

Besut, Dungun and Kemaman are **sample stations** with made-up readings, shown only in Demo mode.
Station data lives in `mobile_flutter/lib/data/stations_data.dart`.

### Tide: Open-Meteo Marine
Sea level at an offshore point near the river mouth, used by the LSTM (past values and the forecast
for the next 12 h). Open-Meteo's free tier is for non-commercial use only.

### Weather: MET Malaysia
7-day general forecast from MET Malaysia on the government open data API
([`api.data.gov.my/weather/forecast`](https://developer.data.gov.my/realtime-api/weather)); it needs no API key.
Each station uses its district forecast (e.g. `Ds048` = Kuala Terengganu). MET publishes the text
in Malay; the app translates it for English users and keeps the last forecast for offline use.
The phone fetches this directly; it does not go through the laptop.

---

## How Alerts Work

**Who is alerted:** everyone **within 5 km** of a station (its alert zone), plus anyone who picked it
as "my station" (optional setting, e.g. for a family member's area).

**When:** once each time the river moves **up** a stage (Normal → Alert → Warning → Danger).
There are no repeats while the level stays the same, including after an app restart. When the water
falls, the app forgets the higher stage, so a second rise alerts again. Someone who walks into a zone
that is already at Warning is alerted straight away. A live station is not judged until its first
real reading arrives.

**What the notification looks like:** the title is just the stage and the place
(*"DANGER: Bukit Tumbuh"*), because a phone banner shows only about 18 characters. The advice comes
first in the text. A coloured stage icon shows the stage at a glance. **Danger repeats its sound**
until the user taps it or presses *I understand* in the app. Alerts from Demo mode are tagged **[DEMO]**.

These rules live in `mobile_flutter/lib/services/alert_engine.dart` and are covered by unit tests.

**Planned server design:** **Firebase Cloud Messaging topics**, one per alert zone. Phones subscribe
to a zone's topic when they enter it and unsubscribe when they leave. When a station crosses a
threshold, the server sends **one message to the topic** and every phone in the area gets the same
alert. The server never needs a list of users or their locations.

---

## Accessibility

Designed to be usable by all ages:
- Each stage is shown by **colour, icon and word**, so it does not rely on colour alone
- The official JPS colours are used only for stages, never as text colour; text on them is dark
  (white on Bahaya), meeting **WCAG AA** contrast
- Large base font sizes, plus **Normal / Large / Extra large** text settings on top of the phone's own
  setting; rows reflow (stack) at large text instead of being cut off
- Touch targets of at least **48–56 dp**, whole-row toggles, and bottom navigation labels that are always visible
- **English and Bahasa Melayu**, using the official JPS stage names (Waspada, Amaran, Bahaya)
- Plain-language "what you should do" advice for every stage
- Screen-reader labels on the status card, gauge and map pins

---

## Data Pipeline

`pipeline/floodsense_collect.py` builds the hourly training table and the live inference feed from:

| Source | What | Notes |
|---|---|---|
| **JPS PublicInfoBanjir** | 5-minute water level + rainfall at 8 Kuala Terengganu stations | Undocumented portal endpoints, fetched politely (one request at a time, 2–3 s apart, cached) |
| **Open-Meteo ERA5** | Rain, soil moisture, evapotranspiration at the catchment | Reanalysis (modelled); used for analysis, not as a model input |
| **Open-Meteo Marine** | Sea level and waves offshore | Starts around **Dec 2022** |

```bash
cd pipeline
pip install -r requirements.txt
python floodsense_collect.py stations                                   # list stations
python floodsense_collect.py history --start 2021-01 --end 2024-12      # JPS, ~30 min
python floodsense_collect.py weather --start 2021-01-01 --end 2024-12-31
python floodsense_collect.py build                                      # → data/floodsense_hourly.csv
```

`build` runs **quality control** on the 5-minute readings first:

| Series | Rule | Default |
|---|---|---|
| Water level | Out of range | outside −3 to 8 m |
| Water level | Flat line (stuck sensor) | identical readings for ≥ 6 h |
| Water level | Spike | > 1.0 m from the median of the surrounding hour |
| Rainfall | Negative / spike | < 0 mm, or > 30 mm in one 5-min reading |
| Hourly | Too few readings | water level < 1, rainfall < 3 valid readings in the hour |

It then prints what it removed and the missing % per column. Per-station CSVs keep a `qc_flag` for
every reading that was removed. Known data traps (`-9999` and `-99.99` mean missing, rainfall counter
glitches, running-total rainfall columns that leak the future, the shorter tide series) are in
[`CLAUDE.md`](CLAUDE.md). Cite **JPS** and **Open-Meteo** in the report.

---

## LSTM Forecast (runs on the laptop)

A PyTorch LSTM forecasts **Bukit Tumbuh** water level for the next 12 hours.

- **Inputs:** the past 48 h of level, level change, catchment rain (mean of 4 gauges), 24 h / 72 h rain
  sums, tide and hour of day, plus the **forecast tide** for the next 12 hours (Bukit Tumbuh is
  tide-dominated, r = 0.90 with sea level).
- **Output:** the change in level for each of the next 12 hours.
- **Training:** split by time (train to Mar 2024, validate Apr–Nov 2024, test from 16 Nov 2024), with
  extra loss weight on Alert (×10) and Warning (×40) hours, because flood peaks are rare.

| Test (Nov–Dec 2024) | LSTM | Tide baseline | Persistence |
|---|---|---|---|
| RMSE 6 h | **0.094 m** | 0.220 m | 0.696 m |
| RMSE 12 h | **0.123 m** | 0.258 m | 0.891 m |

**Limitation:** the LSTM is still weak at the rare **Warning-level** peaks (it caught 12% of Warning
hours at 6 h and 23% at 12 h). The app says the forecast may miss sudden rises.

**Every hour** (`model/predict.py`, run by Windows Task Scheduler at :10):
1. Fetch 7 days of data: 6 JPS requests (Bukit Tumbuh level + 4 rain gauges + Drawbridge level),
   one at a time, plus the Open-Meteo tide forecast.
2. Clean it with the same QC and features as training.
3. Publish the newest reading of Bukit Tumbuh and Drawbridge to `station_readings`.
4. Run the LSTM (refusing if the last reading is over 3 h old) and publish the forecast to `predictions`.

Setup, Supabase connection, scheduling and limitations are in [`model/README.md`](model/README.md).

---

## Deployment and the Laptop

**The installed app does not connect to the laptop.** It talks directly to Supabase, MET Malaysia
and OpenStreetMap. But the laptop is the only thing that fetches JPS data and runs the model, so
**river readings and forecasts only update while the laptop is on, awake, logged in and online**.

| If the laptop is off | What the app does |
|---|---|
| River level | Shows the last published reading, with a warning once it is over 3 h old |
| LSTM forecast | Shows the last forecast, with a note saying how old it is |
| Flood alerts | No new real alerts (the last reading no longer changes) |
| Weather, map | Work normally |
| Demo mode, test alert | Work fully |

**For the viva:** keep the laptop plugged in, awake (no sleep), logged in and online; install the
release APK on a real phone; run `python predict.py` live to show the end-to-end path, then pull to
refresh on the phone; use Demo mode and *Test alert outside the app* for the alert demonstration.

The laptop is a single point of failure. A cloud scheduler or a small always-on device, and server
push (FCM), would remove that dependency in a production version.

---

## Security

- **Supabase anon key** (in the app, from `mobile_flutter/env.json`): public by design. Row level
  security allows it to **read only**; writes are refused.
- **Supabase service_role key** (in `model/.env`, laptop only): can write to the database. Never
  commit it or put it in the app.
- Both `env.json` and `model/.env` are git-ignored.
- The user's location **never leaves the phone**; the zone check runs on the device.
- The paused backend has no authentication. **Do not deploy it as-is.**

---

## Testing

```bash
cd mobile_flutter
flutter analyze   # static analysis
flutter test      # 33 tests: thresholds, alert rules, MET translation, Supabase rows, time zones, demo
```

For model or pipeline changes: compare `predict.forecast()` and the training windows on a frozen
live snapshot, and check that `build` reproduces the committed `floodsense_hourly.csv`.

---

## Backend (paused)

`backend/` is a **FastAPI** service with station, user, prediction and notification endpoints, using
SQLite for storage. The Flutter app does not call it. Push delivery is not configured (Firebase Cloud
Messaging is the planned provider), and it has no authentication. See
[`backend/README.md`](backend/README.md).

```bash
cd backend
pip install -r requirements.txt
uvicorn main:app --host 127.0.0.1 --port 8000 --reload   # docs at http://localhost:8000/docs
```

---

## Development History

| Commit | What changed |
|---|---|
| `707c69a` | Forecast shows observed vs predicted clearly (shaded prediction, typical-error band); JPS soft tints; map draws the worst stage on top and labels pins |
| `f5797ca` | UI refinement: official JPS stage colours, design tokens, source line on every data block, stale-reading warning, regrouped Settings with an About page, large-text reflow |
| `5e4196b` | Drawbridge live via `station_readings`; sample stations only in Demo mode; clearer notifications (short title, coloured icon, repeating Danger sound); test alert outside the app |
| `5c07263` | Development handover document |
| `2c7e6b5` | Quality audit: crash-safe forecast, Malaysian time everywhere, background-location permission removed |
| `cdbb8b7` | Live fetch reduced to the series the model uses; Supabase URL accepted with or without `/rest/v1` |
| `7eb47d6` | LSTM training, hourly forecast published via Supabase, forecast card in the app |
| `daf1d8c` | Data pipeline with quality control; 2021–2024 hourly table |
| `5f03601` | Old Expo / React Native app removed |
| `316e676` | Flutter prototype, MET weather card, app icon |
| `6c1494c` | Baseline: original Expo app + FastAPI backend |

---

## Roadmap

- [x] **Data pipeline** for the LSTM (JPS gauges + Open-Meteo → hourly table, with QC)
- [x] **LSTM** trained (6 h / 12 h, time-based split, persistence + tide baselines); hourly live forecast published via Supabase
- [x] **Live river levels** for Bukit Tumbuh and Drawbridge
- [x] Demo mode separated from real data
- [ ] Test on a **real Android phone** (alerts, background tracking, battery)
- [ ] Re-evaluate the model on the **2025/26 monsoon season**; better **Warning-level** peak detection
- [ ] **Forecast-based** early warning notifications (alert when the *forecast* reaches a stage)
- [ ] **Firebase Cloud Messaging** topic alerts per zone (server-side), as described above
- [ ] Run the forecast without the laptop (cloud scheduler or an always-on device), with a health check
- [ ] A less crowded Home screen (under discussion; see the handover)
- [ ] Map tiles from a production tile provider (OpenStreetMap's public tiles are fine for a demo only)
- [ ] Nearest relief centre (PPS) directions in Danger alerts
- [ ] iOS build

---

## Licence

MIT © FloodSense University Project Team
