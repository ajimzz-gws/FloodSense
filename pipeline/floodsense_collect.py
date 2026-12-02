#!/usr/bin/env python3
"""
FloodSense data collector - Kuala Terengganu
=============================================

Builds a model-ready hourly table for LSTM flood forecasting from three
sources:

  1. JPS PublicInfoBanjir - river water level and rain gauge readings
     (5-minute telemetry, the same endpoints the portal's hydrograph
     pages call).
  2. Open-Meteo ERA5 archive - reanalysis rainfall and soil moisture,
     as a gap-filler and spatial check on the gauges.
  3. Open-Meteo Marine - sea level height, for estuary backwater effects.

The JPS endpoints are undocumented, so this script is deliberately polite:
one request at a time, a pause between requests, and a local cache so a
month is never fetched twice. Cite JPS (Jabatan Pengairan dan Saliran) and
Open-Meteo as data sources in your report.

Known coverage limits (probed 2026-12-02):
  - JPS water level and rainfall: available back to at least January 2021,
    with gaps that vary by station.
  - Open-Meteo ERA5 rainfall and soil moisture: available from 2021.
  - Open-Meteo sea level: starts around December 2022. Earlier dates
    return nulls. See TIDE NOTE at the bottom of this file.

Usage
-----
    pip install -r requirements.txt   # requests, pandas

    # 1. River + rain gauges, 2021-2024
    python floodsense_collect.py history --start 2021-01 --end 2024-12

    # 2. Weather reanalysis + tide for the same period
    python floodsense_collect.py weather --start 2021-01-01 --end 2024-12-31

    # 3. Merge into one hourly table
    python floodsense_collect.py build

    # Live inference feed (run on a schedule)
    python floodsense_collect.py live --days 3

Output
------
    (all paths are under pipeline/, next to this script)
    data/raw/<station>/<wl|rf>/YYYY-MM.json   cached JPS responses
    data/raw/openmeteo/<kind>_<year>.json     cached Open-Meteo responses
    data/csv/<station>_<wl|rf>.csv            per-station tidy series
    data/floodsense_hourly.csv                merged hourly table (committed to git)
"""

from __future__ import annotations

import argparse
import json
import random
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import requests

# --------------------------------------------------------------------------
# Endpoints
# --------------------------------------------------------------------------

JPS = "https://publicinfobanjir.water.gov.my/wp-content/themes/enlighten/query"
WL_EP = f"{JPS}/searchresultwaterleveldtlead.php"
RF_EP = f"{JPS}/searchresultrainfalldthourlylead.php"

OM_ARCHIVE = "https://archive-api.open-meteo.com/v1/archive"
OM_FORECAST = "https://api.open-meteo.com/v1/forecast"
OM_MARINE = "https://marine-api.open-meteo.com/v1/marine"

# Politeness. Raise these if you want to be gentler; do not lower them.
DELAY_S = 2.0           # pause between requests
JITTER_S = 1.0          # random extra pause, so requests are not metronomic
TIMEOUT_S = 120
RETRIES = 3
RETRY_BACKOFF_S = 20

MISSING = -9999.0
# JPS also uses -99.99 as a missing code in water level (found Dec 2024 at
# Bukit Tumbuh: 34 readings on 19 days). Mask every code listed here.
MISSING_CODES = (-9999.0, -99.99)
TZ = "Asia/Kuala_Lumpur"
# Malaysia is UTC+8 all year (no DST). JPS timestamps are in this local time.
MYT = timezone(timedelta(hours=8))

# --------------------------------------------------------------------------
# Quality control (applied in build(), on the 5-minute `clean` series)
# --------------------------------------------------------------------------
# These limits are methodology choices: state them in the report. Found in the
# 2021-2024 download: rainfall counter glitches (+9602.5 then -9601.0 mm in
# consecutive readings, -3545.5 mm at a year boundary), Drawbridge stuck at
# 12.67 m for Aug-Nov 2021, Pulau Bahagia stuck at 0.47 m for months, and
# isolated -11 m water level spikes.

