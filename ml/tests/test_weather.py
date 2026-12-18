import math
from datetime import date, datetime, timezone

import pandas as pd
import pytest

from pulsedrive_ml.cars import CarConfig, load_cars
from pulsedrive_ml.io import Recording
from pulsedrive_ml.weather import WeatherClient, WeatherUnavailable, attach_ambient

DAY = date(2025, 11, 14)


def hourly_payload(values):
    return {"hourly": {
        "time": [f"2025-11-14T{h:02d}:00" for h in range(24)],
        "temperature_2m": values,
    }}


class FakeFetch:
    def __init__(self, archive, forecast=None, error=False):
        self.archive, self.forecast, self.error = archive, forecast, error
        self.urls = []

    def __call__(self, url):
        self.urls.append(url)
        if self.error:
            raise OSError("no internet")
        return self.archive if "archive-api" in url else self.forecast


def windows_at(*times, pid46=None):
    frame = pd.DataFrame({"start": pd.to_datetime(list(times), utc=True)})
    frame["ambient"] = pid46 if pid46 is not None else float("nan")
    return frame


def rec(meta=None):
    return Recording("autopulse", __import__("pathlib").Path("x.csv"), "Yaris",
                     meta or {}, pd.DataFrame(columns=["time", "name", "value", "quality"]))


YARIS = CarConfig(name="Yaris", folder="data/Yaris", source="autopulse",
                  transmission="automatic", lat=33.6844, lon=73.0479,
                  fallback_ambient_c=18.0)


def test_hourly_parses_and_caches(tmp_path):
    fetch = FakeFetch(hourly_payload([10.0 + h for h in range(24)]))
    client = WeatherClient(tmp_path, fetch=fetch)
    series = client.hourly(33.6844, 73.0479, DAY)
    assert len(series) == 24
    assert series.iloc[8] == 18.0
    assert str(series.index.tz) == "UTC"
    client.hourly(33.6844, 73.0479, DAY)
    assert len(fetch.urls) == 1
    assert "latitude=33.68" in fetch.urls[0] and "hourly=temperature_2m" in fetch.urls[0]


def test_archive_empty_falls_back_to_forecast(tmp_path):
    fetch = FakeFetch(hourly_payload([None] * 24), hourly_payload([20.0] * 24))
    series = WeatherClient(tmp_path, fetch=fetch).hourly(33.68, 73.05, DAY)
    assert series.iloc[0] == 20.0
    assert any("api.open-meteo.com/v1/forecast" in u for u in fetch.urls)


def test_weather_error_raises(tmp_path):
    with pytest.raises(WeatherUnavailable):
        WeatherClient(tmp_path, fetch=FakeFetch(None, error=True)).hourly(33.68, 73.05, DAY)


def test_ambient_prefers_pid46(tmp_path):
    client = WeatherClient(tmp_path, fetch=FakeFetch(hourly_payload([10.0] * 24)))
    frame = attach_ambient(windows_at("2025-11-14T08:30:00Z", pid46=27.0), rec(), YARIS, client)
    assert frame["ambient_c"].iloc[0] == 27.0
    assert frame["ambient_source"].iloc[0] == "pid46"


def test_ambient_uses_weather_interpolated(tmp_path):
    values = [10.0] * 24
    values[8], values[9] = 10.0, 12.0
    client = WeatherClient(tmp_path, fetch=FakeFetch(hourly_payload(values)))
    frame = attach_ambient(windows_at("2025-11-14T08:30:00Z"), rec(), YARIS, client)
    assert frame["ambient_c"].iloc[0] == pytest.approx(11.0, abs=0.01)
    assert frame["ambient_source"].iloc[0] == "weather"


def test_ambient_uses_recording_location_first(tmp_path):
    fetch = FakeFetch(hourly_payload([15.0] * 24))
    client = WeatherClient(tmp_path, fetch=fetch)
    attach_ambient(windows_at("2025-11-14T08:30:00Z"), rec({"lat": "31.52", "lon": "74.35"}),
                   YARIS, client)
    assert "latitude=31.52" in fetch.urls[0]


def test_ambient_offline_uses_fallback(tmp_path):
    client = WeatherClient(tmp_path, fetch=FakeFetch(None, error=True))
    frame = attach_ambient(windows_at("2025-11-14T08:30:00Z"), rec(), YARIS, client)
    assert frame["ambient_c"].iloc[0] == 18.0
    assert frame["ambient_source"].iloc[0] == "assumed"


def test_ambient_missing_skips_targets(tmp_path):
    bare = CarConfig(name="Alto", folder="data/Alto", source="pulsedrive",
                     transmission="manual")
    frame = attach_ambient(windows_at("2025-11-14T08:30:00Z"), rec(), bare, None)
    assert math.isnan(frame["ambient_c"].iloc[0])
    assert frame["ambient_source"].iloc[0] == "missing"


def test_load_cars_reads_example_config():
    cars = load_cars(__import__("pathlib").Path(__file__).resolve().parents[1] / "cars.json")
    assert cars["Yaris"].fallback_ambient_c == 18
    assert cars["Yaris"].lat == pytest.approx(33.6844)
    assert cars["Alto"].transmission == "manual"


def test_archive_error_falls_back_to_forecast(tmp_path):
    # Open-Meteo's archive answers HTTP 400 for dates past its range (checked live,
    # 11 Dec 2026); the forecast API must still be tried.
    from datetime import date
    from pulsedrive_ml.weather import ARCHIVE, WeatherClient

    def fetch(url):
        if url.startswith(ARCHIVE):
            raise OSError("HTTP Error 400: Bad Request")
        return {"hourly": {"time": [f"2026-12-12T{h:02d}:00" for h in range(24)],
                           "temperature_2m": [10.0 + h / 10 for h in range(24)]}}

    series = WeatherClient(tmp_path, fetch=fetch).hourly(33.68, 73.05, date(2026, 12, 12))
    assert len(series) == 24 and series.iloc[0] == 10.0
