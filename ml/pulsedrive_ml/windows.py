"""Five-second windows: the unit every model works on.

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
ml/model.py (recording_windows). Kept: non-overlapping 5 s windows per recording and
never inventing readings that were not polled. Changed: each parameter is the mean of
its valid readings in the window (steadier for slow signals such as coolant), windows
never cross a Bluetooth gap, and AC state and closed-loop status are attached.
Readings in a window come from one-after-another polls, not a simultaneous snapshot.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

from .io import Recording
from .plausibility import mark

WINDOW_S = 5
ENGINE_RPM = 400


def _gaps(events: pd.DataFrame, end: pd.Timestamp) -> list[tuple[pd.Timestamp, pd.Timestamp]]:
    spans, open_at = [], None
    for event in events.sort_values("time").itertuples():
        if event.type == "gap_start":
            open_at = event.time
        elif event.type == "gap_end" and open_at is not None:
            spans.append((open_at, event.time))
            open_at = None
    if open_at is not None:
        spans.append((open_at, end))
    return spans


def build_windows(rec: Recording) -> pd.DataFrame:
    samples = rec.samples
    valid = samples[(samples["quality"] == "valid") & samples["value"].notna()]
    valid = valid[~mark(valid)]  # sensor errors never enter a window
    if valid.empty:
        return pd.DataFrame()
    t0 = samples["time"].min()
    width = pd.Timedelta(seconds=WINDOW_S)
    bins = ((valid["time"] - t0) // width).astype(int)
    table = (valid.assign(bin=bins)
             .pivot_table(index="bin", columns="name", values="value", aggfunc="mean")
             .sort_index())
    table.columns.name = None
    frame = table.reset_index()
    frame["start"] = t0 + frame["bin"] * width
    frame = frame.drop(columns="bin")

    end = samples["time"].max() + width
    for gap_from, gap_to in _gaps(rec.events, end):
        overlaps = (frame["start"] < gap_to) & (frame["start"] + width > gap_from)
        frame = frame[~overlaps]
    frame = frame.reset_index(drop=True)

    ac_events = rec.events[rec.events["type"] == "ac"].sort_values("time")
    ac = []
    for start in frame["start"]:
        before = ac_events[ac_events["time"] <= start + width]
        ac.append(before["value"].iloc[-1] if len(before) else "unknown")
    frame["ac"] = ac

    if "fuelSystem" in frame:
        fs = frame["fuelSystem"]
        frame["closed_loop"] = np.where(fs.isna(), np.nan, (fs.round() == 2).astype(float))
    else:
        frame["closed_loop"] = np.nan

    rpm = frame["rpm"] if "rpm" in frame else pd.Series(np.nan, index=frame.index)
    frame["running"] = (rpm > ENGINE_RPM).fillna(False).astype(bool)
    running_samples = valid[(valid["name"] == "rpm") & (valid["value"] > ENGINE_RPM)]
    if len(running_samples):
        engine_start = t0 + ((running_samples["time"].min() - t0) // width) * width
        frame["t_since_start_s"] = (frame["start"] - engine_start).dt.total_seconds()
    else:
        frame["t_since_start_s"] = np.nan

    frame.insert(0, "trip_id", rec.trip_id)
    frame.insert(1, "car", rec.car)
    frame.insert(2, "day", rec.day)
    return frame
