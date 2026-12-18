from datetime import datetime, timedelta, timezone
from pathlib import Path

import math

import pandas as pd

from pulsedrive_ml.context import driving_state
from pulsedrive_ml.io import Recording
from pulsedrive_ml.windows import build_windows
from synth import make_trip

T0 = pd.Timestamp("2026-12-10T08:00:00Z")


def rec_from(rows, events=()):
    samples = pd.DataFrame(
        [{"time": T0 + pd.Timedelta(seconds=s), "name": n, "value": v, "quality": "valid"}
         for s, n, v in rows])
    ev = pd.DataFrame([{"time": T0 + pd.Timedelta(seconds=s), "type": t, "value": v}
                       for s, t, v in events], columns=["time", "type", "value"])
    meta = {"trip_id": "t1", "tz_offset_min": "300", "car": "Civic"}
    return Recording("pulsedrive", Path("t1_raw.csv"), "Civic", meta, samples, ev)


def test_windows_mean_and_bins():
    w = build_windows(rec_from([(0, "rpm", 800), (2, "rpm", 900), (6, "rpm", 1000)]))
    assert len(w) == 2
    assert w["rpm"].tolist() == [850.0, 1000.0]
    assert w["start"].iloc[1] - w["start"].iloc[0] == pd.Timedelta(seconds=5)
    assert w["trip_id"].iloc[0] == "t1"
    assert w["running"].tolist() == [True, True]


def test_windows_skip_gap():
    rows = [(s, "rpm", 800) for s in range(0, 30)]
    w = build_windows(rec_from(rows, events=[(10, "gap_start", None), (20, "gap_end", None)]))
    offsets = ((w["start"] - T0).dt.total_seconds()).tolist()
    assert 10.0 not in offsets and 15.0 not in offsets
    assert 5.0 in offsets and 20.0 in offsets


def test_windows_ac_from_events():
    rows = [(s, "rpm", 800) for s in range(0, 20)]
    w = build_windows(rec_from(rows, events=[(7, "ac", "on"), (12, "ac", "off")]))
    assert w["ac"].tolist() == ["unknown", "on", "off", "off"]


def test_windows_missing_stays_nan():
    w = build_windows(rec_from([(0, "rpm", 800), (1, "speed", 0)]))
    assert "coolant" not in w or math.isnan(w["coolant"].iloc[0])


def test_windows_closed_loop_and_engine_start():
    rows = [(0, "rpm", 0), (5, "rpm", 800), (5, "fuelSystem", 1), (10, "rpm", 800),
            (10, "fuelSystem", 2)]
    w = build_windows(rec_from(rows))
    assert w["closed_loop"].iloc[2] == 1.0
    assert w["closed_loop"].iloc[1] == 0.0
    assert math.isnan(w["closed_loop"].iloc[0])
    assert w["t_since_start_s"].tolist() == [-5.0, 0.0, 5.0]


def test_driving_state_idle_and_highway():
    trip = make_trip(datetime(2026, 12, 1, 4, tzinfo=timezone.utc), 20)
    w = build_windows(trip)
    states = driving_state(w)
    first = states.iloc[2]
    middle = states.iloc[len(states) // 2]
    assert first == "idling"
    assert middle == "highwayCruising"
    assert set(states) <= {"engineOff", "idling", "decelerating", "aggressiveAcceleration",
                           "accelerating", "heavyLoad", "highwayCruising", "cityCruising",
                           "insufficient"}
