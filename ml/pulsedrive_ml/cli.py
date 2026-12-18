"""Command line: python -m pulsedrive_ml <check|weather|train|score|accept> ...

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile):
one command per stage, run from a terminal or a Colab cell.
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

import pandas as pd

from .cars import CarConfig, car_or_default, load_cars
from .cusum import cusum, trip_means
from .frame import assemble
from .gate import gate_trips
from .pipeline import NoData, load_car, run_car
from .score import events, score_frame
from .state_check import describe, labels, parity
from .targets import TARGETS, available, usable
from .weather import WeatherClient, WeatherUnavailable

ML_ROOT = Path(__file__).resolve().parents[1]
SIGNALS = ["rpm", "speed", "load", "throttle", "coolant", "intake", "maf", "shortTrim",
           "longTrim", "batteryVoltage", "fuelSystem", "ambient"]


def _car(args) -> CarConfig:
    cars = load_cars(args.cars) if Path(args.cars).exists() else {}
    return car_or_default(cars, args.car)


def _offline(url: str) -> dict:
    raise WeatherUnavailable("check uses cached weather only")


def _weather(args, offline: bool = False) -> WeatherClient | None:
    if getattr(args, "no_weather", False):
        return None
    return WeatherClient(args.cache, fetch=_offline if offline else None)


def cmd_check(args) -> int:
    car = _car(args)
    recs = load_car(args.data, car)
    gate = gate_trips(recs, allow_unchecked=args.allow_unchecked)
    every = assemble(recs, car, _weather(args, offline=True))
    frame = assemble(gate.accepted, car, _weather(args, offline=True))
    print(f"Car: {car.name} ({car.source}, {car.transmission})")
    print(f"Trips: {len(recs)}   Hours: {len(every) * 5 / 3600:.1f}   "
          f"Days: {every['day'].nunique() if len(every) else 0}")
    print(f"Gate: {len(gate.accepted)} accepted, {len(gate.rejected)} left out")
    dropped = every.attrs.get("suspicious", {})
    print("Sensor errors dropped: " + (", ".join(f"{n} {c}" for n, c in sorted(dropped.items()))
                                       if dropped else "none"))
    print(describe(parity(recs), labels(recs)))
    for reason, n in pd.Series(gate.rejected, dtype=object).value_counts().items():
        hint = ("  (no engine-light scan in these files; add --allow-unchecked only if "
                "the car was healthy)") if reason == "unchecked" else ""
        print(f"  {reason}: {n}{hint}")
    if len(frame):
        print("Coverage (share of 5 s windows with a reading):")
        print("  " + "  ".join(f"{s} {100 * frame[s].notna().mean():.0f}%"
                               for s in SIGNALS if s in frame))
        share = frame["ambient_source"].value_counts(normalize=True) * 100
        print("Ambient: " + ", ".join(f"{s} {v:.0f}%" for s, v in share.items())
              + "   (weather from cache only; run `weather` to fill it)")
    print("Targets:")
    for key, target in TARGETS.items():
        ok, why = available(frame, target) if len(frame) else (False, "no accepted trips")
        if ok:
            data = usable(frame, target)
            print(f"  {key} ({target.family}): ready — {len(data)} windows on "
                  f"{data['day'].nunique()} day(s)")
        else:
            print(f"  {key} ({target.family}): not available — {why}")
    return 0


def cmd_weather(args) -> int:
    car = _car(args)
    recs = load_car(args.data, car)
    client = WeatherClient(args.cache)
    wanted = set()
    for rec in recs:
        lat = float(rec.meta.get("lat") or car.lat or "nan")
        lon = float(rec.meta.get("lon") or car.lon or "nan")
        if lat != lat or lon != lon:
            print(f"  {rec.trip_id}: no location in the file or cars.json; skipped")
            continue
        wanted |= {(round(lat, 2), round(lon, 2), t.date())
                   for t in rec.samples["time"].dt.floor("D").unique()}
    failed = 0
    for lat, lon, day in sorted(wanted):
        try:
            series = client.hourly(lat, lon, day)
            print(f"  {day} at {lat},{lon}: {series.min():.1f} to {series.max():.1f} °C")
        except WeatherUnavailable as err:
            failed += 1
            print(f"  {day} at {lat},{lon}: unavailable ({err})")
    print(f"Weather cached for {len(wanted) - failed} of {len(wanted)} day(s) in {args.cache}")
    return 0 if failed == 0 else 1


def cmd_train(args) -> int:
    car = _car(args)
    run = run_car(args.data, car, allow_unchecked=args.allow_unchecked,
                  weather=_weather(args), out_dir=args.out)
    out = Path(args.out) / car.name
    print(f"{car.name}: {len(run.gate.accepted)} of {len(run.recordings)} trips used.")
    for key, sel in run.selections.items():
        state = f"{sel.winner} ({sel.method})" if sel.winner else (sel.note or sel.method)
        print(f"  {key}: {state}")
    print(f"Report: {out / 'report.md'}")
    if run.models:
        print(f"When the report looks right: python -m pulsedrive_ml accept --car {car.name}")
    return 0


def _load_models(folder: Path, car: str) -> list[dict]:
    if not list(folder.glob("model_*.json")) and (folder / car).is_dir():
        folder = folder / car
    return [json.loads(p.read_text(encoding="utf-8")) for p in sorted(folder.glob("model_*.json"))]


def cmd_score(args) -> int:
    car = _car(args)
    models = _load_models(Path(args.models), car.name)
    if not models:
        print(f"No model_*.json in {args.models}. Train and accept first.", file=sys.stderr)
        return 2
    recs = [r for r in load_car(args.data, car)
            if (r.samples["time"].max() - r.samples["time"].min()).total_seconds() >= 60]
    frame = assemble(recs, car, _weather(args))
    scored_all, found_all = [], []
    for model in models:
        target = TARGETS[model["target"]]
        if not available(frame, target)[0]:
            print(f"  {target.key}: not scored — {available(frame, target)[1]}")
            continue
        scored = score_frame(frame, target, model)
        scored.insert(0, "target", target.key)
        found = events(scored, model["threshold_k"], target.direction)
        for e in found:
            found_all.append({"target": target.key, "kind": "window", **e})
        means = trip_means(scored)
        for row, step in zip(means.itertuples(), cusum(means["mean_r"], model["trip_sigma"])):
            if step["alarm"]:
                found_all.append({"target": target.key, "kind": "cusum",
                                  "trip_id": row.trip_id, "started": row.start,
                                  "direction": step["alarm"]})
        scored_all.append(scored)
        print(f"  {target.key}: {len(scored)} windows, "
              f"{100 * scored['unsure'].mean():.0f}% unsure, {len(found)} events")
    if not scored_all:
        print("Nothing could be scored: these recordings lack a signal every model "
              "needs (see the lines above).", file=sys.stderr)
        return 1
    out = Path(args.out) / car.name
    out.mkdir(parents=True, exist_ok=True)
    pd.concat(scored_all, ignore_index=True).to_csv(out / "scores.csv", index=False)
    pd.DataFrame(found_all, columns=["target", "kind", "trip_id", "started", "ended",
                                     "windows", "peak_z", "direction"]).to_csv(
        out / "events.csv", index=False)
    print(f"Wrote {out / 'scores.csv'} and {out / 'events.csv'}")
    return 0


def cmd_accept(args) -> int:
    source = Path(args.out) / args.car
    models = sorted(source.glob("model_*.json"))
    if not models:
        print(f"No model_*.json in {source}. Run train first.", file=sys.stderr)
        return 1
    dest = Path(args.dest) / args.car
    dest.mkdir(parents=True, exist_ok=True)
    for old in dest.glob("model_*.json"):
        old.unlink()
    for path in models:
        shutil.copy2(path, dest / path.name)
    print(f"Accepted {len(models)} model(s) into {dest}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python -m pulsedrive_ml",
                                     description="PulseDrive per-car baseline training.")
    sub = parser.add_subparsers(dest="command", required=True)

    def common(p, data=True):
        if data:
            p.add_argument("--data", required=True, help="folder of the car's trip CSVs")
        p.add_argument("--car", required=True, help="car name as in cars.json")
        p.add_argument("--cars", default=str(ML_ROOT / "cars.json"))
        p.add_argument("--cache", default=str(ML_ROOT / "cache"))

    p = sub.add_parser("check", help="summarise recordings without training")
    common(p)
    p.add_argument("--allow-unchecked", action="store_true")
    p.set_defaults(func=cmd_check)

    p = sub.add_parser("weather", help="download hourly outside temperature into the cache")
    common(p)
    p.set_defaults(func=cmd_weather)

    p = sub.add_parser("train", help="select, freeze and evaluate the models")
    common(p)
    p.add_argument("--out", default=str(ML_ROOT / "output"))
    p.add_argument("--allow-unchecked", action="store_true")
    p.add_argument("--no-weather", action="store_true")
    p.set_defaults(func=cmd_train)

    p = sub.add_parser("score", help="score new recordings with frozen models")
    common(p)
    p.add_argument("--models", required=True)
    p.add_argument("--out", default=str(ML_ROOT / "output" / "scored"))
    p.add_argument("--no-weather", action="store_true")
    p.set_defaults(func=cmd_score)

    p = sub.add_parser("accept", help="copy trained models into ml/models/<car>/")
    common(p, data=False)
    p.add_argument("--out", default=str(ML_ROOT / "output"))
    p.add_argument("--dest", default=str(ML_ROOT / "models"))
    p.set_defaults(func=cmd_accept)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return args.func(args)
    except NoData as err:
        print(str(err), file=sys.stderr)
        return 2
