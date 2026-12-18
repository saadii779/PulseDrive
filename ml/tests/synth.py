"""Synthetic recordings with plausible petrol-car behaviour, for tests and demos.

Not real data: every report built from these says so.
"""
from __future__ import annotations

import math
from datetime import datetime, timedelta, timezone
from pathlib import Path

import numpy as np
import pandas as pd

from pulsedrive_ml.io import Recording
from pulsedrive_ml.names import PID_NAMES, NAME_PIDS

UNITS = {
    "rpm": "rpm", "speed": "km/h", "load": "%", "throttle": "%", "coolant": "degC",
    "shortTrim": "%", "longTrim": "%", "maf": "g/s", "intake": "degC",
    "batteryVoltage": "V", "fuelSystem": "", "ambient": "degC",
}

META_KEYS = [
    "car", "make", "model", "year", "transmission", "engine_cc", "vin", "trip_id",
    "started_utc", "ended_utc", "tz_offset_min", "end_reason", "tag", "mil_on",
    "dtc_count", "stored_codes", "pending_codes", "scan_utc", "note", "adapter",
    "adapter_identity", "protocol", "ecu", "resting_voltage_v", "resting_voltage_utc",
    "lat", "lon", "location_accuracy_m", "distance_km", "app_version",
]


def _speed_profile(minutes: float, rng: np.random.Generator) -> np.ndarray:
    """Seconds of speed: idle, city, highway, city, idle."""
    n = int(minutes * 60)
    speed = np.zeros(n)
    edges = [0.08, 0.40, 0.75, 0.93]
    for i in range(n):
        f = i / max(n - 1, 1)
        if f < edges[0] or f >= edges[3]:
            speed[i] = 0.0
        elif f < edges[1] or f >= edges[2]:
            speed[i] = 35 + 15 * math.sin(i / 40)
        else:
            speed[i] = 90 + 6 * math.sin(i / 90)
    return np.clip(speed + rng.normal(0, 1.0, n) * (speed > 0), 0, None)


def make_trip(
    start: datetime,
    minutes: float = 20,
    *,
    car: str = "Civic",
    ambient: float = 25.0,
    ac: str = "off",
    seed: int = 0,
    with_pid46: bool = True,
    with_maf: bool = True,
    with_fuel_system: bool = True,
    with_voltage: bool = True,
    scan: dict | None = None,
    tag: str = "normal",
    idle_offset: float = 0.0,
) -> Recording:
    """One trip sampled once a second per parameter, like the app's polling."""
    rng = np.random.default_rng(seed)
    scan = {"mil_on": "0", "dtc_count": "0", "stored_codes": "none",
            "pending_codes": "none"} if scan is None else scan
    speed = _speed_profile(minutes, rng)
    n = len(speed)
    ac_on = 1.0 if ac == "on" else 0.0
    rows = []
    coolant = ambient + 5
    for i in range(n):
        t = start + timedelta(seconds=i)
        v = speed[i]
        idle = v < 1
        rpm = (750 + 80 * ac_on + idle_offset if idle else 900 + v * 22) + rng.normal(0, 12)
        load = (20 + 4 * ac_on if idle else 24 + v * 0.3) + rng.normal(0, 1.5)
        throttle = (14.0 if idle else 14 + v * 0.22) + rng.normal(0, 0.5)
        # Warm-up toward the thermostat set point; heat and slow traffic add a little.
        target = 89 + max(0.0, ambient - 25) * (0.18 if v < 20 else 0.05) + 1.5 * ac_on
        coolant += (target - coolant) / (240 if coolant < 75 else 60)
        values = {
            "rpm": rpm, "speed": v, "load": load, "throttle": throttle,
            "coolant": coolant + rng.normal(0, 0.3),
            "shortTrim": rng.normal(0, 1.2), "longTrim": 1.5 + rng.normal(0, 0.2),
            "intake": ambient + 6 + rng.normal(0, 0.5),
        }
        if with_maf:
            # About 2.3 g/s at idle and 20 g/s at 90 km/h, like a 1.5–1.8 L petrol engine.
            values["maf"] = max(0.5, 0.0016 * rpm * load / 10 + rng.normal(0, 0.2))
        if with_voltage:
            values["batteryVoltage"] = 14.1 - 0.15 * ac_on + rng.normal(0, 0.03)
        if with_fuel_system:
            values["fuelSystem"] = 2.0 if coolant > 70 else 1.0
        if with_pid46:
            values["ambient"] = round(ambient)
        for j, (name, value) in enumerate(values.items()):
            at = t + timedelta(milliseconds=40 * j)
            rows.append({"time": pd.Timestamp(at), "name": name,
                         "value": float(value), "quality": "valid"})
    samples = pd.DataFrame(rows)
    events = pd.DataFrame(
        [{"time": pd.Timestamp(start + timedelta(seconds=2)), "type": "ac", "value": ac}]
        if ac in ("on", "off") else [],
        columns=["time", "type", "value"],
    )
    end = start + timedelta(seconds=n)
    iso = lambda d: d.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    meta = {k: "" for k in META_KEYS}
    meta.update({
        "car": car, "make": "Honda", "model": car, "year": "2021",
        "transmission": "automatic", "trip_id": f"{car}-{start:%Y%m%d%H%M}-{seed}",
        "started_utc": iso(start), "ended_utc": iso(end), "tz_offset_min": "300",
        "end_reason": "engine_off", "tag": tag, "scan_utc": iso(start) if scan else "",
        "adapter": "OBDII", "ecu": "7E8", "app_version": "synthetic",
    })
    meta.update(scan or {})
    return Recording(source="pulsedrive", path=Path(f"{meta['trip_id']}_raw.csv"),
                     car=car, meta=meta, samples=samples, events=events)


