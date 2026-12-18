import json
from pathlib import Path

import pandas as pd

from pulsedrive_ml.cars import CarConfig
from pulsedrive_ml.frame import assemble
from pulsedrive_ml.io import Recording
from pulsedrive_ml.plausibility import RULES_PATH, load_rules, mark
from pulsedrive_ml.windows import build_windows

T0 = pd.Timestamp("2026-12-10T08:00:00Z")


def samples(rows):
    return pd.DataFrame([
        {"time": T0 + pd.Timedelta(seconds=r[0]), "name": r[1], "value": r[2],
         "quality": r[3] if len(r) > 3 else "valid"}
        for r in rows])


def rec(rows):
    meta = {"trip_id": "t1", "tz_offset_min": "300", "car": "Civic"}
    ev = pd.DataFrame(columns=["time", "type", "value"])
    return Recording("pulsedrive", Path("t1_raw.csv"), "Civic", meta, samples(rows), ev)


def test_rules_file_is_the_shared_table():
    rules = load_rules()
    assert RULES_PATH.name == "reading_rules.json"
    assert rules["coolant"]["sentinels"] == [-40, 215]
    assert "shortTrim" not in rules and "map" not in rules


def test_sensor_default_marked():
    s = samples([(0, "coolant", 80), (2, "coolant", -40), (4, "coolant", 81),
                 (6, "coolant", 215)])
    assert mark(s).tolist() == [False, True, False, True]


def test_isolated_spike_marked_ramp_and_edge_not():
    spike = samples([(0, "rpm", 800), (0.3, "rpm", 810), (0.6, "rpm", 7000),
                     (0.9, "rpm", 820), (1.2, "rpm", 815)])
    assert mark(spike).tolist() == [False, False, True, False, False]
    ramp = samples([(0, "rpm", 800), (0.3, "rpm", 3000), (0.6, "rpm", 5000),
                    (0.9, "rpm", 5200)])
    assert not mark(ramp).any()
    edge = samples([(0, "rpm", 7000), (0.3, "rpm", 800), (0.6, "rpm", 810)])
    assert not mark(edge).any()


def test_signals_without_rules_and_invalid_rows_pass():
    s = samples([(0, "map", 0), (1, "shortTrim", 60), (2, "coolant", None, "noData"),
                 (3, "coolant", -40, "invalid")])
    assert not mark(s).any()


def test_windows_leave_sensor_errors_out_of_the_mean():
    w = build_windows(rec([(0, "rpm", 800), (1, "coolant", 80), (2, "coolant", -40),
                           (3, "coolant", 82)]))
    assert w["coolant"].iloc[0] == 81.0


def test_assemble_counts_dropped_readings():
    frame = assemble([rec([(0, "rpm", 800), (1, "coolant", 80), (2, "coolant", -40),
                           (3, "coolant", 82), (4, "coolant", 215)])],
                     CarConfig(name="Civic", folder="x"), None)
    assert frame.attrs["suspicious"] == {"coolant": 2}
