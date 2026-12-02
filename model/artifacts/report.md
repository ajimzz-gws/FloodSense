# FloodSense LSTM - test results

- Station: Bukit Tumbuh (F1) (`_TKTG0002`), target `wl_TKTG0002`
- Model version: `lstm-bt-20261202-1024` (trained 2026-12-02T10:24:56+00:00)
- Inputs: past 48 h of wl, wl_diff, rain, rain_24h, rain_72h, tide, hour_sin, hour_cos; future 12 h of tide
- Output: level change for t+1..t+12 h
- Split by time: train to 2024-03-31 (6351 windows), validate 2024-04-04..2024-11-12 (3555), test from 2024-11-16 (1018)
- Loss: MSE, windows reaching alert level weighted x10, warning level x40
- Best epoch 47 of 59, training time 101 s on CPU

## Accuracy on the test period (Nov-Dec 2024 flood season)

Baselines: *Persistence* = the level stays as it is now. *Tide baseline* = the level now plus a linear response to the forecast change in tide, fitted on the training split; it shows how much skill comes from the tide alone.

| Lead | Method | RMSE (m) | MAE (m) | NSE | RMSE at alert+ (m) |
|---|---|---|---|---|---|
| 6h | LSTM | 0.094 | 0.067 | 0.972 | 0.194 |
| 6h | Tide baseline | 0.220 | 0.165 | 0.846 | 0.373 |
| 6h | Persistence | 0.696 | 0.572 | -0.540 | 1.100 |
| 12h | LSTM | 0.123 | 0.090 | 0.953 | 0.252 |
| 12h | Tide baseline | 0.258 | 0.203 | 0.794 | 0.377 |
| 12h | Persistence | 0.891 | 0.762 | -1.450 | 1.119 |

## Threshold detection on the test period

POD = share of observed exceedances that were forecast; FAR = share of forecast exceedances that did not happen; CSI = hits / (hits + misses + false alarms).

| Lead | Level | Method | Events | POD | FAR | CSI |
|---|---|---|---|---|---|---|
| 6h | alert | LSTM | 90 | 0.79 | 0.09 | 0.73 |
| 6h | alert | Tide baseline | 90 | 0.43 | 0.25 | 0.38 |
| 6h | alert | Persistence | 90 | 0.29 | 0.69 | 0.18 |
| 6h | warning | LSTM | 24 | 0.12 | 0.00 | 0.12 |
| 6h | warning | Tide baseline | 24 | 0.29 | 0.65 | 0.19 |
| 6h | warning | Persistence | 24 | 0.75 | 0.00 | 0.75 |
| 12h | alert | LSTM | 94 | 0.74 | 0.11 | 0.68 |
| 12h | alert | Tide baseline | 94 | 0.73 | 0.28 | 0.57 |
| 12h | alert | Persistence | 94 | 0.22 | 0.75 | 0.13 |
| 12h | warning | LSTM | 30 | 0.23 | 0.00 | 0.23 |
| 12h | warning | Tide baseline | 30 | 0.50 | 0.50 | 0.33 |
| 12h | warning | Persistence | 30 | 0.60 | 0.00 | 0.60 |

Peak hours (observed >= 1.6 m) in test: 6h: 90, 12h: 94
