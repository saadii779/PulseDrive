"""The four fault families (E12–E15) and Arslan's MAF reference, as model targets.

Each target says what is predicted, from which conditions, in which windows it is
judged, and which direction a fault pushes it.
"""
from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np
import pandas as pd

from .context import driving_state


@dataclass(frozen=True)
class Target:
    key: str
    family: str
    label: str
    column: str
    unit: str
    features: tuple[str, ...]
    direction: str  # 'up', 'down' or 'both'
    where: Callable[[pd.DataFrame], pd.Series]
    meaning: str


def prepare(windows: pd.DataFrame) -> pd.DataFrame:
    frame = windows.copy()
    if "state" not in frame:
        frame["state"] = driving_state(frame)
    if "shortTrim" in frame and "longTrim" in frame:
        frame["total_trim"] = frame["shortTrim"] + frame["longTrim"]
    ac = frame["ac"] if "ac" in frame else pd.Series("unknown", index=frame.index)
    frame["ac_on"] = (ac == "on").astype(float)
    frame["ac_unknown"] = (ac == "unknown").astype(float)
    frame["idle"] = (frame["state"] == "idling").astype(float)
    coolant = frame["coolant"] if "coolant" in frame else pd.Series(np.nan, index=frame.index)
    since = frame.get("t_since_start_s", pd.Series(np.nan, index=frame.index))
    frame["warm"] = ((since > 600) | (coolant > 75)).fillna(False)
    if "running" not in frame:
        frame["running"] = (frame.get("rpm", pd.Series(np.nan, index=frame.index)) > 400)
    return frame


def _col(frame: pd.DataFrame, name: str) -> pd.Series:
    return frame[name] if name in frame else pd.Series(np.nan, index=frame.index)


def _trim_where(frame: pd.DataFrame) -> pd.Series:
    closed = _col(frame, "closed_loop")
    if closed.notna().any():
        return frame["running"] & (closed == 1)
    # The car does not report its fuel system: warm cruising is closed loop.
    return frame["running"] & frame["warm"] & (frame["state"] != "heavyLoad")


TARGETS: dict[str, Target] = {
    "coolant": Target(
        "coolant", "E12", "Cooling", "coolant", "degC",
        ("ambient_c", "speed", "load", "rpm", "ac_on", "ac_unknown"), "both",
        # Judged by time since start, not by coolant itself: the tail of the warm-up
        # (75 °C → thermostat) is still climbing, and gating on coolant would hide a
        # thermostat that never lets the engine warm up.
        lambda f: f["running"] & (_col(f, "t_since_start_s") > 600),
        "Coolant temperature differs from this car's normal for the same heat, speed and AC"),
    "charging": Target(
        "charging", "E13", "Charging and battery", "batteryVoltage", "V",
        ("rpm", "ac_on", "ac_unknown", "load", "ambient_c"), "down",
        lambda f: f["running"],
        "Charging voltage is lower than this car's normal under the same load"),
    "trim": Target(
        "trim", "E14", "Fuel mixture", "total_trim", "%",
        ("rpm", "load", "idle", "coolant"), "both", _trim_where,
        "Fuel trim differs from this car's normal in closed loop"),
    "idle": Target(
        "idle", "E15", "Idle stability", "rpm", "rpm",
        ("ac_on", "ac_unknown", "coolant", "ambient_c"), "both",
        lambda f: (f["state"] == "idling") & (_col(f, "coolant") > 75),
        "Warm idle speed differs from this car's normal"),
    "maf": Target(
        "maf", "ref", "Airflow (MAF) reference", "maf", "g/s",
        ("rpm", "speed", "throttle", "coolant", "intake"), "both",
        lambda f: f["running"],
        "Airflow differs from this car's baseline (AutoPulseAI's model)"),
}


def available(frame: pd.DataFrame, target: Target) -> tuple[bool, str]:
    for column in (target.column, *target.features):
        if column not in frame or frame[column].notna().sum() == 0:
            if column == "ambient_c":
                return False, ("no outside temperature: run `weather`, or set "
                               "fallback_ambient_c for this car in cars.json")
            return False, f"no {column} readings"
    return True, ""


def usable(frame: pd.DataFrame, target: Target) -> pd.DataFrame:
    """Windows where this target is judged and every needed value was read."""
    if not available(frame, target)[0]:
        return frame.iloc[0:0]
    mask = target.where(frame).fillna(False).astype(bool)
    needed = [target.column, *target.features]
    return frame[mask & frame[needed].notna().all(axis=1)]
