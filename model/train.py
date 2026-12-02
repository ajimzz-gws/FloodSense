#!/usr/bin/env python3
"""
Train the FloodSense LSTM (Bukit Tumbuh water level, 1-12 h ahead).

    cd model
    python train.py

Reads  ../pipeline/data/floodsense_hourly.csv (run the pipeline's build first)
Writes artifacts/flood_lstm.pt    model weights + architecture
       artifacts/config.json      features, scaler, thresholds, split, metrics
       artifacts/report.md        metrics tables for the report
       artifacts/test_forecast.png observed vs forecast over the test period

Everything here is a methodology choice; the report should state the split,
the inputs, the loss weighting, and compare against persistence.
"""

from __future__ import annotations

import argparse
import time
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import pandas as pd
import torch
from torch import nn

import features as F
from net import FloodLSTM

HERE = Path(__file__).resolve().parent
DATA = HERE.parent / "pipeline" / "data" / "floodsense_hourly.csv"
ART = HERE / "artifacts"

# Tide data starts Dec 2022, so the usable record is Dec 2022 - Dec 2024.
# Split by time, never randomly (consecutive hours are highly correlated).
# Gaps of 3 days between splits so no 60 h window spans two splits.
DATA_FROM = "2022-11-28"           # 72 h lead-in for the rolling rain sums
TRAIN_END = "2024-03-31 23:00"     # flood seasons 2022/23 and 2023/24
VAL_START, VAL_END = "2024-04-04", "2024-11-12 23:00"
TEST_START = "2024-11-16"          # flood season 2024/25 (Nov-Dec 2024)

PEAK_WEIGHT = 10.0                 # weight for windows that reach alert level
WARNING_WEIGHT = 40.0             # weight for windows that reach warning level
SEED = 42


def split(T: pd.DatetimeIndex):
    tr = T <= pd.Timestamp(TRAIN_END)
    va = (T >= pd.Timestamp(VAL_START)) & (T <= pd.Timestamp(VAL_END))
    te = T >= pd.Timestamp(TEST_START)
    return tr, va, te


def weights(wl_t, y, peak_w, warn_w):
    """Up-weight windows whose future reaches alert / warning level (flood peaks
    are rare: warning-level hours are a fraction of a percent of the record)."""
    future_level = wl_t[:, None] + y
    w = np.ones(len(y), dtype=np.float32)
    w[(future_level >= F.THRESHOLDS["alert"]).any(axis=1)] = peak_w
    w[(future_level >= F.THRESHOLDS["warning"]).any(axis=1)] = warn_w
    return w


def run_epoch(model, batches, opt=None):
    total, n = 0.0, 0
    model.train(opt is not None)
    for p, fu, y, w in batches:
        with torch.set_grad_enabled(opt is not None):
            pred = model(p, fu)
            loss = ((pred - y) ** 2).mean(dim=1).mul(w).sum() / w.sum()
            if opt is not None:
                opt.zero_grad()
                loss.backward()
                nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
        total += loss.item() * len(y)
        n += len(y)
    return total / max(n, 1)


def batches(p, fu, y, w, size, shuffle, rng):
    idx = rng.permutation(len(y)) if shuffle else np.arange(len(y))
    for i in range(0, len(idx), size):
        j = idx[i:i + size]
        yield (torch.from_numpy(p[j]), torch.from_numpy(fu[j]),
               torch.from_numpy(y[j]), torch.from_numpy(w[j]))


# --------------------------------------------------------------------------
# Metrics
# --------------------------------------------------------------------------

def nse(obs, sim):
    """Nash-Sutcliffe efficiency: 1 = perfect, 0 = no better than the mean."""
    return 1 - np.sum((obs - sim) ** 2) / np.sum((obs - obs.mean()) ** 2)


