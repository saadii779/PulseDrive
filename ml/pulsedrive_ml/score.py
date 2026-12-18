"""Residuals, thresholds and persistent events.

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
ml/model.py (score): an event needs three consecutive windows (about 15 s) beyond the
threshold. PulseDrive scales residuals robustly, respects the fault direction, and
leaves a window "unsure" instead of scoring it when its conditions were not learnt.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

WINDOW = pd.Timedelta(seconds=5)


def robust_sigma(r) -> float:
    r = np.asarray(r, dtype=float)
    if len(r) == 0:
        return 1e-6
    mad = np.median(np.abs(r - np.median(r)))
    return max(1.4826 * float(mad), 1e-6)


def calibrate(z) -> float:
    z = np.asarray(z, dtype=float)
    if len(z) == 0:
        return 3.0
    return max(3.0, float(np.quantile(np.abs(z), 0.995)))


def _beyond(z: float, k: float, direction: str) -> str | None:
    if z > k and direction in ("up", "both"):
        return "up"
    if z < -k and direction in ("down", "both"):
        return "down"
    return None


def events(scored: pd.DataFrame, k: float, direction: str,
           min_windows: int = 3) -> list[dict]:
    found: list[dict] = []
    streak: list = []
    streak_dir = None

    def flush():
        nonlocal streak, streak_dir
        if len(streak) >= min_windows:
            found.append({
                "trip_id": streak[0].trip_id,
                "started": streak[0].start,
                "ended": streak[-1].start + WINDOW,
                "windows": len(streak),
                "peak_z": float(max(abs(r.z) for r in streak)),
                "direction": streak_dir,
            })
        streak, streak_dir = [], None

    previous = None
    for row in scored.itertuples():
        continuous = (previous is not None and row.trip_id == previous.trip_id
                      and row.start - previous.start == WINDOW)
        if not continuous:
            flush()
        previous = row
        unsure = bool(getattr(row, "unsure", False))
        side = None if unsure or pd.isna(row.z) else _beyond(row.z, k, direction)
        if side is None or (streak_dir is not None and side != streak_dir):
            flush()
            if side is not None:
                streak, streak_dir = [row], side
            continue
        streak.append(row)
        streak_dir = side
    flush()
    return found


MIN_CELL_SCORE = 30
AMBIENT_MARGIN_C = 5.0


def score_frame(frame: pd.DataFrame, target, model: dict) -> pd.DataFrame:
    """Expected value, residual and z for every judged window, or "unsure" when the
    car was never seen in these conditions."""
    from .models import condition_cell, predict_from_json
    from .targets import usable

    data = usable(frame, target)
    out = data[["trip_id", "start", "day"]].copy()
    out["state"] = data["state"]
    out["actual"] = data[target.column].astype(float)
    out["expected"] = predict_from_json(model["model"], data) if len(data) else []
    out["r"] = out["actual"] - out["expected"]
    out["z"] = out["r"] / model["sigma"]
    reason = pd.Series("", index=data.index, dtype=object)
    counts = model.get("cell_counts", {})
    if len(data):
        cells = condition_cell(data)
        reason[cells.map(lambda c: counts.get(c, 0) < MIN_CELL_SCORE)] = "rare_condition"
        bounds = model.get("ambient_range")
        if bounds is not None and "ambient_c" in data:
            lo, hi = bounds[0] - AMBIENT_MARGIN_C, bounds[1] + AMBIENT_MARGIN_C
            outside = (data["ambient_c"] < lo) | (data["ambient_c"] > hi)
            reason[outside] = "ambient_out_of_range"
    out["reason"] = reason
    out["unsure"] = reason != ""
    return out.sort_values(["trip_id", "start"]).reset_index(drop=True)
