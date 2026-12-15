"""Checks for the missing-value codes and QC rules the model depends on.

    cd pipeline
    python test_qc.py        # or: pytest test_qc.py
"""

import json
import tempfile
from pathlib import Path

import pandas as pd

import floodsense_collect as C


def test_missing_codes_become_nan():
    rows = [{"dt": f"01/12/2024 00:{m:02d}", "clean": v}
            for m, v in [(0, 1.20), (5, -9999), (10, -99.99), (15, 1.25)]]
    with tempfile.TemporaryDirectory() as tmp:
        old, C.RAW = C.RAW, Path(tmp)
        try:
            path = C.cache_path("_TKTG0002", "wl", "2024-12")
            path.parent.mkdir(parents=True)
            path.write_text(json.dumps({"values": rows}), encoding="utf-8")
            clean = C.to_frame("_TKTG0002", "wl")["clean"]
        finally:
            C.RAW = old
    assert clean.isna().tolist() == [False, True, True, False]


def test_water_level_qc_flags():
    idx = pd.date_range("2024-12-01", periods=12 * 12, freq="5min")  # 12 h
    s = pd.Series([1.0 + 0.01 * (i % 7) for i in range(len(idx))], index=idx)
    s.iloc[10] = 9.0                       # out of range
    s.iloc[30] = s.iloc[30] + 2.0          # spike
    s.iloc[-80:] = 0.47                    # stuck for 80 x 5 min > 6 h
    out, flag = C.qc_water_level(s)
    assert flag.iloc[10] == "range"
    assert flag.iloc[30] == "spike"
    assert (flag.iloc[-80:] == "flat").all()
    assert out[flag != ""].isna().all() and out[flag == ""].notna().all()


def test_rainfall_qc_flags():
    s = pd.Series([0.5, -9601.0, 40.0, 0.0],
                  index=pd.date_range("2024-12-01", periods=4, freq="5min"))
    out, flag = C.qc_rainfall(s)
    assert flag.tolist() == ["", "negative", "spike", ""]
    assert out.isna().tolist() == [False, True, True, False]


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn()
            print("ok", name)
