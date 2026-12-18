"""Synthetic faults written into healthy windows, to check that each detector reacts.

Results on injected faults prove the detector reacts to the fault shape it was given;
they are NOT real fault-detection accuracy and every report labels them "synthetic".
"""
from __future__ import annotations

import numpy as np
import pandas as pd

FAULTS = {
    "fan": ("coolant", "Radiator fan not running: coolant climbs while the car is slow"),
    "thermostat": ("coolant", "Thermostat stuck open: engine runs cold at speed"),
    "alternator": ("batteryVoltage", "Weak alternator: charging voltage sags, more under load"),
    "vacuum_leak": ("total_trim", "Vacuum leak: ECU adds fuel, most at idle and light load"),
    "idle_drift": ("rpm", "Idle control fault: warm idle speed sits too high"),
}


def _runs(mask: pd.Series, trips: pd.Series) -> pd.Series:
    """Position (0, 1, 2…) inside each unbroken stretch where mask is true."""
    breaks = (mask != mask.shift()) | (trips != trips.shift())
    return mask.groupby(breaks.cumsum()).cumsum().where(mask, 0)


def inject(frame: pd.DataFrame, fault: str, strength: float = 1.0) -> pd.DataFrame:
    if fault not in FAULTS:
        raise ValueError(f"Unknown fault {fault}; known: {', '.join(FAULTS)}")
    out = frame.sort_values(["trip_id", "start"]).copy()
    if fault == "fan":
        slow = (out["speed"] < 20) & out["warm"]
        k = _runs(slow, out["trip_id"])
        out.loc[slow, "coolant"] += strength * np.minimum(4 + 0.5 * k[slow], 15)
    elif fault == "thermostat":
        fast = out["speed"] > 60
        out.loc[fast, "coolant"] -= strength * 0.25 * (out.loc[fast, "coolant"] - out.loc[fast, "ambient_c"].fillna(25))
    elif fault == "alternator":
        drop = 0.5 + 0.004 * out["load"].fillna(0)
        if (out["ac_on"] == 1).any():
            drop = drop + 0.4 * out["ac_on"]
        else:
            out.attrs["note"] = "no AC-on windows: the sag follows engine load only"
        out["batteryVoltage"] = out["batteryVoltage"] - strength * drop
    elif fault == "vacuum_leak":
        add = strength * (4 + 8 * (1 - out["load"].clip(0, 100) / 100) * (out["rpm"] < 1500))
        out["longTrim"] = out["longTrim"] + add
        if "total_trim" in out:
            out["total_trim"] = out["total_trim"] + add
    elif fault == "idle_drift":
        idle = out["state"] == "idling"
        out.loc[idle, "rpm"] += strength * 180
    out.attrs["fault"] = fault
    return out