# Water level (m). Kuala Terengganu gauges sit around -1..+4 m; anything
# outside this range is a sensor fault, not a flood.
WL_RANGE_M = (-3.0, 8.0)
# A tidal estuary never holds exactly the same level this long; a run of
# identical readings spanning this many hours is a stuck sensor.
WL_FLAT_HOURS = 6
# A reading this far from the median of the surrounding hour is a spike.
WL_SPIKE_M = 1.0
WL_SPIKE_WINDOW = "65min"   # centred window: +/- 30 min plus the reading

# Rainfall (mm per 5-minute reading). Rain cannot be negative, and 30 mm in
# 5 minutes (360 mm/h) is beyond any Malaysian record.
RF_MAX_5MIN_MM = 30.0

# Hourly aggregation: minimum valid readings per hour, else the hour is NaN.
# Not every logger reports at 5 minutes: 5331010 water level reports every
# 15 min (3/hour), and several rain gauges mix 5- and 15-min steps. Level is a
# state, so one reading is a fair hourly estimate. For rain, a skipped slot's
# rain often lands in the next reading (Stor JPS: wet readings after a gap are
# ~2.3x larger), so a partial hour is usually not an undercount; 3 readings
# matches a 15-min logger. Tighten these if your results look biased.
WL_MIN_PER_HOUR = 1
RF_MIN_PER_HOUR = 3

# Always next to this script (pipeline/data), whatever folder you run it from.
DATA = Path(__file__).resolve().parent / "data"
RAW = DATA / "raw"
CSV = DATA / "csv"

# --------------------------------------------------------------------------
# Locations
# --------------------------------------------------------------------------

# Catchment point for rainfall and soil moisture: upstream of Kuala
# Terengganu, near the Bukit Tumbuh gauge.
CATCHMENT = {"lat": 5.33, "lon": 103.14, "label": "kuala_terengganu_catchment"}

# Offshore point for sea level: the estuary mouth. Open-Meteo returns nulls
# for points it treats as land, so this sits out in the South China Sea.
OFFSHORE = {"lat": 5.35, "lon": 103.20, "label": "kuala_terengganu_offshore"}

# Open-Meteo sea level coverage begins around here. Probed: 2022-11-15
# returned nulls, 2022-12-01 returned data.
SEA_LEVEL_FROM = "2022-12-01"

# Kuala Terengganu stations, as listed by the portal's own station search.
# "wl" / "rf" flags record which series that station actually serves -
# verified by probing January 2021 and November 2026.
STATIONS: dict[str, dict] = {
    "_TKTG0002": {
        "name": "Bukit Tumbuh (F1)",
        "wl": True,
        "rf": True,
        "note": "Best station: both series, complete in both probes.",
    },
    "_TKTG0005": {
        "name": "Rumah Pam Pulau Bahagia (F1)",
        "wl": True,
        "rf": True,
        "note": "Both series; 2021 had many gaps.",
    },
    "_TKTG0003": {
        "name": "Sg. Terengganu di Muzium Terengganu (F1)",
        "wl": True,
        "rf": False,
        "note": "Water level only; good coverage.",
    },
    "_TKTG0097": {
        "name": "Sg. Terengganu di Drawbridge (F1)",
        "wl": True,
        "rf": False,
        "note": "Water level only; 2021 partial.",
    },
    "5331010_": {
        "name": "Sg. Terengganu di Bukit Tumbuh",
        "wl": True,
        "rf": True,
        "note": "Both series but patchy in both probes.",
    },
    "26666": {
        "name": "Pintu Air Tok Adis (F2)",
        "wl": False,
        "rf": True,
        "note": "Rainfall only; nothing returned for 2021.",
    },
    "5331048_TKTG0004": {
        "name": "Stor JPS Kuala Terengganu (F1)",
        "wl": False,
        "rf": True,
        "note": "Rainfall only.",
    },
    "TOKADIS": {
        "name": "Kg. Tok Adis",
        "wl": False,
        "rf": True,
        "note": "Rainfall only.",
    },
}


