"""The whole training chain for one car: load → gate → windows → select → freeze →
evaluate → report. Every output lands in out_dir/<car>/."""
from __future__ import annotations

import json
import shutil
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
import pandas as pd

from .cars import CarConfig
from .cusum import cusum, trip_means
from .frame import assemble
from .gate import GateResult, gate_trips
from .inject import FAULTS, inject
from .io import Recording, load_folder
from .score import events, score_frame
from .selection import Selection, freeze, select_model
from .targets import TARGETS, available, usable
from .trip_checks import trip_summary
from .weather import WeatherClient

FAULT_TARGET = {"fan": "coolant", "thermostat": "coolant", "alternator": "charging",
                "vacuum_leak": "trim", "idle_drift": "idle"}
FAULT_DIRECTION = {"fan": "up", "thermostat": "down", "alternator": "down",
                   "vacuum_leak": "up", "idle_drift": "up"}
WINDOW_H = 5 / 3600


class NoData(Exception):
    """The folder holds no trip CSV files."""


@dataclass
class CarRun:
    car: CarConfig
    recordings: list[Recording]
    gate: GateResult
    frame: pd.DataFrame
    selections: dict[str, Selection]
    models: dict[str, dict]
    evaluation: dict
    notes: list[str] = field(default_factory=list)
    availability: dict[str, str] = field(default_factory=dict)
    trips: pd.DataFrame = field(default_factory=pd.DataFrame)
    holdout: dict[str, pd.DataFrame] = field(default_factory=dict)
    synthetic_data: bool = False


def resolve_folder(data_dir: str | Path, car: CarConfig) -> Path:
    """The car's own folder: DIR itself, or DIR/<car> when DIR holds one folder per car."""
    folder = Path(data_dir)
    if not list(folder.glob("*.csv")) and (folder / car.name).is_dir():
        return folder / car.name
    return folder


def load_car(data_dir: str | Path, car: CarConfig) -> list[Recording]:
    folder = resolve_folder(data_dir, car)
    if not folder.is_dir():
        raise NoData(f"Folder not found: {folder}")
    recs = load_folder(folder, car.name, car.tz_offset_min)
    if not recs:
        raise NoData(f"No trip CSV files in {folder} (export trips from the app first)")
    return recs


def _hours(frame: pd.DataFrame) -> float:
    return len(frame) * WINDOW_H


def _first_event_minutes(found: list[dict], trip_start: dict) -> dict:
    first: dict = {}
    for e in found:
        minutes = (e["started"] - trip_start[e["trip_id"]]).total_seconds() / 60
        first[e["trip_id"]] = min(first.get(e["trip_id"], minutes), minutes)
    return first


def evaluate(frame: pd.DataFrame, selections: dict[str, Selection],
             car: str) -> tuple[dict, dict[str, pd.DataFrame]]:
    """Trains on every day but the last, then checks the last day as it is (healthy)
    and with each synthetic fault written into it."""
    days = sorted(frame["day"].unique()) if len(frame) else []
    if len(days) < 2:
        return {"note": "insufficient data: evaluation needs at least 2 recording days"}, {}
    held_day = days[-1]
    train, held = frame[frame["day"] != held_day], frame[frame["day"] == held_day]
    trip_start = held.groupby("trip_id")["start"].min().to_dict()
    result = {"held_day": str(held_day), "train_days": len(days) - 1,
              "targets": {}, "faults": {}}
    holdout_models, scored_holdout = {}, {}
    for key, sel in selections.items():
        target = TARGETS[key]
        if sel.winner is None or len(usable(train, target)) < 50:
            continue
        model = freeze(train, target, sel, car)
        scored = score_frame(held, target, model)
        sure = scored[~scored["unsure"]]
        found = events(scored, model["threshold_k"], target.direction)
        hours = len(sure) * WINDOW_H
        steps = cusum(trip_means(scored)["mean_r"], model["trip_sigma"])
        result["targets"][key] = {
            "windows": int(len(scored)), "sure_hours": round(hours, 2),
            "unsure_pct": round(100 * scored["unsure"].mean(), 1) if len(scored) else None,
            "events": len(found),
            "alerts_per_hour": round(len(found) / hours, 2) if hours > 0 else None,
            "cusum_alarms": sum(1 for s in steps if s["alarm"]),
            "trips": int(scored["trip_id"].nunique()),
        }
        holdout_models[key], scored_holdout[key] = model, scored
    for fault, key in FAULT_TARGET.items():
        description = FAULTS[fault][1]
        if key not in holdout_models:
            result["faults"][fault] = {"target": key, "description": description,
                                       "status": "not evaluated: no frozen model for " + key}
            continue
        target, model = TARGETS[key], holdout_models[key]
        broken = inject(held, fault)
        scored = score_frame(broken, target, model)
        trips = sorted(scored.loc[~scored["unsure"], "trip_id"].unique())
        found = [e for e in events(scored, model["threshold_k"], target.direction)
                 if e["direction"] == FAULT_DIRECTION[fault]]
        first = _first_event_minutes(found, trip_start)
        result["faults"][fault] = {
            "target": key, "description": description, "status": "evaluated",
            "trips": len(trips), "detected_trips": len(first),
            "detection_rate": round(len(first) / len(trips), 2) if trips else None,
            "median_minutes_to_first_event":
                round(float(np.median(list(first.values()))), 1) if first else None,
            "note": broken.attrs.get("note", ""),
        }
    return result, scored_holdout


