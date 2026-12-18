"""The laptop re-checks the driving states the app recorded, and sums the passenger's
Correct / Wrong checks."""
from __future__ import annotations

from pathlib import Path

import pandas as pd

from make_state_fixture import GAP, T0, build
from pulsedrive_ml.io import Recording
from pulsedrive_ml.state_check import describe, labels, parity, report_lines


def _trip(extra_events: list[dict] | None = None, *, with_states: bool = True,
          change: dict[int, str] | None = None) -> Recording:
    """The fixture trip, with the state events the app saves: one per change of state,
    timed at the window start. `change` overrides the app's state for a window."""
    data = build()
    samples = pd.DataFrame([{
        "time": T0 + pd.Timedelta(milliseconds=r["t_ms"]), "name": r["name"],
        "value": r["value"], "quality": r["quality"]} for r in data["samples"]])
    events = [
        {"time": T0 + pd.Timedelta(milliseconds=GAP[0]), "type": "gap_start", "value": None},
        {"time": T0 + pd.Timedelta(milliseconds=GAP[1]), "type": "gap_end", "value": None},
    ]
    if with_states:
        last = None
        for w in data["windows"]:
            state = (change or {}).get(w["start_ms"], w["state"])
            if state != last:
                events.append({"time": T0 + pd.Timedelta(milliseconds=w["start_ms"]),
                               "type": "state", "value": state})
                last = state
    events += extra_events or []
    frame = pd.DataFrame(events).sort_values("time", kind="stable")
    return Recording("pulsedrive", Path("trip_raw.csv"), "Civic",
                     {"trip_id": "trip-1", "tz_offset_min": "300"}, samples,
                     frame.reset_index(drop=True))


def _label(second: int, shown: str, actual: str) -> dict:
    return {"time": T0 + pd.Timedelta(seconds=second), "type": "label",
            "value": f"shown={shown};actual={actual}"}


def test_parity_is_complete_when_the_app_matches_training():
    result = parity([_trip()])
    windows = len(build()["windows"])
    assert result == {"trips": 1, "windows": windows, "matching": windows, "mismatches": []}


def test_a_window_the_app_got_wrong_is_counted_and_named():
    first_city = next(w for w in build()["windows"] if w["state"] == "cityCruising")
    result = parity([_trip(change={first_city["start_ms"]: "highwayCruising"})])
    assert result["windows"] - result["matching"] == 1
    trip, at, app, laptop = result["mismatches"][0]
    assert (trip, app, laptop) == ("trip-1", "highwayCruising", "cityCruising")
    assert at == T0 + pd.Timedelta(milliseconds=first_city["start_ms"])


def test_passenger_checks_are_summed_per_shown_state():
    rec = _trip([_label(60, "highwayCruising", "highwayCruising"),
                 _label(150, "cityCruising", "cityCruising"),
                 _label(160, "cityCruising", "decelerating"),
                 {"time": T0, "type": "label", "value": "broken"}])
    result = labels([rec])
    assert (result["checked"], result["correct"]) == (3, 2)
    assert result["by_shown"] == {"highwayCruising": [1, 1], "cityCruising": [2, 1]}
    assert result["confusions"] == {("cityCruising", "decelerating"): 1}


def test_trips_without_recorded_states_are_reported_as_such():
    rec = _trip(with_states=False)
    assert parity([rec])["trips"] == 0
    assert labels([rec])["checked"] == 0
    assert describe(parity([rec]), labels([rec])) == (
        "Driving state: no recorded states (trips from before app 0.6, or other apps)")


def test_describe_gives_one_line_with_both_checks():
    rec = _trip([_label(60, "highwayCruising", "highwayCruising"),
                 _label(160, "cityCruising", "decelerating")])
    windows = len(build()["windows"])
    assert describe(parity([rec]), labels([rec])) == (
        f"Driving state: app matches training on {windows} of {windows} windows (100%) "
        "in 1 trip; passenger checks: 2, correct 1 (50%)")


def test_report_lists_mismatches_and_the_passenger_table():
    first_city = next(w for w in build()["windows"] if w["state"] == "cityCruising")
    rec = _trip([_label(160, "cityCruising", "decelerating"),
                 _label(150, "cityCruising", "cityCruising")],
                change={first_city["start_ms"]: "highwayCruising"})
    text = "\n".join(report_lines(parity([rec]), labels([rec])))
    windows = len(build()["windows"])
    assert f"{windows - 1} of {windows} windows" in text
    assert "| trip-1 |" in text and "| Highway | City |" in text
    assert "| City | 2 | 1 | 50% |" in text
    assert "City shown, actually Braking: 1" in text


def test_report_without_states_says_so():
    rec = _trip(with_states=False)
    text = "\n".join(report_lines(parity([rec]), labels([rec])))
    assert "No driving states were recorded" in text
