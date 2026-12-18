"""Chooses the model for each target on days it did not see, then freezes it.

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
ml/model.py (validation): whole recording days are held out, never neighbouring rows,
and the chosen model is frozen after selection. PulseDrive rotates the held-out day
(leave-one-day-out) once there are three or more days.
"""
from __future__ import annotations

import hashlib
from dataclasses import dataclass, field
from datetime import datetime, timezone

import numpy as np
import pandas as pd

from . import models as m
from .score import calibrate, events, robust_sigma
from .targets import Target, usable

MIN_TRAIN = 50
MIN_TEST = 10


@dataclass
class Selection:
    target: str
    method: str  # leave_one_day_out, last_day or insufficient
    scores: list[dict] = field(default_factory=list)
    winner: str | None = None
    note: str = ""


def _folds(days: list) -> tuple[str, list]:
    if len(days) >= 3:
        return "leave_one_day_out", days
    if len(days) == 2:
        return "last_day", [days[-1]]
    return "insufficient", []


def _alerts_per_hour(model, train: pd.DataFrame, test: pd.DataFrame, target: Target) -> float:
    r_train = train[target.column].to_numpy(float) - model.predict(train)
    sigma = robust_sigma(r_train)
    k = calibrate(r_train / sigma)
    scored = test[["trip_id", "start"]].copy()
    scored["z"] = (test[target.column].to_numpy(float) - model.predict(test)) / sigma
    scored["unsure"] = False
    hours = max(len(test) * 5 / 3600, 1 / 3600)
    return len(events(scored.sort_values(["trip_id", "start"]), k, target.direction)) / hours


def select_model(frame: pd.DataFrame, target: Target) -> Selection:
    data = usable(frame, target)
    days = sorted(data["day"].unique()) if len(data) else []
    method, held_days = _folds(days)
    selection = Selection(target.key, method)
    if method == "insufficient":
        selection.note = "insufficient data: at least 2 recording days are needed"
        return selection
    results: dict[str, dict] = {}
    for day in held_days:
        train, test = data[data["day"] != day], data[data["day"] == day]
        if len(train) < MIN_TRAIN or len(test) < MIN_TEST:
            continue
        for model in m.candidates():
            model.fit(train, target)
            mae = float(np.mean(np.abs(model.predict(test) - test[target.column])))
            entry = results.setdefault(model.name, {"name": model.name, "mae": [], "aph": []})
            entry["mae"].append(mae)
            entry["aph"].append(_alerts_per_hour(model, train, test, target))
    if not results:
        selection.method = "insufficient"
        selection.note = "insufficient data: too few usable windows per day"
        return selection
    selection.scores = [
        {"name": e["name"], "mae": round(float(np.mean(e["mae"])), 4),
         "alerts_per_hour": round(float(np.mean(e["aph"])), 3), "folds": len(e["mae"])}
        for e in results.values()
    ]
    best = min(selection.scores, key=lambda s: (s["mae"], s["alerts_per_hour"]))
    selection.winner = best["name"]
    return selection


def freeze(frame: pd.DataFrame, target: Target, selection: Selection, car: str) -> dict:
    """Fits the winner on every healthy window and records what it learnt from."""
    data = usable(frame, target)
    model = {c.name: c for c in m.candidates()}[selection.winner]
    model.fit(data, target)
    residuals = data[target.column].to_numpy(float) - model.predict(data)
    sigma = robust_sigma(residuals)
    counts = data.groupby("trip_id").size().sort_index()
    digest = hashlib.sha256(
        "|".join(f"{t}:{n}" for t, n in counts.items()).encode()).hexdigest()
    ambient = data["ambient_c"] if "ambient_c" in target.features else None
    means = pd.Series(residuals, index=data.index).groupby(data["trip_id"]).mean()
    # Windows within a trip are correlated, so in-sample trip means understate how much
    # a healthy trip can drift; never let the trip-level spread fall under a quarter σ.
    trip_sigma = max(robust_sigma(means.to_numpy()) if len(means) >= 3 else 0.0, 0.25 * sigma)
    return {
        "version": 1,
        "target": target.key,
        "family": target.family,
        "label": target.label,
        "car": car,
        "column": target.column,
        "unit": target.unit,
        "features": list(target.features),
        "direction": target.direction,
        "algorithm": model.name,
        "model": model.to_json(),
        "sigma": sigma,
        "trip_sigma": trip_sigma,
        "threshold_k": calibrate(residuals / sigma),
        "ambient_range": None if ambient is None else [float(ambient.min()), float(ambient.max())],
        "cell_counts": {k: int(v) for k, v in m.condition_cell(data).value_counts().items()},
        "trained_windows": int(len(data)),
        "trip_ids": list(counts.index),
        "data_hash": digest,
        "created_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "selection": {"method": selection.method, "scores": selection.scores},
    }
