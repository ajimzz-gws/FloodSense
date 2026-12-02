"""
Feature engineering shared by training (train.py) and live prediction
(predict.py). Both MUST go through build_features() so the model never sees
data prepared differently from how it was trained (train/serve skew).

Input: an hourly DataFrame with the column names produced by
pipeline/floodsense_collect.py build (wl_TKTG0002, rf_..., tide_m).
"""

from __future__ import annotations

import json
from dataclasses import dataclass, asdict
from pathlib import Path

import numpy as np
import pandas as pd

# --------------------------------------------------------------------------
# Station and features
# --------------------------------------------------------------------------

STATION_ID = "_TKTG0002"
STATION_NAME = "Bukit Tumbuh (F1)"
TARGET = "wl_TKTG0002"

# JPS thresholds for Bukit Tumbuh (m): normal / alert / warning / danger.
THRESHOLDS = {"normal": 0.5, "alert": 1.6, "warning": 2.0, "danger": 2.5}

# Rain gauges averaged into one "catchment rain" series. Averaging the gauges
# that report keeps the series 93% complete (Dec 2022 - Dec 2024) even though
# each gauge alone has gaps. ERA5 is deliberately NOT used: it is not
# available live, and forecast-model rain is biased against it (CLAUDE.md).
RAIN_GAUGES = ["rf_TKTG0002", "rf_5331048_TKTG0004", "rf_TOKADIS", "rf_5331010"]

LOOKBACK_H = 48     # input sequence length (literature: 48 h)
HORIZON_H = 12      # predict t+1 .. t+12
GAP_FILL_H = 3      # linearly fill gaps up to this many hours inside a series

# Per-hour inputs to the LSTM, in this order.
PAST_FEATURES = [
    "wl",          # Bukit Tumbuh water level (m)
    "wl_diff",     # change since previous hour (m)
    "rain",        # catchment rain this hour (mm)
    "rain_24h",    # rain over the last 24 h (mm) - wetness proxy
    "rain_72h",    # rain over the last 72 h (mm) - soil wetness proxy
    "tide",        # sea level offshore (m)
    "hour_sin", "hour_cos",
]
# Known future inputs: the tide for t+1..t+12 (astronomical, forecastable).
FUTURE_FEATURES = ["tide"]


# --------------------------------------------------------------------------
# Hourly frame -> feature frame
# --------------------------------------------------------------------------

def build_features(hourly: pd.DataFrame, extend_edges: bool = False) -> pd.DataFrame:
    """Turn the hourly table into model features (one row per hour).

    extend_edges: live mode. Also carries the last valid value forward up to
    GAP_FILL_H hours, because the newest JPS hour is often not in yet.
    """
    idx = pd.date_range(hourly.index.min().floor("h"),
                        hourly.index.max().floor("h"), freq="1h")
    h = hourly.reindex(idx)

    def fill(s: pd.Series) -> pd.Series:
        s = s.interpolate(limit=GAP_FILL_H, limit_area="inside")
        if extend_edges:
            s = s.ffill(limit=GAP_FILL_H)
        return s

    gauges = [c for c in RAIN_GAUGES if c in h]
    rain = h[gauges].mean(axis=1) if gauges else pd.Series(np.nan, index=idx)

    f = pd.DataFrame(index=idx)
    f["wl"] = fill(h[TARGET])
    f["wl_diff"] = f["wl"].diff()
    f["rain"] = fill(rain)
    f["rain_24h"] = f["rain"].rolling(24, min_periods=18).sum()
    f["rain_72h"] = f["rain"].rolling(72, min_periods=54).sum()
    f["tide"] = fill(h["tide_m"]) if "tide_m" in h else np.nan
    hours = idx.hour + idx.minute / 60
    f["hour_sin"] = np.sin(2 * np.pi * hours / 24)
    f["hour_cos"] = np.cos(2 * np.pi * hours / 24)
    return f


# --------------------------------------------------------------------------
# Windows
# --------------------------------------------------------------------------

def make_windows(f: pd.DataFrame, with_target: bool = True):
    """Slice the feature frame into model samples.

    Each sample is anchored at hour t (the last observed hour):
      past   = PAST_FEATURES for t-47 .. t        -> (LOOKBACK_H, n_past)
      future = FUTURE_FEATURES for t+1 .. t+12    -> (HORIZON_H, n_future)
      y      = wl(t+k) - wl(t), k = 1..12         -> (HORIZON_H,)
    Only windows with no missing values are kept.
    Returns past, future, y (or None), anchor times, wl at t.
    """
    past_all = f[PAST_FEATURES].to_numpy(dtype=np.float32)
    fut_all = f[FUTURE_FEATURES].to_numpy(dtype=np.float32)
    wl = f["wl"].to_numpy(dtype=np.float32)
    n = len(f)

    P, F, Y, T, W = [], [], [], [], []
    last = n - HORIZON_H if with_target else n - HORIZON_H
    for t in range(LOOKBACK_H - 1, last):
        p = past_all[t - LOOKBACK_H + 1: t + 1]
        fu = fut_all[t + 1: t + 1 + HORIZON_H]
        if np.isnan(p).any() or np.isnan(fu).any():
            continue
        if with_target:
            y = wl[t + 1: t + 1 + HORIZON_H] - wl[t]
            if np.isnan(y).any():
                continue
            Y.append(y)
        P.append(p)
        F.append(fu)
        T.append(f.index[t])
        W.append(wl[t])

    if not P:
        return None
    past = np.stack(P)
    future = np.stack(F)
    y = np.stack(Y) if with_target else None
    return past, future, y, pd.DatetimeIndex(T), np.asarray(W, dtype=np.float32)


# --------------------------------------------------------------------------
# Scaling (fitted on the training split only, saved with the model)
# --------------------------------------------------------------------------

@dataclass
class Scaler:
    past_mean: list
    past_std: list
    fut_mean: list
    fut_std: list
    y_std: float

    @classmethod
    def fit(cls, past, future, y) -> "Scaler":
        flat = past.reshape(-1, past.shape[-1])
        fflat = future.reshape(-1, future.shape[-1])
        return cls(
            past_mean=flat.mean(0).tolist(),
            past_std=(flat.std(0) + 1e-6).tolist(),
            fut_mean=fflat.mean(0).tolist(),
            fut_std=(fflat.std(0) + 1e-6).tolist(),
            y_std=float(y.std() + 1e-6),
        )

    def transform(self, past, future):
        p = (past - np.asarray(self.past_mean, np.float32)) / np.asarray(self.past_std, np.float32)
        fu = (future - np.asarray(self.fut_mean, np.float32)) / np.asarray(self.fut_std, np.float32)
        return p.astype(np.float32), fu.astype(np.float32)

    def to_dict(self) -> dict:
        return asdict(self)


def level_label(metres: float) -> str:
    """Map a level to the JPS stage name used by the app."""
    if metres >= THRESHOLDS["danger"]:
        return "danger"
    if metres >= THRESHOLDS["warning"]:
        return "warning"
    if metres >= THRESHOLDS["alert"]:
        return "alert"
    return "normal"


def save_json(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2, default=str), encoding="utf-8")
