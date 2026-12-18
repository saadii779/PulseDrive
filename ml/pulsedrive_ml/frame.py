"""Turns recordings into one table of windows ready for the models."""
from __future__ import annotations

import pandas as pd

from .cars import CarConfig
from .context import driving_state
from .io import Recording
from .plausibility import counts
from .targets import prepare
from .weather import WeatherClient, attach_ambient
from .windows import build_windows


def assemble(recs: list[Recording], car: CarConfig,
             client: WeatherClient | None) -> pd.DataFrame:
    parts = []
    dropped: dict[str, int] = {}
    for rec in recs:
        for name, n in counts(rec.samples).items():
            dropped[name] = dropped.get(name, 0) + n
        windows = build_windows(rec)
        if windows.empty:
            continue
        windows = attach_ambient(windows, rec, car, client)
        windows["state"] = driving_state(windows)
        parts.append(windows)
    if not parts:
        empty = pd.DataFrame()
        empty.attrs["suspicious"] = dropped
        return empty
    frame = prepare(pd.concat(parts, ignore_index=True))
    frame.attrs["suspicious"] = dropped
    return frame
