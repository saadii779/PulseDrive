"""Per-car settings: where its recordings are, and what to assume when they lack
location or outside temperature (ml/cars.json)."""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path


@dataclass
class CarConfig:
    name: str
    folder: str
    source: str = "pulsedrive"  # or "autopulse" (Arslan's exports)
    transmission: str = "manual"
    lat: float | None = None
    lon: float | None = None
    tz_offset_min: int = 300  # Pakistan
    fallback_ambient_c: float | None = None
    note: str = ""


def load_cars(path: str | Path) -> dict[str, CarConfig]:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    return {item["name"]: CarConfig(**item) for item in data["cars"]}


def car_or_default(cars: dict[str, CarConfig], name: str) -> CarConfig:
    """A car missing from cars.json still runs, with no location or fallback."""
    return cars.get(name) or CarConfig(name=name, folder=f"data/{name}")
