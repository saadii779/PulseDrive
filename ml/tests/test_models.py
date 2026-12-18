from datetime import datetime, timezone

import numpy as np
import pandas as pd
import pytest

from pulsedrive_ml.cars import CarConfig
from pulsedrive_ml.frame import assemble
from pulsedrive_ml.models import (CellMedianModel, ForestModel, RidgeModel,
                                  condition_cell, predict_from_json)
from pulsedrive_ml.selection import freeze, select_model
from pulsedrive_ml.targets import TARGETS, available, usable
from synth import make_days

CIVIC = CarConfig(name="Civic", folder="x")


def synthetic_frame(days=4, per_day=300, seed=0):
    rng = np.random.default_rng(seed)
    rows = []
    for d in range(days):
        for i in range(per_day):
            ambient = rng.uniform(10, 35)
            rows.append({
                "trip_id": f"t{d}", "day": pd.Timestamp("2026-12-01").date() + pd.Timedelta(days=d),
                "start": pd.Timestamp("2026-12-01T00:00Z") + pd.Timedelta(days=d, seconds=5 * i),
                "state": "cityCruising", "ac": "off", "ambient_c": ambient,
                "speed": rng.uniform(10, 60), "load": rng.uniform(20, 50),
                "rpm": rng.uniform(1200, 2500), "ac_on": 0.0, "ac_unknown": 0.0,
                "running": True, "warm": True,
                "coolant": 85 + 0.2 * ambient + rng.normal(0, 0.5),
            })
    return pd.DataFrame(rows)


@pytest.fixture(scope="module")
def civic_frame():
    return assemble(make_days("Civic", 3, trips_per_day=2, minutes=15), CIVIC, None)


def test_ridge_learns_linear_relation():
    frame = synthetic_frame()
    train, test = frame[frame["trip_id"] != "t3"], frame[frame["trip_id"] == "t3"]
    model = RidgeModel()
    model.fit(train, TARGETS["coolant"])
    mae = np.mean(np.abs(model.predict(test) - test["coolant"]))
    assert mae < 0.8


def test_cell_median_uses_global_for_small_cells():
    frame = synthetic_frame(days=1, per_day=100)
    frame.loc[:4, "state"] = "idling"  # a cell with 5 windows
    model = CellMedianModel()
    model.fit(frame, TARGETS["coolant"])
    data = model.to_json()
    cell = condition_cell(frame.iloc[[0]]).iloc[0]
    assert cell not in data["cells"]
    assert model.predict(frame.iloc[[0]])[0] == pytest.approx(data["global"])


@pytest.mark.parametrize("cls", [RidgeModel, CellMedianModel, ForestModel])
def test_json_parity(cls):
    frame = synthetic_frame(days=2, per_day=200)
    model = cls()
    model.fit(frame, TARGETS["coolant"])
    np.testing.assert_allclose(predict_from_json(model.to_json(), frame),
                               model.predict(frame), atol=1e-6)


def test_select_lodo_with_three_days(civic_frame):
    selection = select_model(civic_frame, TARGETS["coolant"])
    assert selection.method == "leave_one_day_out"
    assert selection.winner is not None
    assert {s["name"] for s in selection.scores} == {"ridge", "cell_median", "forest"}
    assert all(s["folds"] == 3 for s in selection.scores)


def test_select_two_days_last_day(civic_frame):
    days = sorted(civic_frame["day"].unique())[:2]
    selection = select_model(civic_frame[civic_frame["day"].isin(days)], TARGETS["coolant"])
    assert selection.method == "last_day"


def test_select_one_day_insufficient(civic_frame):
    day = sorted(civic_frame["day"].unique())[0]
    selection = select_model(civic_frame[civic_frame["day"] == day], TARGETS["coolant"])
    assert selection.method == "insufficient"
    assert selection.winner is None


def test_missing_signal_target_not_available(civic_frame):
    frame = civic_frame.drop(columns=["maf"])
    assert available(frame, TARGETS["maf"]) == (False, "no maf readings")
    assert available(frame, TARGETS["coolant"]) == (True, "")


def test_every_family_has_usable_windows(civic_frame):
    for key in ("coolant", "charging", "trim", "idle", "maf"):
        assert len(usable(civic_frame, TARGETS[key])) > 50, key


def test_freeze_has_metadata(civic_frame):
    selection = select_model(civic_frame, TARGETS["coolant"])
    frozen = freeze(civic_frame, TARGETS["coolant"], selection, "Civic")
    for key in ("version", "target", "family", "car", "algorithm", "model", "sigma",
                "threshold_k", "ambient_range", "cell_counts", "trained_windows",
                "data_hash", "created_utc", "features", "direction"):
        assert key in frozen, key
    assert frozen["threshold_k"] >= 3
    assert frozen["family"] == "E12"
    assert frozen["trained_windows"] == len(usable(civic_frame, TARGETS["coolant"]))


def test_missing_ambient_says_how_to_fix(civic_frame):
    ok, why = available(civic_frame.assign(ambient_c=float("nan")), TARGETS["coolant"])
    assert not ok
    assert "weather" in why and "fallback_ambient_c" in why
