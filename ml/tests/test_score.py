import numpy as np
import pandas as pd
import pytest

from pulsedrive_ml.cars import CarConfig
from pulsedrive_ml.cusum import cusum, trip_means
from pulsedrive_ml.frame import assemble
from pulsedrive_ml.inject import FAULTS, inject
from pulsedrive_ml.score import events, score_frame
from pulsedrive_ml.selection import freeze, select_model
from pulsedrive_ml.targets import TARGETS, usable
from pulsedrive_ml.trip_checks import fuel_l_per_100km, trip_summary, warmup_minutes
from synth import make_days

CIVIC = CarConfig(name="Civic", folder="x")


@pytest.fixture(scope="module")
def split():
    frame = assemble(make_days("Civic", 4, trips_per_day=2, minutes=20), CIVIC, None)
    days = sorted(frame["day"].unique())
    train = frame[frame["day"] != days[-1]]
    held = frame[frame["day"] == days[-1]]
    return frame, train, held


def frozen_for(train, key):
    target = TARGETS[key]
    return freeze(train, target, select_model(train, target), "Civic")


def test_abstain_unseen_cell_and_ambient(split):
    _, train, held = split
    model = frozen_for(train, "coolant")
    model["cell_counts"] = {k: 10 for k in model["cell_counts"]}
    scored = score_frame(held, TARGETS["coolant"], model)
    assert scored["unsure"].all()
    assert set(scored["reason"]) == {"rare_condition"}
    hot = held.copy()
    hot["ambient_c"] = 40.0
    model = frozen_for(train, "coolant")
    model["ambient_range"] = [10.0, 25.0]
    scored = score_frame(hot, TARGETS["coolant"], model)
    assert set(scored["reason"]) == {"ambient_out_of_range"}


def test_score_frame_columns(split):
    _, train, held = split
    scored = score_frame(held, TARGETS["coolant"], frozen_for(train, "coolant"))
    for column in ("trip_id", "start", "day", "expected", "actual", "r", "z", "unsure", "reason"):
        assert column in scored
    assert len(scored) == len(usable(held, TARGETS["coolant"]))
    assert (~scored["unsure"]).mean() > 0.8


def test_freeze_has_trip_sigma(split):
    _, train, _ = split
    assert frozen_for(train, "coolant")["trip_sigma"] > 0


def test_cusum_detects_drift_not_noise():
    rng = np.random.default_rng(0)
    noise = rng.normal(0, 0.3, 20)
    assert all(step["alarm"] is None for step in cusum(noise, sigma=1.0))
    drift = [0.4 * i for i in range(1, 11)]
    steps = cusum(drift, sigma=1.0)
    first = next(i for i, step in enumerate(steps) if step["alarm"] == "up")
    assert first < 10
    assert cusum([-0.4 * i for i in range(1, 11)], sigma=1.0)[-1]["alarm"] == "down"


def test_trip_means_skip_unsure():
    scored = pd.DataFrame({
        "trip_id": ["a", "a", "b"], "start": pd.to_datetime(["2026-12-01"] * 3, utc=True),
        "r": [1.0, 100.0, 2.0], "unsure": [False, True, False]})
    means = trip_means(scored)
    assert means.set_index("trip_id")["mean_r"].to_dict() == {"a": 1.0, "b": 2.0}


def test_warmup_minutes(split):
    frame, _, _ = split
    trip = frame[frame["trip_id"] == frame["trip_id"].iloc[0]]
    minutes = warmup_minutes(trip)
    assert minutes is not None and 2 < minutes < 15


def test_fuel_economy_none_without_maf(split):
    frame, _, _ = split
    trip = frame[frame["trip_id"] == frame["trip_id"].iloc[0]]
    assert fuel_l_per_100km(trip.drop(columns=["maf"])) is None
    value = fuel_l_per_100km(trip)
    assert value is not None and 2 < value < 30


def test_trip_summary_has_one_row_per_trip(split):
    frame, _, _ = split
    summary = trip_summary(frame, [])
    assert len(summary) == frame["trip_id"].nunique()
    assert {"warmup_min", "l_per_100km", "ambient_c"} <= set(summary.columns)


def test_inject_fan_detected(split):
    _, train, held = split
    model = frozen_for(train, "coolant")
    target = TARGETS["coolant"]
    healthy = score_frame(held, target, model)
    assert events(healthy, model["threshold_k"], target.direction) == []
    broken = score_frame(inject(held, "fan"), target, model)
    found = events(broken, model["threshold_k"], target.direction)
    assert found and all(e["direction"] == "up" for e in found)


def test_inject_does_not_change_input(split):
    _, _, held = split
    before = held["coolant"].copy()
    inject(held, "thermostat")
    pd.testing.assert_series_equal(held["coolant"], before)
    assert set(FAULTS) == {"fan", "thermostat", "alternator", "vacuum_leak", "idle_drift"}


def test_inject_alternator_without_ac_uses_load(split):
    _, _, held = split
    no_ac = held.assign(ac_on=0.0)
    changed = inject(no_ac, "alternator")
    assert "note" in changed.attrs
    assert (changed["batteryVoltage"] < no_ac["batteryVoltage"]).any()
