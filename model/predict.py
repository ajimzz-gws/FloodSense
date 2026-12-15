#!/usr/bin/env python3
"""
Hourly live forecast for Bukit Tumbuh, plus the latest readings for the
app's live stations. The model runs here, on this laptop; only the numbers
leave it.

    cd model
    python predict.py                 # fetch live data, predict, publish
    python predict.py --no-fetch      # reuse the last live fetch (testing)
    python predict.py --no-publish    # predict and save locally only

Steps
  1. Fetch the last 7 days from JPS (6 requests, 2-3 s apart, one at a time)
     and Open-Meteo marine (recent + 3-day forecast tide).
     Publish the latest reading of Bukit Tumbuh and Drawbridge
     (table station_readings), even if the forecast below fails.
  2. Clean them with the SAME QC and hourly aggregation as training.
  3. Build features with features.build_features (same code as training).
  4. Predict levels for the next 12 hours.
  5. Save output/latest.json + append output/history.csv.
  6. Upload one row to Supabase (if model/.env is configured).
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import pandas as pd
import torch

import features as F
from net import FloodLSTM

HERE = Path(__file__).resolve().parent
ART = HERE / "artifacts"
OUT = HERE / "output"
sys.path.insert(0, str(HERE.parent / "pipeline"))
import floodsense_collect as C  # noqa: E402

# Live inputs: Bukit Tumbuh level, the 4 rain gauges, and tide.
# Exactly the series the model uses: Bukit Tumbuh level + the 4 rain gauges
# averaged into catchment rain. Nothing else is fetched (5 JPS requests/run).
LIVE_SERIES = [
    ("_TKTG0002", "wl"),
    ("_TKTG0002", "rf"),
    ("5331048_TKTG0004", "rf"),
    ("TOKADIS", "rf"),
    ("5331010_", "rf"),
]
LIVE_STATIONS = list(dict.fromkeys(st for st, _ in LIVE_SERIES))

# Stations whose latest reading is published for the app (table
# station_readings). Bukit Tumbuh's level is already fetched for the model;
# Drawbridge adds one JPS request per run (6 in total).
READING_STATIONS = ["_TKTG0002", "_TKTG0097"]
FETCH_SERIES = list(dict.fromkeys(LIVE_SERIES + [(st, "wl") for st in READING_STATIONS]))
FETCH_STATIONS = list(dict.fromkeys(st for st, _ in FETCH_SERIES))
STAGES = ("normal", "alert", "warning", "danger")
LIVE_DAYS = 7            # 48 h lookback + 72 h rain window + slack
MAX_DATA_AGE_H = 3       # refuse to forecast from older observations...
# ...measured from the END of the last hour: hourly values are labelled at the
# start of their hour (14:00 = 14:00-14:59), so allow one more hour of slack.
HOUR_LABEL_SLACK_H = 1


def load_env(path: Path) -> dict:
    """Minimal .env reader (KEY=value lines). Keys stay on this laptop."""
    env = {}
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"').strip("'")
    return {**env, **{k: v for k, v in os.environ.items() if k.startswith("SUPABASE_")}}


def live_hourly() -> pd.DataFrame:
    """Hourly frame from the latest live fetch, cleaned exactly like training."""
    cols = []
    for station, kind in LIVE_SERIES:
        df = C.to_frame(station, kind, live=True)
        if df is None or df.empty or "clean" not in df:
            continue
        series, _ = (C.qc_water_level(df["clean"]) if kind == "wl"
                     else C.qc_rainfall(df["clean"]))
        cols.append(C.to_hourly(series, kind).rename(f"{kind}_{station.strip('_')}"))
    marine = C.om_frame("marine", live=True)
    if marine is not None and "sea_level_height_msl" in marine:
        cols.append(marine["sea_level_height_msl"].rename("tide_m"))
    if not cols:
        raise SystemExit("No live data - run without --no-fetch first.")
    return pd.concat(cols, axis=1, sort=True)


def load_model():
    cfg = json.loads((ART / "config.json").read_text(encoding="utf-8"))
    ckpt = torch.load(ART / "flood_lstm.pt", map_location="cpu", weights_only=True)
    model = FloodLSTM(**ckpt["config"])
    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    scaler = F.Scaler(**cfg["scaler"])
    return model, scaler, cfg


def forecast(hourly: pd.DataFrame, now: datetime) -> dict:
    model, scaler, cfg = load_model()
    observed = hourly[F.TARGET].dropna()
    # Only hours that have ended: a half-filled hour's mean is not what the
    # model was trained on (labels are the start of the hour).
    observed = observed[observed.index + pd.Timedelta(hours=1) <= now]
    if observed.empty:
        return {"status": "no_observations"}

    t = observed.index[-1]                  # last hour with a real reading
    age_h = (now - t).total_seconds() / 3600
    if age_h > MAX_DATA_AGE_H + HOUR_LABEL_SLACK_H:
        return {"status": "stale", "last_observation": t.isoformat(), "age_hours": round(age_h, 1)}

    f = F.build_features(hourly[hourly.index <= t + pd.Timedelta(hours=F.HORIZON_H)],
                         extend_edges=True)
    past = f.loc[:t, F.PAST_FEATURES].tail(F.LOOKBACK_H)
    # The future tide comes from the marine forecast, which build_features may
    # leave unfilled past the last observation: take it straight from hourly.
    tide_future = hourly["tide_m"].reindex(
        pd.date_range(t + pd.Timedelta(hours=1), periods=F.HORIZON_H, freq="1h"))
    fut = tide_future.to_frame("tide")[F.FUTURE_FEATURES]

    missing = []
    if len(past) < F.LOOKBACK_H or past.isna().any().any():
        missing += [c for c in F.PAST_FEATURES if past[c].isna().any()] or ["history"]
    if fut.isna().any().any():
        missing.append("tide_forecast")
    if missing:
        return {"status": "insufficient_data", "missing": sorted(set(missing)),
                "last_observation": t.isoformat()}

    p, fu = scaler.transform(past.to_numpy(np.float32)[None], fut.to_numpy(np.float32)[None])
    with torch.no_grad():
        delta = model(torch.from_numpy(p), torch.from_numpy(fu)).numpy()[0] * scaler.y_std
    wl_t = float(past["wl"].iloc[-1])
    levels = wl_t + delta

    times = pd.date_range(t + pd.Timedelta(hours=1), periods=F.HORIZON_H, freq="1h")
    fc = [{"time": ts.isoformat(), "level_m": round(float(v), 3), "stage": F.level_label(v)}
          for ts, v in zip(times, levels)]
    peak = max(fc, key=lambda r: r["level_m"])
    recent = observed[observed.index > t - pd.Timedelta(hours=24)]
    return {
        "status": "ok",
        "station_id": F.STATION_ID,
        "station_name": F.STATION_NAME,
        "model_version": cfg["model_version"],
        "issued_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "based_on": t.isoformat(),
        "observed_level_m": round(float(observed.iloc[-1]), 3),
        "observed_stage": F.level_label(float(observed.iloc[-1])),
        "recent": [{"time": ts.isoformat(), "level_m": round(float(v), 3)}
                   for ts, v in recent.items()],
        "forecast": fc,
        "peak_level_m": peak["level_m"],
        "peak_time": peak["time"],
        "peak_stage": peak["stage"],
        "thresholds": F.THRESHOLDS,
        "test_rmse_m": {k: round(v["model"]["rmse"], 3)
                        for k, v in cfg.get("test_metrics", {}).items()},
    }


def stage_for(metres: float, thresholds: dict) -> str:
    """JPS stage for a level, given that station's thresholds."""
    for stage in ("danger", "warning", "alert"):
        if metres >= thresholds[stage]:
            return stage
    return "normal"


