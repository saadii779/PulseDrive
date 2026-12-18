import numpy as np
import pandas as pd

from pulsedrive_ml.score import calibrate, events, robust_sigma

T0 = pd.Timestamp("2026-12-01T00:00Z")


def scored(z, trips=None, unsure=None):
    n = len(z)
    return pd.DataFrame({
        "trip_id": trips or ["a"] * n,
        "start": [T0 + pd.Timedelta(seconds=5 * i) for i in range(n)],
        "z": z,
        "unsure": unsure or [False] * n,
    })


def test_robust_sigma_ignores_outliers():
    r = np.r_[np.random.default_rng(0).normal(0, 1, 1000), [500.0] * 10]
    assert 0.9 < robust_sigma(r) < 1.1


def test_calibrate_floor_3():
    assert calibrate(np.zeros(100)) == 3.0
    assert calibrate(np.r_[np.zeros(990), np.full(10, 9.0)]) > 3.0


def test_events_need_three_consecutive():
    found = events(scored([4, 4, 2, 4, 4, 4]), k=3, direction="both")
    assert len(found) == 1
    assert found[0]["windows"] == 3
    assert found[0]["direction"] == "up"


def test_events_direction_down_ignores_up():
    assert events(scored([4, 4, 4, 4]), k=3, direction="down") == []
    assert len(events(scored([-4, -4, -4]), k=3, direction="down")) == 1


def test_events_break_on_unsure_and_trip_change():
    assert events(scored([4, 4, 4], unsure=[False, True, False]), 3, "up") == []
    assert events(scored([4, 4, 4], trips=["a", "a", "b"]), 3, "up") == []
    assert events(scored([4, -4, 4]), 3, "both") == []