def make_days(car: str, days: int, trips_per_day: int = 3, minutes: float = 20,
              ambient: float = 25.0, start: datetime | None = None, **kw) -> list[Recording]:
    start = start or datetime(2026, 12, 1, 3, 0, tzinfo=timezone.utc)
    recs = []
    for d in range(days):
        for k in range(trips_per_day):
            t = start + timedelta(days=d, hours=3 * k)
            recs.append(make_trip(t, minutes, car=car, ambient=ambient + 3 * k - 2 * (d % 2),
                                  ac="on" if k % 2 else "off", seed=d * 10 + k, **kw))
    return recs


def write_pulsedrive_csv(rec: Recording, path: Path) -> Path:
    """Writes exactly the app's raw export format (see docs/CSV_FORMAT.md)."""
    lines = [f"# {k}: {rec.meta.get(k, '')}".rstrip() for k in META_KEYS]
    lines.append("kind,time_utc,time_ms,requested_ms,latency_ms,name,pid,value,unit,quality,ecu_source")
    rows = []
    for s in rec.samples.itertuples():
        ms = int(s.time.value // 1_000_000)
        pid = NAME_PIDS[s.name]
        pid_text = "ATRV" if pid < 0 else f"{pid:02X}"
        value = "" if pd.isna(s.value) else f"{s.value:.4f}".rstrip("0").rstrip(".")
        iso = s.time.strftime("%Y-%m-%dT%H:%M:%S.") + f"{s.time.microsecond // 1000:03d}Z"
        rows.append((ms, 0, f"sample,{iso},{ms},{ms - 40},40,{s.name},{pid_text},{value},"
                            f"{UNITS.get(s.name, '')},{s.quality},{'adapter' if pid < 0 else '7E8'}"))
    for e in rec.events.itertuples():
        ms = int(e.time.value // 1_000_000)
        iso = e.time.strftime("%Y-%m-%dT%H:%M:%S.") + f"{e.time.microsecond // 1000:03d}Z"
        value = "" if e.value is None or (isinstance(e.value, float) and math.isnan(e.value)) else e.value
        rows.append((ms, 1, f"event,{iso},{ms},,,{e.type},,{value},,,"))
    rows.sort(key=lambda r: (r[0], r[1]))
    lines.extend(r[2] for r in rows)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return path


def write_days(folder: Path, recs: list[Recording]) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    for rec in recs:
        write_pulsedrive_csv(rec, folder / rec.path.name)
    return folder
