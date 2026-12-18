from datetime import datetime, timezone

import math

from conftest import FIXTURES
from pulsedrive_ml.io import load_folder, load_recording
from pulsedrive_ml.state_check import labels
from synth import make_trip, write_pulsedrive_csv


def test_load_pulsedrive_golden():
    rec = load_recording(FIXTURES / "pulsedrive_raw_v2.csv")
    assert rec.source == "pulsedrive"
    assert rec.meta["car"] == "Civic"
    assert rec.meta["mil_on"] == "0"
    assert rec.meta["stored_codes"] == "none"
    assert list(rec.samples["name"]) == ["rpm", "coolant"]
    assert rec.samples["value"].tolist() == [812.0, 64.0]
    assert "gap_start" in set(rec.events["type"])
    states = rec.events[rec.events["type"] == "state"]
    assert states["value"].tolist() == ["idling"]
    assert labels([rec])["confusions"] == {("idling", "cityCruising"): 1}
    assert rec.trip_id == "trip-golden"
    assert rec.tz_offset_min == 300
    assert str(rec.day) == "2026-12-10"
    assert str(rec.samples["time"].dt.tz) == "UTC"


def test_autopulse_long(tmp_path):
    path = tmp_path / "yaris_2025-11-14.csv"
    path.write_text(
        "received_at_utc,requested_at_utc,pid,value,quality\n"
        "2025-11-14T05:00:00.100Z,2025-11-14T05:00:00.050Z,0C,812,valid\n"
        "2025-11-14T05:00:00.300Z,2025-11-14T05:00:00.250Z,0D,0,valid\n",
        encoding="utf-8",
    )
    rec = load_recording(path, car="Yaris")
    assert rec.source == "autopulse"
    assert rec.car == "Yaris"
    assert list(rec.samples["name"]) == ["rpm", "speed"]
    assert rec.trip_id == "yaris_2025-11-14"
    assert rec.meta.get("scan_utc", "") == ""


def test_autopulse_long_variants(tmp_path):
    path = tmp_path / "variant.csv"
    path.write_bytes(
        "﻿received_at_utc,pid,value,quality\n"
        "2025-11-14T05:00:00Z,0x0C,812,valid\n"
        "2025-11-14T05:00:01Z,0x0C,,noData\n"
        "2025-11-14T05:00:02Z,05,71,valid\n".encode("utf-8")
    )
    rec = load_recording(path, car="Yaris")
    assert len(rec.samples) == 3
    assert list(rec.samples["name"]) == ["rpm", "rpm", "coolant"]
    assert math.isnan(rec.samples["value"].iloc[1])
    assert rec.samples["quality"].iloc[1] == "noData"


def test_autopulse_wide(tmp_path):
    path = tmp_path / "wide.csv"
    path.write_text(
        "timestamp_utc,rpm,speed\n"
        "2025-11-14T05:00:00Z,800,0\n"
        "2025-11-14T05:00:01Z,820,3\n",
        encoding="utf-8",
    )
    rec = load_recording(path, car="Yaris")
    assert len(rec.samples) == 4
    assert set(rec.samples["name"]) == {"rpm", "speed"}


def test_load_folder_skips_grid_and_sorts(tmp_path):
    late = make_trip(datetime(2026, 12, 2, 4, tzinfo=timezone.utc), 2, seed=1)
    early = make_trip(datetime(2026, 12, 1, 4, tzinfo=timezone.utc), 2, seed=2)
    write_pulsedrive_csv(late, tmp_path / "b_raw.csv")
    write_pulsedrive_csv(early, tmp_path / "a_raw.csv")
    (tmp_path / "b_1s.csv").write_text("time_utc,t_s\n", encoding="utf-8")
    recs = load_folder(tmp_path, car="Civic")
    assert [r.trip_id for r in recs] == [early.trip_id, late.trip_id]


def test_synth_roundtrip(tmp_path):
    rec = make_trip(datetime(2026, 12, 1, 4, tzinfo=timezone.utc), 2, ac="on")
    path = write_pulsedrive_csv(rec, tmp_path / "t_raw.csv")
    back = load_recording(path)
    assert len(back.samples) == len(rec.samples)
    assert set(back.samples["name"]) == set(rec.samples["name"])
    assert back.events["value"].tolist() == ["on"]
