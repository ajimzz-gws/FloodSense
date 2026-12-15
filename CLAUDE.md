# FloodSense: Kuala Terengganu flood forecasting

Final-year project: an LSTM that forecasts river water level at Kuala Terengganu
(Sg. Terengganu basin), shown in a Flutter app. Python for the model, Supabase
for storage. Users: JPS officers, local authorities, the public.

## Data pipeline

`pipeline/floodsense_collect.py` builds everything. Run in this order:

```sh
cd pipeline
pip install -r requirements.txt
python floodsense_collect.py history --start 2021-01 --end 2024-12   # JPS gauges, ~30 min
python floodsense_collect.py weather --start 2021-01-01 --end 2024-12-31  # Open-Meteo
python floodsense_collect.py build                                   # merge to hourly CSV
python floodsense_collect.py live --days 3                           # inference feed
```

Outputs, all under `pipeline/` (the script anchors `data/` next to itself):
`data/raw/` (cached responses), `data/csv/` (per series), and
`data/floodsense_hourly.csv` (the model table). Everything is cached, so
re-running is free and interrupting is safe. Only `floodsense_hourly.csv` is
committed to git; `data/raw/` and `data/csv/` are ignored (regenerate them).

## Repository layout

- `mobile_flutter/`: Flutter app (Android). Bukit Tumbuh (reading + 12 h LSTM
  forecast) and Drawbridge (reading) are live from Supabase; three sample
  stations exist only in Demo mode. The MET Malaysia weather forecast is live.
  See `mobile_flutter/README.md`.