def run_car(data_dir: str | Path, car: CarConfig, *, allow_unchecked: bool = False,
            weather: WeatherClient | None, out_dir: str | Path) -> CarRun:
    recs = load_car(data_dir, car)
    gate = gate_trips(recs, allow_unchecked=allow_unchecked)
    frame = assemble(gate.accepted, car, weather)
    notes: list[str] = []
    selections: dict[str, Selection] = {}
    availability: dict[str, str] = {}
    models: dict[str, dict] = {}
    for key, target in TARGETS.items():
        ok, why = available(frame, target) if len(frame) else (False, "no accepted trips")
        availability[key] = why
        if not ok:
            selections[key] = Selection(key, "not_available", note=why)
            continue
        selections[key] = sel = select_model(frame, target)
        if sel.winner is not None:
            models[key] = freeze(frame, target, sel, car.name)
    if not models:
        notes.append("No model was frozen: insufficient data. Record more days and train again.")
    evaluation, holdout = evaluate(frame, selections, car.name) if len(frame) else (
        {"note": "insufficient data: no accepted trips"}, {})
    trips = trip_summary(frame, gate.accepted) if len(frame) else pd.DataFrame()
    run = CarRun(car=car, recordings=recs, gate=gate, frame=frame, selections=selections,
                 models=models, evaluation=evaluation, notes=notes,
                 availability=availability, trips=trips, holdout=holdout,
                 synthetic_data=bool(recs) and all(
                     r.meta.get("app_version") == "synthetic" for r in recs))
    write_outputs(run, Path(out_dir) / car.name)
    return run


def summary_dict(run: CarRun) -> dict:
    frame = run.frame
    return {
        "car": run.car.name,
        "synthetic_data": run.synthetic_data,
        "recordings": len(run.recordings),
        "accepted": len(run.gate.accepted),
        "rejected": run.gate.rejected,
        "days": int(frame["day"].nunique()) if len(frame) else 0,
        "hours": round(_hours(frame), 2),
        "sensor_errors_dropped": frame.attrs.get("suspicious", {}),
        "selections": {k: {"method": s.method, "winner": s.winner, "scores": s.scores,
                           "note": s.note} for k, s in run.selections.items()},
        "models": {k: {"algorithm": m["algorithm"], "threshold_k": m["threshold_k"],
                       "sigma": m["sigma"], "trained_windows": m["trained_windows"]}
                   for k, m in run.models.items()},
        "evaluation": run.evaluation,
        "notes": run.notes,
    }


def write_outputs(run: CarRun, out: Path) -> None:
    from .report import render, write_figures

    if out.exists():
        for old in out.glob("model_*.json"):
            old.unlink()
        shutil.rmtree(out / "figures", ignore_errors=True)
    out.mkdir(parents=True, exist_ok=True)
    for key, model in run.models.items():
        (out / f"model_{key}.json").write_text(json.dumps(model), encoding="utf-8")
    if len(run.frame):
        run.frame.to_csv(out / "windows.csv.gz", index=False, compression="gzip")
    (out / "summary.json").write_text(
        json.dumps(summary_dict(run), indent=2, default=str), encoding="utf-8")
    figures = write_figures(run, out / "figures")
    (out / "report.md").write_text(render(run, figures), encoding="utf-8")
