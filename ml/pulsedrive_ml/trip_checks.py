"""Per-trip numbers that need no model: warm-up time and fuel economy."""
from __future__ import annotations

import numpy as np
import pandas as pd

WARM_C = 75.0
AFR = 14.7          # stoichiometric air–fuel ratio for petrol
PETROL_G_PER_L = 740.0
WINDOW_S = 5


def warmup_minutes(trip: pd.DataFrame) -> float | None:
    if "coolant" not in trip or trip["coolant"].notna().sum() == 0:
        return None
    trip = trip.sort_values("start")
    if trip["coolant"].dropna().iloc[0] >= WARM_C:
        return None  # already warm at start: a restart, not a cold start
    warm = trip[trip["coolant"] >= WARM_C]
    if warm.empty:
        return None
    return float((warm["start"].iloc[0] - trip["start"].iloc[0]).total_seconds() / 60)


def distance_km(trip: pd.DataFrame) -> float:
    if "speed" not in trip:
        return 0.0
    return float(trip["speed"].fillna(0).sum() * WINDOW_S / 3600)


def fuel_l_per_100km(trip: pd.DataFrame) -> float | None:
    """Estimated from airflow; needs MAF and at least 1 km driven."""
    if "maf" not in trip or trip["maf"].notna().sum() == 0:
        return None
    km = distance_km(trip)
    if km < 1:
        return None
    litres = trip["maf"].fillna(trip["maf"].median()).sum() * WINDOW_S / AFR / PETROL_G_PER_L
    return float(litres / km * 100)


def trip_summary(frame: pd.DataFrame, recs: list) -> pd.DataFrame:
    meta = {r.trip_id: r.meta for r in recs}
    rows = []
    for trip_id, trip in frame.groupby("trip_id", sort=False):
        m = meta.get(trip_id, {})
        fuel = fuel_l_per_100km(trip)
        rows.append({
            "trip_id": trip_id,
            "day": trip["day"].iloc[0],
            "started": trip["start"].min(),
            "minutes": round(len(trip) * WINDOW_S / 60, 1),
            "km": round(distance_km(trip), 1),
            "ambient_c": round(float(trip["ambient_c"].mean()), 1)
            if "ambient_c" in trip and trip["ambient_c"].notna().any() else np.nan,
            "warmup_min": warmup_minutes(trip),
            "l_per_100km": None if fuel is None else round(fuel, 1),
            "mil_on": m.get("mil_on", ""),
            "stored_codes": m.get("stored_codes", ""),
        })
    return pd.DataFrame(rows).sort_values("started").reset_index(drop=True)