# --------------------------------------------------------------------------
# HTTP plumbing
# --------------------------------------------------------------------------

def session() -> requests.Session:
    s = requests.Session()
    s.headers.update(
        {
            "User-Agent": (
                "FloodSense-research-collector/1.1 "
                "(UiTM final year project; contact via project supervisor)"
            ),
            "Accept": "application/json, text/plain, */*",
        }
    )
    return s


def polite_sleep() -> None:
    time.sleep(DELAY_S + random.random() * JITTER_S)


def get_json(sess: requests.Session, url: str, params: dict,
             referer: str | None = None) -> dict | None:
    """GET with retries. Returns parsed JSON, or None if unavailable."""
    headers = {"Referer": referer} if referer else {}
    for attempt in range(1, RETRIES + 1):
        try:
            r = sess.get(url, params=params, headers=headers,
                         timeout=TIMEOUT_S)
            if r.status_code != 200:
                print(f"    HTTP {r.status_code}", file=sys.stderr)
                return None
            try:
                return r.json()
            except ValueError:
                # A station that does not serve this series returns non-JSON.
                return None
        except requests.RequestException as exc:
            print(f"    attempt {attempt}/{RETRIES} failed: {exc}",
                  file=sys.stderr)
            if attempt < RETRIES:
                time.sleep(RETRY_BACKOFF_S * attempt)
    return None


# --------------------------------------------------------------------------
# JPS PublicInfoBanjir
# --------------------------------------------------------------------------

def fetch_jps(sess: requests.Session, kind: str, station: str,
              start: datetime, end: datetime) -> dict | None:
    endpoint = WL_EP if kind == "wl" else RF_EP
    params = {
        "station": station,
        "from": start.strftime("%d/%m/%Y %H:%M"),
        "to": end.strftime("%d/%m/%Y %H:%M"),
        # The portal accepts this but ignores it; readings always come at
        # 5-minute spacing. Resampling happens in build().
        "datafreq": "5",
    }
    if kind == "rf":
        params["extra"] = ""
    return get_json(sess, endpoint, params,
                    referer="https://publicinfobanjir.water.gov.my/wl-graph/")


def months(start: str, end: str) -> list[tuple[datetime, datetime]]:
    """Inclusive list of (month_start, next_month_start) pairs."""
    cur = datetime.strptime(start, "%Y-%m")
    last = datetime.strptime(end, "%Y-%m")
    out = []
    while cur <= last:
        nxt = datetime(cur.year + (cur.month == 12),
                       1 if cur.month == 12 else cur.month + 1, 1)
        out.append((cur, nxt))
        cur = nxt
    return out


def cache_path(station: str, kind: str, tag: str) -> Path:
    return RAW / station.strip("_") / kind / f"{tag}.json"


def collect_history(stations: list[str], start: str, end: str,
                    refetch: bool = False) -> None:
    sess = session()
    for station in stations:
        meta = STATIONS[station]
        for kind in ("wl", "rf"):
            if not meta[kind]:
                continue
            print(f"\n{meta['name']} [{station}] - {kind}")
            for m_start, m_end in months(start, end):
                tag = m_start.strftime("%Y-%m")
                path = cache_path(station, kind, tag)
                if path.exists() and not refetch:
                    print(f"  {tag} cached")
                    continue
                print(f"  {tag} fetching...", end=" ", flush=True)
                payload = fetch_jps(sess, kind, station, m_start, m_end)
                polite_sleep()
                if payload is None:
                    print("unavailable")
                    continue
                values = payload.get("values") or []
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(payload), encoding="utf-8")
                print(f"{len(values)} rows")


# --------------------------------------------------------------------------
# Open-Meteo
# --------------------------------------------------------------------------

def om_cache(kind: str, tag: str) -> Path:
    return RAW / "openmeteo" / f"{kind}_{tag}.json"


