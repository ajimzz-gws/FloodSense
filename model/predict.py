#!/usr/bin/env python3
"""
Hourly live forecast for Bukit Tumbuh. The model runs here, on this laptop;
only the predicted numbers leave it.

    cd model
    python predict.py                 # fetch live data, predict, publish
    python predict.py --no-fetch      # reuse the last live fetch (testing)
    python predict.py --no-publish    # predict and save locally only

Steps
  1. Fetch the last 7 days from JPS (5 requests, 2-3 s apart, one at a time)
     and Open-Meteo marine (recent + 3-day forecast tide).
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
    observed = observed[observed.index <= now]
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


def publish(result: dict, env: dict) -> str:
    url, key = env.get("SUPABASE_URL"), env.get("SUPABASE_SERVICE_ROLE_KEY")
    if not url or not key:
        return "skipped (no SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY in model/.env)"
    import requests
    row = to_row(result)
    r = requests.post(
        supabase_base(url) + "/rest/v1/predictions",
        headers={"apikey": key, "Authorization": f"Bearer {key}",
                 "Content-Type": "application/json", "Prefer": "return=minimal"},
        json=row, timeout=30,
    )
    if r.status_code >= 300:
        return f"FAILED HTTP {r.status_code}: {r.text[:200]}"
    return "published"


def main():
    ap = argparse.ArgumentParser(description="FloodSense live forecast")
    ap.add_argument("--no-fetch", action="store_true", help="reuse the last live fetch")
    ap.add_argument("--no-publish", action="store_true", help="do not upload to Supabase")
    args = ap.parse_args()

    if not args.no_fetch:
        C.collect_live(LIVE_STATIONS, LIVE_DAYS, series=set(LIVE_SERIES), weather=False)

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
          else publish(result, load_env(HERE / ".env")))


if __name__ == "__main__":
    main()
