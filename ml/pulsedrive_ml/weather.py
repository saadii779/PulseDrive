"""Outside temperature for every window.

Priority: the car's own sensor (PID 46) → Open-Meteo hourly temperature at the trip's
location (cached) → the car's fallback value from cars.json, flagged "assumed" →
missing. Without an outside temperature, the models that need it are skipped.
"""
from __future__ import annotations

import json
import urllib.request
from collections.abc import Callable
from datetime import date
from pathlib import Path

import numpy as np
import pandas as pd

from .cars import CarConfig
from .io import Recording

ARCHIVE = "https://archive-api.open-meteo.com/v1/archive"
FORECAST = "https://api.open-meteo.com/v1/forecast"


class WeatherUnavailable(Exception):
    pass


def _http_json(url: str) -> dict:
    with urllib.request.urlopen(url, timeout=20) as response:  # noqa: S310 (fixed host)
        return json.loads(response.read().decode("utf-8"))


class WeatherClient:
    def __init__(self, cache_dir: str | Path, fetch: Callable[[str], dict] | None = None):
        self.cache_dir = Path(cache_dir)
        self.fetch = fetch or _http_json

    def _url(self, base: str, lat: float, lon: float, day: date) -> str:
        return (f"{base}?latitude={lat:.4f}&longitude={lon:.4f}&start_date={day}"
                f"&end_date={day}&hourly=temperature_2m&timezone=UTC")

    def hourly(self, lat: float, lon: float, day: date) -> pd.Series:
        """Hourly temperature (°C) for one UTC day, indexed by UTC time."""
        cache = self.cache_dir / f"om_{lat:.2f}_{lon:.2f}_{day}.json"
        if cache.exists():
            payload = json.loads(cache.read_text(encoding="utf-8"))
        else:
            payload, problem = None, f"No temperature for {day}"
            # The archive can lag or refuse dates past its range (HTTP 400); recent days
            # then come from the forecast API.
            for base in (ARCHIVE, FORECAST):
                try:
                    candidate = self.fetch(self._url(base, lat, lon, day))
                except Exception as error:  # network, HTTP, JSON
                    problem = str(error)
                    continue
                values = (candidate or {}).get("hourly", {}).get("temperature_2m") or []
                if any(v is not None for v in values):
                    payload = candidate
                    break
            if payload is None:
                raise WeatherUnavailable(problem)
            self.cache_dir.mkdir(parents=True, exist_ok=True)
            cache.write_text(json.dumps(payload), encoding="utf-8")
        hourly = payload["hourly"]
        index = pd.to_datetime(hourly["time"]).tz_localize("UTC")
        return pd.Series(pd.to_numeric(hourly["temperature_2m"], errors="coerce"),
                         index=index).dropna()


def _float(text: str | None) -> float | None:
    try:
        return float(text) if text not in (None, "") else None
    except ValueError:
        return None


def attach_ambient(windows: pd.DataFrame, rec: Recording, car: CarConfig,
                   client: WeatherClient | None) -> pd.DataFrame:
    """Adds ambient_c and ambient_source ('pid46', 'weather', 'assumed', 'missing')."""
    frame = windows.copy()
    n = len(frame)
    ambient = np.full(n, np.nan)
    source = np.array(["missing"] * n, dtype=object)
    if "ambient" in frame:
        own = frame["ambient"].to_numpy(dtype=float)
        has = ~np.isnan(own)
        ambient[has], source[has] = own[has], "pid46"
    need = np.isnan(ambient)
    lat = _float(rec.meta.get("lat")) or car.lat
    lon = _float(rec.meta.get("lon")) or car.lon
    if need.any() and client is not None and lat is not None and lon is not None:
        try:
            mid = frame["start"] + pd.Timedelta(seconds=2.5)
            days = sorted({t.date() for t in mid[need]})
            series = pd.concat([client.hourly(lat, lon, d) for d in days]).sort_index()
            x = series.index.astype("int64").to_numpy() / 1e9
            values = np.interp(mid.astype("int64").to_numpy() / 1e9, x, series.to_numpy())
            ambient[need], source[need] = values[need], "weather"
        except WeatherUnavailable:
            pass
    need = np.isnan(ambient)
    if need.any() and car.fallback_ambient_c is not None:
        ambient[need], source[need] = float(car.fallback_ambient_c), "assumed"
    frame["ambient_c"] = ambient
    frame["ambient_source"] = source
    return frame