def collect_weather(start: str, end: str, refetch: bool = False) -> None:
    """ERA5 rainfall and soil moisture, plus marine sea level, year by year."""
    sess = session()
    start_dt = datetime.strptime(start, "%Y-%m-%d")
    end_dt = datetime.strptime(end, "%Y-%m-%d")
    sea_from = datetime.strptime(SEA_LEVEL_FROM, "%Y-%m-%d")

    for year in range(start_dt.year, end_dt.year + 1):
        y_start = max(start_dt, datetime(year, 1, 1))
        y_end = min(end_dt, datetime(year, 12, 31))

        # ERA5 reanalysis: rainfall and soil moisture at the catchment.
        path = om_cache("era5", str(year))
        if path.exists() and not refetch:
            print(f"era5 {year} cached")
        else:
            print(f"era5 {year} fetching...", end=" ", flush=True)
            payload = get_json(sess, OM_ARCHIVE, {
                "latitude": CATCHMENT["lat"],
                "longitude": CATCHMENT["lon"],
                "hourly": "precipitation,soil_moisture_0_to_7cm,"
                          "et0_fao_evapotranspiration",
                "start_date": y_start.strftime("%Y-%m-%d"),
                "end_date": y_end.strftime("%Y-%m-%d"),
                "timezone": TZ,
            })
            polite_sleep()
            if payload and not payload.get("error"):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(payload), encoding="utf-8")
                n = len((payload.get("hourly") or {}).get("time") or [])
                print(f"{n} hours")
            else:
                print("unavailable")

        # Marine: sea level and waves offshore. Nothing before SEA_LEVEL_FROM.
        if y_end < sea_from:
            print(f"marine {year} skipped "
                  f"(sea level starts {SEA_LEVEL_FROM})")
            continue

        m_start = max(y_start, sea_from)
        path = om_cache("marine", str(year))
        if path.exists() and not refetch:
            print(f"marine {year} cached")
            continue
        print(f"marine {year} fetching...", end=" ", flush=True)
        payload = get_json(sess, OM_MARINE, {
            "latitude": OFFSHORE["lat"],
            "longitude": OFFSHORE["lon"],
            "hourly": "sea_level_height_msl,wave_height",
            "start_date": m_start.strftime("%Y-%m-%d"),
            "end_date": y_end.strftime("%Y-%m-%d"),
            "timezone": TZ,
        })
        polite_sleep()
        if payload and not payload.get("error"):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(payload), encoding="utf-8")
            hourly = payload.get("hourly") or {}
            vals = hourly.get("sea_level_height_msl") or []
            present = sum(1 for v in vals if v is not None)
            print(f"{present}/{len(vals)} hours with sea level")
        else:
            print("unavailable")


def collect_weather_live(days: int, weather: bool = True) -> None:
    """Recent + forecast tide for inference, plus weather unless weather=False
    (the LSTM only uses the tide; the CLI `live` command still gets both)."""
    sess = session()

    if weather:
        payload = get_json(sess, OM_FORECAST, {
            "latitude": CATCHMENT["lat"],
            "longitude": CATCHMENT["lon"],
            "hourly": "precipitation,soil_moisture_0_to_7cm,"
                      "et0_fao_evapotranspiration",
            "past_days": days,
            "forecast_days": 3,
            "timezone": TZ,
        })
        polite_sleep()
        if payload and not payload.get("error"):
            path = om_cache("forecast", "live")
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(payload), encoding="utf-8")
            n = len((payload.get("hourly") or {}).get("time") or [])
            print(f"weather forecast: {n} hours -> {path}")

    payload = get_json(sess, OM_MARINE, {
        "latitude": OFFSHORE["lat"],
        "longitude": OFFSHORE["lon"],
        "hourly": "sea_level_height_msl,wave_height",
        "past_days": days,
        "forecast_days": 3,
        "timezone": TZ,
    })
    polite_sleep()
    if payload and not payload.get("error"):
        path = om_cache("marine", "live")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(payload), encoding="utf-8")
        n = len((payload.get("hourly") or {}).get("time") or [])
        print(f"marine forecast: {n} hours -> {path}")