- `pipeline/`: data collection for the LSTM (this file's main subject).
- `model/`: LSTM training (`train.py`) and the hourly live forecast (`predict.py`).
  The model runs only on the forecasting laptop; it publishes the predicted numbers
  to Supabase (`supabase/schema.sql`) and the app reads them with the anon key.
  See `model/README.md`.
- `backend/`: FastAPI service, paused. Push delivery is not configured (FCM planned).
- `demo-video/`: local only, git-ignored. Never commit it.
- `DEVELOPMENT_HANDOVER.md`: current project state and next steps (not durable rules).

## Sources

- **JPS PublicInfoBanjir**: 5-minute water level and rainfall from the portal's
  own undocumented JSON endpoints (`searchresultwaterleveldtlead.php`,
  `searchresultrainfalldthourlylead.php`). Cite JPS in the report.
- **Open-Meteo ERA5**: reanalysis rain, soil moisture, ET0 at the catchment
  (5.33, 103.14). Modeled, not gauge data.
- **Open-Meteo Marine**: sea level and waves at an offshore point
  (5.35, 103.20).

## Rules

- **Do not hammer the JPS endpoints.** They are undocumented and the portal
  publishes no terms. Keep the 2-3 s delay between requests, one request at a
  time, and never lower it. Always use the cache.
- **Secrets.** `model/.env` holds the Supabase service_role key and
  `mobile_flutter/env.json` the anon key. Both are git-ignored. Never commit them
  or print them. The app must only ever get the anon key.
- Never print or paste large JSON responses into the conversation. Look at
  row counts, first/last rows, and summary stats instead.

## Data traps

- **`-9999` means missing** in JPS water level. Mask it to NaN, never average it.
- **`-99.99` is also a missing code** in JPS water level (Bukit Tumbuh, Dec 2024:
  34 readings on 19 days, which dragged hourly means to -24 m). The script masks
  everything in `MISSING_CODES`; add any new sentinel there. Sanity-check that the
  hourly WL min/max are physically plausible after every `build`.
- **Rainfall counter glitches.** `clean` sometimes jumps by thousands of mm and
  then reverses (+9602.5 then -9601.0 at Stor JPS), or resets at a year boundary
  (-3545.5 at Bukit Tumbuh on 1 Jan 2023). Before QC, Stor JPS "yearly rain"
  summed to -8133 mm.
- **Stuck water-level sensors.** Drawbridge read exactly 12.67 m for Aug-Nov 2021;
  Pulau Bahagia read exactly 0.47 m for months. Pulau Bahagia also has many
  -1.88 m readings in shorter runs. It is a pump house, so this may be real
  drawdown. Unverified.
- **Not every logger is 5-minute.** `5331010` water level reports every 15 min;
  several rain gauges mix 5- and 15-min steps. Do not assume 12 readings/hour.
- **`datafreq` is ignored.** JPS always returns 5-minute data; resample yourself.
  Stage is a level (hourly mean), rainfall is a depth (hourly sum).
- **Rainfall `cdaily`, `cyearly` are running totals.** Do not use them as
  features; they leak future information. Use `clean` (per-interval increment).
- **Coverage varies by station and year.** `build` prints missing % per column.
  Check it and drop stations that are too sparse before training.
- **Sea level starts around December 2022** in Open-Meteo. Earlier dates return
  nulls. Either train on Dec 2022 onward, or reconstruct the astronomical tide
  (harmonic fit with `utide`) and say so in the methodology.
- **Open-Meteo is cached per year, not per date range.** A partial-year run
  (e.g. a one-month test) leaves `era5_<year>.json` / `marine_<year>.json`
  incomplete, and later full-year runs skip it as "cached". Re-run that year
  with `--refetch`. Check `build`'s hour counts (8760 or 8784 per year).
- ERA5 rain will not match the gauges exactly. Do not train on gauge rain and
  then feed forecast-model rain at inference without checking the bias.
- Open-Meteo's free tier is noncommercial only.

## Quality control (in `build`)

`build` cleans the 5-minute `clean` series before hourly aggregation. Limits are
constants at the top of `floodsense_collect.py`. They are methodology choices,
so report them:

| Series | Rule | Default |
| --- | --- | --- |
| Water level | Out of range | outside -3 to 8 m |
| Water level | Flat line (stuck sensor) | identical readings spanning >= 6 h |
| Water level | Spike | > 1.0 m from the median of the surrounding hour |
| Rainfall | Negative | < 0 mm |
| Rainfall | Spike | > 30 mm in one 5-min reading |
| Hourly | Too few readings | WL < 1, RF < 3 valid readings in the hour |

Per-station CSVs keep the original `clean` plus `clean_qc` and `qc_flag`
(`range`, `flat`, `spike`, `negative`), so any removal can be audited.
`build --no-qc` rebuilds without QC, for before/after comparison only.
After QC (2021-2024): gauge rain is ~1500-2000 mm/yr with daily correlation
~0.5 against ERA5 (ERA5 is ~3470 mm/yr, so it reads high here); no WL flat runs
>= 24 h remain.

**Flood events are rare.** Bukit Tumbuh spent only 2 hours at or above danger
(2.5 m) in 2021-2024, both in 2022, which has 17% coverage. Expect heavy class
imbalance in peaks. Weight or oversample high-stage periods and report
peak-specific errors, not just overall RMSE.

## Stations (Kuala Terengganu)

| ID | Station | Series |
| --- | --- | --- |
| `_TKTG0002` | Bukit Tumbuh (F1) | WL + RF, best coverage |
| `_TKTG0005` | Rumah Pam Pulau Bahagia (F1) | WL + RF, 2021 gappy |
| `_TKTG0003` | Sg. Terengganu di Muzium Terengganu (F1) | WL only |
| `_TKTG0097` | Sg. Terengganu di Drawbridge (F1) | WL only |
| `5331010_` | Sg. Terengganu di Bukit Tumbuh | WL + RF, patchy |
| `26666` | Pintu Air Tok Adis (F2) | RF only |
| `5331048_TKTG0004` | Stor JPS Kuala Terengganu (F1) | RF only |
| `TOKADIS` | Kg. Tok Adis | RF only |

Coverage was only probed on two 1-day windows (Jan 2021 and Nov 2026), so
treat the station notes as a first guess.

## Modeling notes

- Target: water level (`clean`) at the chosen station(s), with thresholds
  normal/alert/warning/danger per station (Bukit Tumbuh: 0.5/1.6/2.0/2.5 m).
- Inputs: upstream and local rain, soil moisture, tide, past stage.
  Literature in the report suggests a 48 h input sequence for LSTM.
- Split by time (train on earlier monsoon seasons, test on later ones), never
  randomly; consecutive hours are highly correlated.
- Lead times to report: 6 h and 12 h at minimum; compare against a persistence
  baseline.

## Model (current: `model/artifacts/config.json`)

- Station Bukit Tumbuh `_TKTG0002`. Inputs: 48 h of level, catchment rain (mean of
  4 gauges), 24/72 h rain sums, tide, hour; plus the forecast tide for t+1..t+12.
  Output: level change t+1..t+12. ERA5 is deliberately not an input (not live).
- Bukit Tumbuh is tide-dominated (level vs sea level r = 0.90). Persistence is a
  weak baseline here; always also report the tide baseline in `train.py`.
- Split: train to 2024-03-31, val 2024-04-04..2024-11-12, test from 2024-11-16.
  Loss weights: alert x10, warning x40 (chosen after seeing test results, so the
  test metrics are slightly optimistic; confirm on the 2025/26 season).
- Test (Nov-Dec 2024): RMSE 0.094 m (6 h) and 0.123 m (12 h) vs tide baseline
  0.220 / 0.258 and persistence 0.696 / 0.891. **Weak at warning peaks:** POD
  0.12 (6 h) / 0.23 (12 h). Do not claim reliable warning-level forecasts.
- Live: `predict.py` fetches only the 5 JPS series the model uses (`LIVE_SERIES`:
  Bukit Tumbuh WL + 4 rain gauges) plus Drawbridge WL for the app
  (`READING_STATIONS`): 6 requests, 7 days each, polite delay; plus the
  Open-Meteo marine forecast. It first upserts the newest QC'd 5-min reading
  of each reading station to `station_readings` (with that station's own JPS
  thresholds from the response's `info`), then forecasts with the same QC and
  features as training, refusing if the last reading is > 3 h old (counted
  from the end of its hour: `MAX_DATA_AGE_H` + `HOUR_LABEL_SLACK_H`).

## App conventions (`mobile_flutter/`)

- Stage colours are the official JPS values in `JpsStage` (`lib/theme/app_theme.dart`):
  Bahaya `#C00F0C`, Amaran `#DE6408`, Waspada `#F4E119`, Normal `#28C6E4`. Never change or
  approximate them, use them only for stages, and never as text colour (text sits on them, dark
  except on Bahaya, or next to a `StageSwatch`). Their soft tints (`LevelStyle.tint`: `#F7E2E2`,
  `#FBECE1`, `#FEFBE3`, `#E5F8FC`, dark text) are for stage-related surfaces only (status card body,
  current threshold row), never on their own. Use the `Space` / `Radii` tokens and the shared
  widgets in `lib/widgets/level_widgets.dart`. Every data block carries a `SourceLine`; predictions
  are always labelled as predictions. Never show a live station's placeholder values
  (`Station.hasReading`).
- Every stage is shown as colour + icon + word (never colour alone); all user
  text lives in `lib/l10n/strings.dart` in BOTH English and Bahasa Melayu, using
  the JPS stage names (Normal / Waspada / Amaran / Bahaya).
- Home order: status card (level, "as of" time, what to do) -> am-I-affected
  line -> LSTM forecast -> MET weather -> river levels (table folded).
  Refresh is pull-down.
- Demo mode is a switch in Settings, off at every app start (not saved). Only
  when it is on: the sample stations appear, levels can be changed by hand, a
  purple "DEMO MODE" bar shows on every tab, and alerts are tagged [DEMO].
  Turning it off resets every level to real data. Real mode shows real data only.
- Notifications: title is just stage + `Station.shortName` (the banner shows
  ~18 characters); the advice comes first in the body. A coloured stage icon
  (`res/drawable-nodpi/ic_level_*.png`, kept by `res/raw/keep.xml`) carries the
  colour, because Android ignores the colour on ordinary notifications. Danger
  repeats its sound (FLAG_INSISTENT) until the user taps it or presses
  "I understand" in the app.
- Alerts: once per rise, for users inside a station's 5 km zone (or "my station"
  if that setting is on). The memory is persisted (`alerted_<id>` in prefs), and
  live stations are not judged until their first live reading arrives.
- Use release builds on the emulator (`flutter run --release`); debug builds use
  about twice the RAM.

## Operations

- **Hourly forecast:** Windows Task Scheduler task "FloodSense hourly forecast"
  runs `model/run_hourly.ps1` at :10 past each hour while the user is logged in;
  log in `model/output/predict.log`. Register / remove with
  `model/register_task.ps1` (`-Remove`). One manual run: `python predict.py`
  (`--no-fetch` reuses the last download, `--no-publish` skips Supabase).
- **Supabase URL** may be given with or without `/rest/v1/`; the code accepts both.
- **Run the app:** `flutter run --release --dart-define-from-file=env.json`.
  Test without Supabase: `--dart-define=FORECAST_URL=http://10.0.2.2:8765/predictions.json`
  and/or `--dart-define=READINGS_URL=http://10.0.2.2:8765/readings.json`, and
  serve JSON lists of rows via `python -m http.server 8765` (`predict.to_row()`
  for forecasts; `model/output/readings.json` is already a readings list).
- **Emulator** `Medium_Phone` needs 4 GB RAM; if it hangs, cold boot with
  `emulator -avd Medium_Phone -no-snapshot-load`.
- **Verifying changes:** `flutter analyze` + `flutter test`; for model or pipeline
  edits, compare `predict.forecast()` output and `make_windows()` results on a
  frozen live snapshot, and check that `build` reproduces the committed
  `floodsense_hourly.csv`.

## Project state

Current status, known issues, decisions and the prioritised next steps live in
[`DEVELOPMENT_HANDOVER.md`](DEVELOPMENT_HANDOVER.md). Read it at the start of a
session and update it at the end. Keep this file to durable rules and facts.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues (ajimzz-gws/FloodSense), managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` and `docs/adr/` at the repo root (created lazily). See `docs/agents/domain.md`.