def contingency(obs, sim, level):
    """Detection of 'level reached' events: POD, FAR, CSI."""
    o, s = obs >= level, sim >= level
    hits, misses, fa = int((o & s).sum()), int((o & ~s).sum()), int((~o & s).sum())
    pod = hits / (hits + misses) if hits + misses else float("nan")
    far = fa / (hits + fa) if hits + fa else float("nan")
    csi = hits / (hits + misses + fa) if hits + misses + fa else float("nan")
    return dict(events=hits + misses, hits=hits, misses=misses, false_alarms=fa,
                pod=pod, far=far, csi=csi)


METHODS = (("model", "LSTM"), ("tide", "Tide baseline"), ("persistence", "Persistence"))


def fit_tide_baseline(wl_t, dtide, y):
    """Tide-aware baseline: level(t+k) = level(t) + a_k + b_k * (tide(t+k) - tide(t)).
    Fitted by least squares on the training split. Shows how much of the skill
    comes from knowing the tide alone, so the LSTM is judged fairly."""
    coefs = []
    for k in range(y.shape[1]):
        X = np.column_stack([np.ones(len(y)), dtide[:, k]])
        coefs.append(np.linalg.lstsq(X, y[:, k], rcond=None)[0])
    return np.array(coefs)              # (horizon, 2)


def tide_baseline(wl_t, dtide, coefs):
    return wl_t[:, None] + coefs[:, 0] + dtide * coefs[:, 1]


def evaluate(obs, sims, leads=(6, 12)):
    """sims: {"model": (n, H), "tide": (n, H), "persistence": (n, H)}"""
    out = {}
    for L in leads:
        k = L - 1
        o = obs[:, k]
        peak = o >= F.THRESHOLDS["alert"]
        row = {"peak_hours": int(peak.sum())}
        for name, _ in METHODS:
            m = sims[name][:, k]
            row[name] = dict(rmse=float(np.sqrt(np.mean((o - m) ** 2))),
                             mae=float(np.mean(np.abs(o - m))), nse=float(nse(o, m)))
            if peak.any():
                row[name]["rmse_peak"] = float(np.sqrt(np.mean((o[peak] - m[peak]) ** 2)))
            for lvl_name in ("alert", "warning"):
                row[f"{lvl_name}_{name}"] = contingency(o, m, F.THRESHOLDS[lvl_name])
        out[f"{L}h"] = row
    return out


def report_md(metrics, info) -> str:
    def f(x, d=3):
        return "-" if x is None or (isinstance(x, float) and np.isnan(x)) else f"{x:.{d}f}"

    lines = [
        "# FloodSense LSTM - test results",
        "",
        f"- Station: {F.STATION_NAME} (`{F.STATION_ID}`), target `{F.TARGET}`",
        f"- Model version: `{info['model_version']}` (trained {info['trained_at']})",
        f"- Inputs: past {F.LOOKBACK_H} h of {', '.join(F.PAST_FEATURES)}; "
        f"future {F.HORIZON_H} h of tide",
        f"- Output: level change for t+1..t+{F.HORIZON_H} h",
        f"- Split by time: train to {TRAIN_END[:10]} ({info['n_train']} windows), "
        f"validate {VAL_START}..{VAL_END[:10]} ({info['n_val']}), "
        f"test from {TEST_START} ({info['n_test']})",
        f"- Loss: MSE, windows reaching alert level weighted x{info['peak_weight']:g}, "
        f"warning level x{info['warning_weight']:g}",
        f"- Best epoch {info['best_epoch']} of {info['epochs_run']}, "
        f"training time {info['train_seconds']:.0f} s on CPU",
        "",
        "## Accuracy on the test period (Nov-Dec 2024 flood season)",
        "",
        "Baselines: *Persistence* = the level stays as it is now. *Tide baseline* = the level "
        "now plus a linear response to the forecast change in tide, fitted on the training "
        "split; it shows how much skill comes from the tide alone.",
        "",
        "| Lead | Method | RMSE (m) | MAE (m) | NSE | RMSE at alert+ (m) |",
        "|---|---|---|---|---|---|",
    ]
    for lead, r in metrics.items():
        for name, label in METHODS:
            m = r[name]
            lines.append(f"| {lead} | {label} | "
                         f"{f(m['rmse'])} | {f(m['mae'])} | {f(m['nse'])} | {f(m.get('rmse_peak'))} |")
    lines += [
        "",
        "## Threshold detection on the test period",
        "",
        "POD = share of observed exceedances that were forecast; FAR = share of forecast "
        "exceedances that did not happen; CSI = hits / (hits + misses + false alarms).",
        "",
        "| Lead | Level | Method | Events | POD | FAR | CSI |",
        "|---|---|---|---|---|---|---|",
    ]
    for lead, r in metrics.items():
        for lvl in ("alert", "warning"):
            for name, label in METHODS:
                c = r[f"{lvl}_{name}"]
                lines.append(f"| {lead} | {lvl} | {label} | "
                             f"{c['events']} | {f(c['pod'], 2)} | {f(c['far'], 2)} | {f(c['csi'], 2)} |")
    lines += ["", f"Peak hours (observed >= {F.THRESHOLDS['alert']} m) in test: "
              + ", ".join(f"{k}: {v['peak_hours']}" for k, v in metrics.items()), ""]
    return "\n".join(lines)