def collect_live(stations: list[str], days: int,
                 series: set[tuple[str, str]] | None = None,
                 weather: bool = True) -> None:
    """Fetch the most recent window from every source. Overwrites each run.

    series: only fetch these (station, "wl"|"rf") pairs, so a caller that
    needs a few series does not make extra JPS requests.
    weather: also fetch the Open-Meteo weather forecast (tide is always fetched).
    """
    sess = session()
    # JPS expects Malaysian local time, whatever the laptop's time zone is.
    end = datetime.now(MYT).replace(tzinfo=None)
    start = end - timedelta(days=days)
    for station in stations:
        meta = STATIONS[station]
        for kind in ("wl", "rf"):
            if not meta[kind] or (series is not None and (station, kind) not in series):
                continue
            payload = fetch_jps(sess, kind, station, start, end)
            polite_sleep()
            if payload is None:
                print(f"{station} {kind}: unavailable")
                continue
            path = cache_path(station, kind, "live")
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(payload), encoding="utf-8")
            n = len(payload.get("values") or [])
            print(f"{station} {kind}: {n} rows -> {path}")
    collect_weather_live(days, weather=weather)


# --------------------------------------------------------------------------
# Build
# --------------------------------------------------------------------------

def to_frame(station: str, kind: str, live: bool = False):
    """Load every cached month for one station/series into a DataFrame.
    live=True loads only the latest `live` fetch (used by model/predict.py)."""
    import pandas as pd

    folder = cache_path(station, kind, "x").parent
    if not folder.exists():
        return None

    rows = []
    for path in sorted(folder.glob("*.json")):
        if (path.stem == "live") != live:
            continue
        payload = json.loads(path.read_text(encoding="utf-8"))
        rows.extend(payload.get("values") or [])
    if not rows:
        return None

    df = pd.DataFrame(rows)
    df["dt"] = pd.to_datetime(df["dt"], format="%d/%m/%Y %H:%M",
                              errors="coerce")
    df = df.dropna(subset=["dt"]).drop_duplicates("dt").set_index("dt")
    df = df.sort_index()

    if kind == "wl":
        keep = [c for c in ("raw", "clean", "ecm", "final") if c in df]
        out = df[keep].apply(pd.to_numeric, errors="coerce")
        out = out.mask((out <= MISSING) | out.isin(MISSING_CODES))
        if "severity" in df:
            out["severity"] = df["severity"]
    else:
        # `clean` is the per-interval increment. cdaily / cyearly are running
        # totals - do not feed those to the model, they leak the future.
        keep = [c for c in ("raw", "clean", "chourly", "c15min") if c in df]
        out = df[keep].apply(pd.to_numeric, errors="coerce")
        out = out.mask((out <= MISSING) | out.isin(MISSING_CODES))

    return out


def om_frame(kind: str, live: bool = False):
    """Load cached Open-Meteo responses into an hourly DataFrame.
    live=True loads only `<kind>_live.json` (recent past + forecast)."""
    import pandas as pd

    folder = RAW / "openmeteo"
    if not folder.exists():
        return None

    frames = []
    for path in sorted(folder.glob(f"{kind}_*.json")):
        if path.stem.endswith("_live") != live:
            continue
        hourly = (json.loads(path.read_text(encoding="utf-8"))
                  .get("hourly") or {})
        if not hourly.get("time"):
            continue
        df = pd.DataFrame(hourly)
        df["time"] = pd.to_datetime(df["time"], errors="coerce")
        frames.append(df.dropna(subset=["time"]).set_index("time"))

    if not frames:
        return None
    out = pd.concat(frames).sort_index()
    return out[~out.index.duplicated(keep="last")]


