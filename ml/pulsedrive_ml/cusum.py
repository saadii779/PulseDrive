"""Slow drift across trips: a two-sided CUSUM on each trip's mean residual.

A fault that grows a little every week (a weakening alternator, a slipping thermostat)
never trips the per-window threshold; summing small, same-direction trip averages does.
"""
from __future__ import annotations

import pandas as pd

K = 0.5  # slack, in trip σ
H = 5.0  # alarm level, in trip σ


def trip_means(scored: pd.DataFrame) -> pd.DataFrame:
    """One row per trip, in time order, from the windows the model was sure about."""
    sure = scored[~scored["unsure"]]
    if sure.empty:
        return pd.DataFrame(columns=["trip_id", "start", "mean_r", "n"])
    grouped = sure.groupby("trip_id")
    out = pd.DataFrame({"start": grouped["start"].min(), "mean_r": grouped["r"].mean(),
                        "n": grouped.size()}).reset_index()
    if "day" in sure:
        out["day"] = grouped["day"].first().to_numpy()
    return out.sort_values("start").reset_index(drop=True)


def cusum(values, sigma: float, k: float = K, h: float = H) -> list[dict]:
    up = down = 0.0
    steps = []
    for value in values:
        x = float(value) / max(sigma, 1e-9)
        up = max(0.0, up + x - k)
        down = max(0.0, down - x - k)
        alarm = "up" if up > h else "down" if down > h else None
        steps.append({"x": x, "up": up, "down": down, "alarm": alarm})
    return steps