def plot(T, wl_t, obs, pred, path: Path):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not installed - skipping plot")
        return
    fig, axes = plt.subplots(2, 1, figsize=(13, 7), sharex=True)
    for ax, L in zip(axes, (6, 12)):
        k = L - 1
        valid = T + pd.Timedelta(hours=L)
        ax.plot(valid, obs[:, k], color="black", lw=1.2, label="Observed")
        ax.plot(valid, pred[:, k], color="#1565C0", lw=1.2, label=f"LSTM {L} h ahead")
        ax.plot(valid, wl_t, color="#9E9E9E", lw=0.8, ls="--", label=f"Persistence ({L} h)")
        for name, lvl, col in (("Alert", 1.6, "#F9A825"), ("Warning", 2.0, "#EF6C00"),
                               ("Danger", 2.5, "#C62828")):
            ax.axhline(lvl, color=col, lw=0.8, ls=":")
            ax.text(valid[0], lvl + 0.02, name, color=col, fontsize=8)
        ax.set_ylabel("Water level (m)")
        ax.set_title(f"{F.STATION_NAME}: {L} h ahead forecast, test period")
        ax.legend(loc="upper right", fontsize=8)
        ax.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(path, dpi=130)
    plt.close(fig)


# --------------------------------------------------------------------------