def qc_water_level(s):
    """Mask out-of-range, stuck (flat-line) and spike readings.

    Returns (cleaned series, flag series). Flags: "" ok, "range", "flat",
    "spike". Checks run in that order; each only looks at what survived the
    previous one.
    """
    import numpy as np
    import pandas as pd

    out = s.astype(float).copy()
    flag = pd.Series("", index=s.index, dtype=object)

    lo, hi = WL_RANGE_M
    bad = out.notna() & ((out < lo) | (out > hi))
    flag[bad], out[bad] = "range", np.nan

    # Flat lines: runs of identical consecutive valid readings (gaps inside a
    # run do not break it - a stuck sensor that drops out is still stuck).
    v = out.dropna()
    if not v.empty:
        run = (v != v.shift()).cumsum()
        times = v.index.to_series()
        span = times.groupby(run).transform("max") - times.groupby(run).transform("min")
        stuck = v.index[span >= pd.Timedelta(hours=WL_FLAT_HOURS)]
        flag[stuck], out[stuck] = "flat", np.nan

    med = out.rolling(WL_SPIKE_WINDOW, center=True, min_periods=3).median()
    bad = out.notna() & ((out - med).abs() > WL_SPIKE_M)
    flag[bad], out[bad] = "spike", np.nan
    return out, flag


def qc_rainfall(s):
    """Mask negative and impossibly large 5-minute rainfall increments."""
    import numpy as np
    import pandas as pd

    out = s.astype(float).copy()
    flag = pd.Series("", index=s.index, dtype=object)
    bad = out < 0
    flag[bad], out[bad] = "negative", np.nan
    bad = out > RF_MAX_5MIN_MM
    flag[bad], out[bad] = "spike", np.nan
    return out, flag


def to_hourly(s, kind: str):
    """Stage is a level (hourly mean); rainfall is a depth (hourly sum).
    Hours with too few valid readings become NaN rather than a biased value."""
    g = s.resample("1h")
    n = g.count()
    if kind == "wl":
        return g.mean().where(n >= WL_MIN_PER_HOUR)
    return g.sum(min_count=1).where(n >= RF_MIN_PER_HOUR)


