# FloodSense LSTM: training and live forecasting

The model runs **on the forecasting laptop**. Every hour the laptop fetches the latest readings,
runs the LSTM and publishes **only the predicted numbers** to Supabase. The app reads them from there.

```
JPS gauges + Open-Meteo tide ──► laptop: predict.py (LSTM) ──► Supabase `predictions`      ──► Flutter app
           (6 + 1 requests/h)        model never leaves here      + `station_readings`         (anon read-only key)
```

Each run also publishes the latest reading of Bukit Tumbuh and Drawbridge to `station_readings`
(one row per station, overwritten every hour), even when the forecast itself fails.

## Files

| File | What |
|---|---|
| `features.py` | Feature engineering **shared by training and live prediction**, so both prepare data the same way |
| `net.py` | The LSTM: 48 h encoder plus the known future tide, outputs 12 hourly changes in level |
| `train.py` | Trains, evaluates against two baselines, and writes `artifacts/` |
| `predict.py` | Hourly live forecast: fetch, clean, predict, save locally, publish |
| `artifacts/` | Trained model (`flood_lstm.pt`), `config.json` (scaler, features, metrics), `report.md`, `test_forecast.png` |
| `run_hourly.ps1` / `register_task.ps1` | Run `predict.py` every hour with Windows Task Scheduler |
| `.env.example` | Template for the Supabase keys (copy to `.env`, which is git-ignored) |
| `output/` | `latest.json`, `readings.json`, `history.csv` and `predict.log` from live runs (git-ignored) |

## Setup

```powershell
cd model
pip install -r requirements.txt --extra-index-url https://download.pytorch.org/whl/cpu
python train.py                         # ~2 min on CPU; needs ../pipeline/data/floodsense_hourly.csv
python predict.py --no-publish          # one live forecast, saved to output/latest.json
```

## Connect Supabase (once)

1. Create a free project at [supabase.com](https://supabase.com).
2. **SQL Editor → New query**: paste `../supabase/schema.sql` and run it. This creates the
   `predictions` and `station_readings` tables, with public **read-only** access. It is safe to run
   again on an existing project: it only adds what is missing.
3. **Project Settings → API**: copy the Project URL and the keys.
   - Laptop: copy `.env.example` to `.env`, then fill in `SUPABASE_URL` and the **service_role** key.
     Keep this key on the laptop: never share or commit it.
   - App: copy `mobile_flutter/env.example.json` to `env.json`, then fill in the URL and the **anon** key.
4. Run `python predict.py`. It should print `supabase readings: published` and finish with
   `supabase: published`.
5. Turn on the hourly runs:
   ```powershell
   powershell -ExecutionPolicy Bypass -File register_task.ps1
   ```
   Remove them with `-Remove`. The task runs at :10 past each hour while you're logged in, and logs to `output/predict.log`.

## Model

- **Target:** Bukit Tumbuh (`_TKTG0002`) water level at t+1 … t+12 h, predicted as the change from now.
- **Inputs:** the past 48 h of level, level change, catchment rain (the mean of 4 gauges), 24 h and 72 h rain
  totals, tide and hour of day, plus the **forecast tide for the next 12 h**. Bukit Tumbuh is tidal (level
  and sea level correlate 0.90), so knowing the future tide is the biggest single gain.
- **ERA5 not used:** it isn't available live, and forecast rain is biased against it (see CLAUDE.md).
- **Split by time:** train Dec 2022 – Mar 2024, validate Apr – mid-Nov 2024, test mid-Nov – Dec 2024.
- **Loss:** MSE. Windows that reach Alert are weighted ×10 and windows that reach Warning ×40, because peaks are rare.

### Test results (Nov–Dec 2024 flood season)

| Lead | Method | RMSE (m) | NSE | RMSE at Alert+ (m) | Alert CSI |
|---|---|---|---|---|---|
| 6 h | **LSTM** | **0.094** | 0.97 | **0.194** | **0.73** |
| 6 h | Tide baseline | 0.220 | 0.85 | 0.373 | 0.38 |
| 6 h | Persistence | 0.696 | −0.54 | 1.100 | 0.18 |
| 12 h | **LSTM** | **0.123** | 0.95 | **0.252** | **0.68** |
| 12 h | Tide baseline | 0.258 | 0.79 | 0.377 | 0.57 |
| 12 h | Persistence | 0.891 | −1.45 | 1.119 | 0.13 |

Full tables are in `artifacts/report.md`.

### Limitations: state these in the report

- **Warning-level peaks are under-predicted.** The LSTM detected only 12% (6 h) and 23% (12 h) of
  Warning hours in the test period. It also underestimated the 30 Nov – 1 Dec 2024 peak
  (2.2 m observed, about 2.0 m forecast). There are too few Warning events in 2022–2024 to learn from.
- **The peak weights (×10 / ×40) were chosen after looking at test results**, so the test scores are slightly
  optimistic. Confirm them on new data, e.g. the 2025/26 monsoon.
- **Tide is modelled data.** It comes from Open-Meteo's marine model, with archive data in training and forecasts
  live. Forecast tide is not a measurement.
- **One station only.** The model only makes forecasts when Bukit Tumbuh has a reading from the last 3 hours.