def main():
    ap = argparse.ArgumentParser(description="Train the FloodSense LSTM")
    ap.add_argument("--epochs", type=int, default=100)
    ap.add_argument("--patience", type=int, default=12)
    ap.add_argument("--batch", type=int, default=128)
    ap.add_argument("--lr", type=float, default=1e-3)
    ap.add_argument("--peak-weight", type=float, default=PEAK_WEIGHT)
    ap.add_argument("--warning-weight", type=float, default=WARNING_WEIGHT)
    ap.add_argument("--out", default=str(ART), help="artifact folder")
    args = ap.parse_args()

    torch.manual_seed(SEED)
    rng = np.random.default_rng(SEED)
    torch.set_num_threads(max(1, torch.get_num_threads()))

    hourly = pd.read_csv(DATA, index_col=0, parse_dates=True)
    hourly = hourly[hourly.index >= DATA_FROM]
    f = F.build_features(hourly)
    past, fut, y, T, wl_t = F.make_windows(f)
    tr, va, te = split(T)
    print(f"windows: {len(y)} total | train {tr.sum()} | val {va.sum()} | test {te.sum()}")

    scaler = F.Scaler.fit(past[tr], fut[tr], y[tr])
    P, FU = scaler.transform(past, fut)
    Ys = (y / scaler.y_std).astype(np.float32)
    W = weights(wl_t, y, args.peak_weight, args.warning_weight)

    model = FloodLSTM(n_past=P.shape[-1], n_future=FU.shape[-1], horizon=F.HORIZON_H)
    opt = torch.optim.Adam(model.parameters(), lr=args.lr, weight_decay=1e-5)
    sched = torch.optim.lr_scheduler.ReduceLROnPlateau(opt, factor=0.5, patience=4)

    best, best_state, best_epoch, wait = float("inf"), None, 0, 0
    t0 = time.time()
    for epoch in range(1, args.epochs + 1):
        tr_loss = run_epoch(model, batches(P[tr], FU[tr], Ys[tr], W[tr], args.batch, True, rng), opt)
        va_loss = run_epoch(model, batches(P[va], FU[va], Ys[va], W[va], 1024, False, rng))
        sched.step(va_loss)
        mark = ""
        if va_loss < best - 1e-5:
            best, best_epoch, wait = va_loss, epoch, 0
            best_state = {k: v.clone() for k, v in model.state_dict().items()}
            mark = " *"
        else:
            wait += 1
        print(f"epoch {epoch:3d}  train {tr_loss:.4f}  val {va_loss:.4f}{mark}")
        if wait >= args.patience:
            print(f"early stop (no val improvement for {args.patience} epochs)")
            break
    secs = time.time() - t0
    model.load_state_dict(best_state)
    model.eval()

    with torch.no_grad():
        pred_s = model(torch.from_numpy(P[te]), torch.from_numpy(FU[te])).numpy()
    pred = wl_t[te, None] + pred_s * scaler.y_std
    obs = wl_t[te, None] + y[te]
    tide_i = F.PAST_FEATURES.index("tide")
    dtide = fut[:, :, F.FUTURE_FEATURES.index("tide")] - past[:, -1, tide_i][:, None]
    coefs = fit_tide_baseline(wl_t[tr], dtide[tr], y[tr])
    metrics = evaluate(obs, {
        "model": pred,
        "tide": tide_baseline(wl_t[te], dtide[te], coefs),
        "persistence": np.repeat(wl_t[te, None], F.HORIZON_H, axis=1),
    })

    now = datetime.now(timezone.utc)
    version = f"lstm-bt-{now:%Y%m%d-%H%M}"
    info = dict(
        model_version=version, trained_at=now.isoformat(timespec="seconds"),
        n_train=int(tr.sum()), n_val=int(va.sum()), n_test=int(te.sum()),
        best_epoch=best_epoch, epochs_run=epoch, train_seconds=secs,
        peak_weight=args.peak_weight, warning_weight=args.warning_weight,
    )

    art = Path(args.out)
    art.mkdir(parents=True, exist_ok=True)
    torch.save({"state_dict": model.state_dict(), "config": model.config}, art / "flood_lstm.pt")
    F.save_json(art / "config.json", {
        **info,
        "station_id": F.STATION_ID, "station_name": F.STATION_NAME, "target": F.TARGET,
        "thresholds": F.THRESHOLDS, "lookback_h": F.LOOKBACK_H, "horizon_h": F.HORIZON_H,
        "past_features": F.PAST_FEATURES, "future_features": F.FUTURE_FEATURES,
        "rain_gauges": F.RAIN_GAUGES,
        "split": {"train_end": TRAIN_END, "val": [VAL_START, VAL_END], "test_start": TEST_START},
        "scaler": scaler.to_dict(), "peak_weight": args.peak_weight,
        "warning_weight": args.warning_weight, "seed": SEED,
        "test_metrics": metrics,
    })
    (art / "report.md").write_text(report_md(metrics, info), encoding="utf-8")
    plot(T[te], wl_t[te], obs, pred, art / "test_forecast.png")

    print(f"\nsaved {version} -> {ART}")
    for lead, r in metrics.items():
        m, t, p = r["model"], r["tide"], r["persistence"]
        print(f"  {lead}: RMSE  LSTM {m['rmse']:.3f} | tide {t['rmse']:.3f} | persist {p['rmse']:.3f} m   "
              f"peak RMSE  {m['rmse_peak']:.3f} | {t['rmse_peak']:.3f} | {p['rmse_peak']:.3f}   "
              f"alert CSI  {r['alert_model']['csi']:.2f} | {r['alert_tide']['csi']:.2f} | "
              f"{r['alert_persistence']['csi']:.2f}   warning POD {r['warning_model']['pod']:.2f}")


if __name__ == "__main__":
    main()
