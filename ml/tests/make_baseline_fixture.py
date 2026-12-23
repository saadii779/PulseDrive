"""Builds the shared baseline fixture: the phone learns each car's normal itself, so
its windows, fitted models, choice of model and scores must equal this pipeline's
(app/test/health/baseline_parity_test.dart).

Run `python tests/make_baseline_fixture.py` from ml/ to rewrite the file after a
deliberate change to the windows, targets, models or scoring.
"""
from __future__ import annotations

import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from pulsedrive_ml.cars import CarConfig
from pulsedrive_ml.context import driving_state
from pulsedrive_ml.models import CellMedianModel, RidgeModel
from pulsedrive_ml.score import calibrate, robust_sigma, score_frame
from pulsedrive_ml.selection import freeze, select_model
from pulsedrive_ml.targets import TARGETS, prepare, usable
from pulsedrive_ml.trip_checks import distance_km, fuel_l_per_100km
from pulsedrive_ml.weather import attach_ambient
from pulsedrive_ml.windows import build_windows
from synth import make_trip

FIXTURE = Path(__file__).parent / "fixtures" / "baseline_cases.json"
T0 = datetime(2026, 12, 1, 3, 0, tzinfo=timezone.utc)
COLUMNS = ["rpm", "speed", "load", "throttle", "coolant", "shortTrim", "longTrim",
           "maf", "intake", "batteryVoltage"]
KEYS = ("coolant", "charging", "trim", "idle")


def _num(value, digits=6):
    return None if value is None or pd.isna(value) else round(float(value), digits)


def _ms(times: pd.Series) -> list[int]:
    return [int(t.value // 1_000_000) for t in times]


def raw_case() -> dict:
    """Readings with a sensor error, a spike, missing values, a gap and AC taps."""
    rec = make_trip(T0, 5, seed=7, ambient=31, ac="unknown", with_maf=False)
    samples = rec.samples.copy()
    samples["value"] = samples["value"].round(3)
    at = (samples["time"] - samples["time"].min()).dt.total_seconds()
    gap = (at > 101) & (at < 118)
    samples = samples[~gap].reset_index(drop=True)
    at = at[~gap].reset_index(drop=True)
    coolant = samples.index[samples["name"] == "coolant"]
    samples.loc[coolant[20], "value"] = -40.0
    speed = samples.index[samples["name"] == "speed"]
    samples.loc[speed[60], "value"] = 240.0
    lost = samples.index[(samples["name"] == "ambient") & (at < 30)]
    samples.loc[lost, "value"] = np.nan
    samples.loc[lost, "quality"] = "noData"
    start = samples["time"].min()
    events = pd.DataFrame(
        [{"time": start + pd.Timedelta(seconds=s), "type": t, "value": v}
         for s, t, v in ((42, "ac", "on"), (101, "gap_start", None),
                         (118, "gap_end", None), (200, "ac", "off"))])
    rec.samples, rec.events = samples, events
    windows = attach_ambient(build_windows(rec), rec, CarConfig("Civic", ""), None)
    windows["state"] = driving_state(windows)
    names = [c for c in COLUMNS if c in windows]
    return {
        "samples": [[ms, n, _num(v, 3), q] for ms, n, v, q in zip(
            _ms(samples["time"]), samples["name"], samples["value"], samples["quality"])],
        "events": [[ms, e.type, None if pd.isna(e.value) else e.value] for ms, e in zip(_ms(events["time"]),
                                                          events.itertuples())],
        "columns": names,
        "windows": [{
            "start": ms, "values": [_num(getattr(w, n), 9) for n in names], "ac": w.ac,
            "closed": _num(w.closed_loop), "running": bool(w.running),
            "since": _num(w.t_since_start_s), "ambient": _num(w.ambient_c, 9),
            "state": w.state,
        } for ms, w in zip(_ms(windows["start"]), windows.itertuples())],
    }


def frame() -> pd.DataFrame:
    parts = []
    for day in range(4):
        for k in range(2):
            rec = make_trip(T0 + timedelta(days=day, hours=5 * k), 16, seed=day * 10 + k,
                            ambient=24 + 3 * k - day % 2, ac="on" if k else "off")
            w = build_windows(rec)
            w = attach_ambient(w, rec, CarConfig("Civic", ""), None)
            w[COLUMNS] = w[COLUMNS].round(4)
            w["state"] = driving_state(w)
            parts.append(w)
    return prepare(pd.concat(parts, ignore_index=True))


def build() -> dict:
    data = frame()
    trips = []
    for trip_id, t in data.groupby("trip_id", sort=False):
        trips.append({
            "id": trip_id, "day": str(t["day"].iloc[0]), "start": _ms(t["start"])[0],
            "km": _num(distance_km(t), 9), "l_per_100km": _num(fuel_l_per_100km(t), 9),
            "windows": [[(ms - _ms(t["start"])[0]) // 1000,
                         *(_num(getattr(w, c), 4) for c in COLUMNS), w.ac,
                         _num(w.closed_loop), bool(w.running), _num(w.t_since_start_s),
                         _num(w.ambient_c), w.state]
                        for ms, w in zip(_ms(t["start"]), t.itertuples())],
        })
    targets = {}
    for key in KEYS:
        target = TARGETS[key]
        used = usable(data, target)
        chosen = {}
        for model in (RidgeModel(), CellMedianModel()):
            model.fit(used, target)
            predicted = model.predict(used)
            chosen[model.name] = {
                "json": model.to_json(),
                "predicted": [_num(p, 9) for p in predicted[::25]],
            }
        selection = select_model(data, target)
        phone = [s for s in selection.scores if s["name"] in chosen]
        selection.winner = min(phone, key=lambda s: s["mae"])["name"]
        frozen = freeze(data, target, selection, "Civic")
        scored = score_frame(data, target, frozen)
        targets[key] = {
            "windows": len(used), "models": chosen,
            "mae": {s["name"]: s["mae"] for s in phone}, "winner": selection.winner,
            "sigma": frozen["sigma"], "threshold_k": frozen["threshold_k"],
            "ambient_range": frozen["ambient_range"], "cell_counts": frozen["cell_counts"],
            "z": [_num(z, 6) for z in scored["z"][::25]],
            "unsure": int(scored["unsure"].sum()),
        }
    values = [3.1, 2.9, 3.0, 9.0, 3.3, 2.7]
    return {
        "note": "Generated by ml/tests/make_baseline_fixture.py. Synthetic drives.",
        "raw": raw_case(), "columns": COLUMNS, "trips": trips, "targets": targets,
        "stats": {"values": values, "robust_sigma": robust_sigma(values),
                  "calibrate": calibrate(np.array(values))},
    }


def text() -> str:
    return json.dumps(build(), separators=(",", ":")) + "\n"


if __name__ == "__main__":
    FIXTURE.write_text(text(), encoding="utf-8")
    print(f"Wrote {FIXTURE} ({FIXTURE.stat().st_size // 1024} KB)")