def build(qc: bool = True) -> None:
    """Write per-station CSVs and one merged hourly table."""
    import pandas as pd

    CSV.mkdir(parents=True, exist_ok=True)
    merged = []
    qc_rows = []

    for station, meta in STATIONS.items():
        for kind in ("wl", "rf"):
            if not meta[kind]:
                continue
            df = to_frame(station, kind)
            if df is None or df.empty:
                continue

            slug = station.strip("_")
            col = f"{kind}_{slug}"
            series = df["clean"]
            if qc:
                cleaned, flag = (qc_water_level(series) if kind == "wl"
                                 else qc_rainfall(series))
                df["clean_qc"], df["qc_flag"] = cleaned, flag
                valid = int(series.notna().sum())
                counts = flag[flag != ""].value_counts()
                qc_rows.append((col, valid, counts))
                series = cleaned

            out_path = CSV / f"{slug}_{kind}.csv"
            df.to_csv(out_path)
            span = f"{df.index.min():%Y-%m-%d} to {df.index.max():%Y-%m-%d}"
            filled = series.notna().mean()
            print(f"{out_path}  {len(df):>7} rows  {span}  "
                  f"{filled:.0%} usable")

            merged.append(to_hourly(series, kind).rename(col).to_frame())

    if qc_rows:
        print("\nQC: 5-minute readings removed (share of valid readings)")
        for col, valid, counts in qc_rows:
            total = int(counts.sum())
            detail = ", ".join(f"{k} {v}" for k, v in counts.items()) or "-"
            share = total / valid if valid else 0
            print(f"  {col:<24} {total:>7} ({share:5.1%})  {detail}")
        print()
    elif not qc:
        print("\nQC skipped (--no-qc): table contains raw `clean` values.\n")

    era5 = om_frame("era5")
    if era5 is not None:
        era5 = era5.rename(columns={
            "precipitation": "era5_rain_mm",
            "soil_moisture_0_to_7cm": "era5_soil_m3m3",
            "et0_fao_evapotranspiration": "era5_et0_mm",
        })
        era5.to_csv(CSV / "openmeteo_era5.csv")
        print(f"{CSV / 'openmeteo_era5.csv'}  {len(era5)} hours")
        merged.append(era5)

    marine = om_frame("marine")
    if marine is not None:
        marine = marine.rename(columns={
            "sea_level_height_msl": "tide_m",
            "wave_height": "wave_m",
        })
        marine.to_csv(CSV / "openmeteo_marine.csv")
        print(f"{CSV / 'openmeteo_marine.csv'}  {len(marine)} hours")
        merged.append(marine)

    if not merged:
        print("Nothing to build - run `history` and `weather` first.")
        return

    table = pd.concat(merged, axis=1, sort=True)
    out_path = DATA / "floodsense_hourly.csv"
    table.to_csv(out_path)
    print(f"\n{out_path}  {len(table)} hourly rows, "
          f"{len(table.columns)} columns")
    print(f"  {table.index.min()} to {table.index.max()}")
    print("\nMissing per column:")
    for col, frac in table.isna().mean().items():
        print(f"  {col:<28} {frac:.1%} missing")


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_hist = sub.add_parser("history", help="download JPS gauge data")
    p_hist.add_argument("--start", default="2021-01", help="YYYY-MM")
    p_hist.add_argument("--end", default="2024-12", help="YYYY-MM")
    p_hist.add_argument("--stations", nargs="*", default=None)
    p_hist.add_argument("--refetch", action="store_true",
                        help="ignore the cache")

    p_wx = sub.add_parser("weather",
                          help="download Open-Meteo reanalysis and tide")
    p_wx.add_argument("--start", default="2021-01-01", help="YYYY-MM-DD")
    p_wx.add_argument("--end", default="2024-12-31", help="YYYY-MM-DD")
    p_wx.add_argument("--refetch", action="store_true")

    p_live = sub.add_parser("live", help="download the latest readings")
    p_live.add_argument("--days", type=int, default=3)
    p_live.add_argument("--stations", nargs="*", default=None)

    p_build = sub.add_parser("build", help="write CSVs from the cache")
    p_build.add_argument("--no-qc", action="store_true",
                         help="skip quality control (for comparison only)")
    sub.add_parser("stations", help="list the known stations")

    args = parser.parse_args()

    if args.cmd == "stations":
        for sid, meta in STATIONS.items():
            series = "+".join(k for k in ("wl", "rf") if meta[k])
            print(f"{sid:<18} {series:<6} {meta['name']}")
            print(f"{'':<18} {'':<6} {meta['note']}")
        return

    if args.cmd == "build":
        build(qc=not args.no_qc)
        return

    if args.cmd == "weather":
        collect_weather(args.start, args.end, args.refetch)
        print("\nNow run:  python floodsense_collect.py build")
        return

    stations = args.stations or list(STATIONS)
    unknown = [s for s in stations if s not in STATIONS]
    if unknown:
        parser.error(f"unknown station(s): {', '.join(unknown)}")

    if args.cmd == "history":
        collect_history(stations, args.start, args.end, args.refetch)
        print("\nNow run:  python floodsense_collect.py weather")
    else:
        collect_live(stations, args.days)


if __name__ == "__main__":
    main()


# --------------------------------------------------------------------------
# TIDE NOTE
# --------------------------------------------------------------------------
#
# Open-Meteo's sea level series starts around December 2022, so it does not
# cover 2021 or most of 2022. Three ways to handle that:
#
#   1. Train on December 2022 - December 2024 only. That still covers two
#      full northeast monsoon seasons, which may be enough.
#
#   2. Reconstruct the astronomical tide for the missing years. Tide is
#      largely predictable from harmonic constituents, so you can fit them
#      to the 2022-2024 data and hindcast backwards:
#
#          pip install utide
#          # fit on the observed sea level, then reconstruct 2021-2022
#
#      This gives you the astronomical component but not storm surge, so
#      label the reconstructed values as such in your methodology.
#
#   3. Ask for tide gauge records. The National Hydrographic Centre
#      (Jabatan Ukur dan Pemetaan Malaysia) publishes tide tables for
#      Malaysian ports. Check what Kuala Terengganu records they can share.
#
# Whichever you pick, state it in the methodology chapter - a reviewer will
# ask why the tide series is shorter than the river series.