def latest_reading(station: str) -> dict | None:
    """Newest QC'd 5-minute water level from the live fetch, with the
    station's own JPS thresholds (from the response's `info`)."""
    path = C.cache_path(station, "wl", "live")
    df = C.to_frame(station, "wl", live=True)
    if not path.exists() or df is None or "clean" not in df:
        return None
    info = json.loads(path.read_text(encoding="utf-8")).get("info") or {}
    try:
        thresholds = {k: float(info[k]) for k in STAGES}
    except (KeyError, TypeError, ValueError):
        if station != F.STATION_ID:
            return None
        thresholds = dict(F.THRESHOLDS)
    series, _ = C.qc_water_level(df["clean"])
    series = series.dropna()
    if series.empty:
        return None
    t, level = series.index[-1], float(series.iloc[-1])
    hourly = C.to_hourly(series, "wl").dropna()
    recent = hourly[hourly.index > t - pd.Timedelta(hours=24)]
    return {
        "station_id": station,
        "station_name": info.get("name") or C.STATIONS[station]["name"],
        "observed_at": _tz(t.isoformat()),
        "level_m": round(level, 3),
        "stage": stage_for(level, thresholds),
        "thresholds": thresholds,
        "recent": [{"time": _tz(ts.isoformat()), "level_m": round(float(v), 3)}
                   for ts, v in recent.items()],
        "updated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }


def save_local(result: dict) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    F.save_json(OUT / "latest.json", result)
    if result.get("status") != "ok":
        return
    hist = OUT / "history.csv"
    new = not hist.exists()
    with hist.open("a", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        if new:
            w.writerow(["issued_at", "based_on", "observed_level_m", "model_version"]
                       + [f"t+{i}h" for i in range(1, F.HORIZON_H + 1)])
        w.writerow([result["issued_at"], result["based_on"], result["observed_level_m"],
                    result["model_version"]] + [r["level_m"] for r in result["forecast"]])


# Local times (no zone) are Malaysian time; Supabase stores timestamptz, so
# tag them +08:00 on the way out.
def _tz(ts: str) -> str:
    return ts if ("+" in ts[10:] or ts.endswith("Z")) else ts + "+08:00"


def supabase_base(url: str) -> str:
    """Project URL without any API path. Accepts what the Supabase dashboard
    shows in different places: https://ref.supabase.co, .../rest/v1, .../rest/v1/"""
    url = url.strip().rstrip("/")
    if url.endswith("/rest/v1"):
        url = url[: -len("/rest/v1")]
    return url.rstrip("/")


def to_row(result: dict) -> dict:
    """The Supabase `predictions` row for a forecast (see supabase/schema.sql)."""
    return {
        "station_id": result["station_id"],
        "station_name": result["station_name"],
        "model_version": result["model_version"],
        "issued_at": result["issued_at"],
        "based_on": _tz(result["based_on"]),
        "observed_level_m": result["observed_level_m"],
        "observed_stage": result["observed_stage"],
        "peak_level_m": result["peak_level_m"],
        "peak_time": _tz(result["peak_time"]),
        "peak_stage": result["peak_stage"],
        "forecast": [{**r, "time": _tz(r["time"])} for r in result["forecast"]],
        "recent": [{**r, "time": _tz(r["time"])} for r in result["recent"]],
        "thresholds": result["thresholds"],
        "test_rmse_m": result.get("test_rmse_m"),
    }


def _post(env: dict, path: str, body, prefer: str) -> str:
    url, key = env.get("SUPABASE_URL"), env.get("SUPABASE_SERVICE_ROLE_KEY")
    if not url or not key:
        return "skipped (no SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY in model/.env)"
    import requests
    try:
        r = requests.post(
            supabase_base(url) + "/rest/v1/" + path,
            headers={"apikey": key, "Authorization": f"Bearer {key}",
                     "Content-Type": "application/json", "Prefer": prefer},
            json=body, timeout=30,
        )
    except requests.RequestException as exc:
        return f"FAILED: {type(exc).__name__}"
    if r.status_code == 404 and "PGRST205" in r.text:
        return f"FAILED: table missing - run supabase/schema.sql ({path.split('?')[0]})"
    if r.status_code >= 300:
        return f"FAILED HTTP {r.status_code}: {r.text[:200]}"
    return "published"


def publish(result: dict, env: dict) -> str:
    return _post(env, "predictions", to_row(result), "return=minimal")


def publish_readings(readings: list[dict], env: dict) -> str:
    """Upsert one row per station (the table keeps only the latest)."""
    if not readings:
        return "skipped (no readings)"
    return _post(env, "station_readings?on_conflict=station_id", readings,
                 "resolution=merge-duplicates,return=minimal")


def main():
    ap = argparse.ArgumentParser(description="FloodSense live forecast")
    ap.add_argument("--no-fetch", action="store_true", help="reuse the last live fetch")
    ap.add_argument("--no-publish", action="store_true", help="do not upload to Supabase")
    args = ap.parse_args()

    if not args.no_fetch:
        C.collect_live(FETCH_STATIONS, LIVE_DAYS, series=set(FETCH_SERIES), weather=False)
    env = load_env(HERE / ".env")

    # Latest readings first: they are published even if the forecast fails.
    readings = [r for r in map(latest_reading, READING_STATIONS) if r]
    F.save_json(OUT / "readings.json", readings)
    for r in readings:
        print(f"{r['station_name']}: {r['level_m']:.2f} m ({r['stage']}) at {r['observed_at'][11:16]}")
    print("supabase readings:", "skipped (--no-publish)" if args.no_publish
          else publish_readings(readings, env))

    now = datetime.now(C.MYT).replace(tzinfo=None)
    result = forecast(live_hourly(), now)
    save_local(result)

    if result["status"] != "ok":
        print(f"\nNo forecast: {result}")
        sys.exit(2)

    print(f"\n{F.STATION_NAME}: observed {result['observed_level_m']:.2f} m "
          f"({result['observed_stage']}) at {result['based_on']}")
    for r in result["forecast"]:
        print(f"  {r['time'][11:16]}  {r['level_m']:5.2f} m  {r['stage']}")
    print(f"peak {result['peak_level_m']:.2f} m ({result['peak_stage']}) at {result['peak_time'][11:16]}")
    print("saved:", OUT / "latest.json")
    print("supabase:", "skipped (--no-publish)" if args.no_publish
          else publish(result, env))


if __name__ == "__main__":
    main()
