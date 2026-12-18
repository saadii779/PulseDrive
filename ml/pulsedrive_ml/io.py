"""Loads trip recordings.

Two formats:
- PulseDrive raw export (docs/CSV_FORMAT.md): '# key: value' lines, then one row per
  reading or event.
- AutoPulseAI exports (Arslan's Yaris recordings): long rows with received_at_utc,
  requested_at_utc, pid (hex), value, quality; or wide rows with timestamp_utc and one
  column per parameter.
"""
from __future__ import annotations

import io as _io
from dataclasses import dataclass, field
from datetime import date, timedelta
from pathlib import Path

import pandas as pd

from .names import pid_name

SAMPLE_COLUMNS = ["time", "name", "value", "quality"]
EVENT_COLUMNS = ["time", "type", "value"]


@dataclass
class Recording:
    source: str
    path: Path
    car: str
    meta: dict[str, str]
    samples: pd.DataFrame
    events: pd.DataFrame = field(
        default_factory=lambda: pd.DataFrame(columns=EVENT_COLUMNS)
    )

    @property
    def trip_id(self) -> str:
        return self.meta.get("trip_id") or self.path.stem.removesuffix("_raw")

    @property
    def tz_offset_min(self) -> int:
        try:
            return int(self.meta.get("tz_offset_min") or 300)
        except ValueError:
            return 300

    @property
    def start(self) -> pd.Timestamp:
        return self.samples["time"].min()

    @property
    def day(self) -> date:
        """Local calendar day of the first reading (Pakistan time by default)."""
        return (self.start + timedelta(minutes=self.tz_offset_min)).date()


def _utc(values) -> pd.Series:
    return pd.to_datetime(values, utc=True, format="ISO8601")


def _load_pulsedrive(path: Path, text: str, car: str | None) -> Recording:
    meta: dict[str, str] = {}
    lines = text.splitlines()
    body_start = 0
    for i, line in enumerate(lines):
        if not line.startswith("#"):
            body_start = i
            break
        key, _, value = line[1:].partition(":")
        meta[key.strip()] = value.strip()
    table = pd.read_csv(
        _io.StringIO("\n".join(lines[body_start:])),
        dtype={"pid": str, "value": str, "name": str, "quality": str, "kind": str},
        keep_default_na=False,
    )
    times = pd.to_datetime(table["time_ms"].astype("int64"), unit="ms", utc=True)
    is_sample = table["kind"] == "sample"
    samples = pd.DataFrame({
        "time": times[is_sample].to_numpy(),
        "name": table.loc[is_sample, "name"].to_numpy(),
        "value": pd.to_numeric(table.loc[is_sample, "value"], errors="coerce").to_numpy(),
        "quality": table.loc[is_sample, "quality"].to_numpy(),
    })
    samples["time"] = pd.to_datetime(samples["time"], utc=True)
    events = pd.DataFrame({
        "time": times[~is_sample].to_numpy(),
        "type": table.loc[~is_sample, "name"].to_numpy(),
        "value": table.loc[~is_sample, "value"].replace("", None).to_numpy(),
    })
    events["time"] = pd.to_datetime(events["time"], utc=True)
    return Recording("pulsedrive", path, car or meta.get("car") or path.parent.name,
                     meta, samples, events)


def _load_autopulse(path: Path, text: str, car: str | None) -> Recording:
    table = pd.read_csv(_io.StringIO(text), dtype=str, keep_default_na=False)
    columns = set(table.columns)
    if "timestamp_utc" in columns:  # wide
        times = _utc(table["timestamp_utc"])
        parts = []
        for column in table.columns:
            name = pid_name(column)
            if column == "timestamp_utc" or name is None:
                continue
            values = pd.to_numeric(table[column], errors="coerce")
            parts.append(pd.DataFrame({
                "time": times, "name": name, "value": values,
                "quality": values.notna().map({True: "valid", False: "noData"}),
            }))
        samples = pd.concat(parts, ignore_index=True) if parts else pd.DataFrame(
            columns=SAMPLE_COLUMNS)
    else:  # long
        time_column = "received_at_utc" if "received_at_utc" in columns else "requested_at_utc"
        if time_column not in columns or "pid" not in columns:
            raise ValueError(f"{path.name}: not a recognised recording CSV")
        names = table["pid"].map(lambda p: pid_name(p.replace("0x", "").replace("0X", "")))
        keep = names.notna()
        values = pd.to_numeric(table["value"], errors="coerce")
        quality = (table["quality"] if "quality" in columns
                   else values.notna().map({True: "valid", False: "noData"}))
        samples = pd.DataFrame({
            "time": _utc(table.loc[keep, time_column]),
            "name": names[keep],
            "value": values[keep],
            "quality": quality[keep],
        }).reset_index(drop=True)
    samples = samples.sort_values("time", kind="stable").reset_index(drop=True)
    meta = {"car": car or path.parent.name, "trip_id": path.stem}
    return Recording("autopulse", path, meta["car"], meta, samples,
                     pd.DataFrame(columns=EVENT_COLUMNS))


def load_recording(path: str | Path, car: str | None = None,
                   tz_offset_min: int = 300) -> Recording:
    path = Path(path)
    text = path.read_text(encoding="utf-8-sig")
    if text.startswith("#"):
        rec = _load_pulsedrive(path, text, car)
    else:
        rec = _load_autopulse(path, text, car)
        rec.meta.setdefault("tz_offset_min", str(tz_offset_min))
    if car:
        rec.car = car
    return rec


def load_folder(folder: str | Path, car: str, tz_offset_min: int = 300) -> list[Recording]:
    """Every trip CSV in a folder, oldest first. The 1-second Excel files are skipped."""
    folder = Path(folder)
    recs = [
        load_recording(p, car=car, tz_offset_min=tz_offset_min)
        for p in sorted(folder.glob("*.csv"))
        if not p.name.endswith("_1s.csv")
    ]
    recs = [r for r in recs if len(r.samples)]
    return sorted(recs, key=lambda r: r.start)
