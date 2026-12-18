import json
from datetime import datetime, timezone

import pandas as pd
import pytest

from pulsedrive_ml.cli import main
from synth import make_days, write_days


@pytest.fixture(scope="module")
def data(tmp_path_factory):
    root = tmp_path_factory.mktemp("cli")
    write_days(root / "Civic", make_days("Civic", 4, trips_per_day=3, minutes=15))
    return root


@pytest.fixture(scope="module")
def trained(data):
    out = data / "out"
    code = main(["train", "--data", str(data / "Civic"), "--car", "Civic",
                 "--out", str(out), "--no-weather"])
    assert code == 0
    return out / "Civic"


def test_cli_check_prints_summary(data, capsys):
    assert main(["check", "--data", str(data / "Civic"), "--car", "Civic"]) == 0
    out = capsys.readouterr().out
    assert "Days: 4" in out
    assert "Trips: 12" in out
    assert "coolant (E12): ready" in out
    assert "Sensor errors dropped: none" in out
    assert "Driving state: no recorded states" in out


def test_cli_train_end_to_end(trained):
    for key in ("coolant", "charging", "trim", "idle", "maf"):
        assert (trained / f"model_{key}.json").exists(), key
    report = (trained / "report.md").read_text(encoding="utf-8")
    assert "Synthetic faults" in report
    assert "synthetic: software check, not real-fault accuracy" in report
    assert "Synthetic test data" in report  # the recordings themselves are generated
    assert "Readings dropped as sensor errors: none" in report
    assert "## 8. Driving-state check" in report
    assert "## 9. Limits" in report
    assert "No driving states were recorded" in report
    summary = json.loads((trained / "summary.json").read_text(encoding="utf-8"))
    assert summary["selections"]["coolant"]["method"] == "leave_one_day_out"
    assert summary["evaluation"]["faults"]["fan"]["detected_trips"] >= 1
    assert (trained / "windows.csv.gz").exists()
    assert list((trained / "figures").glob("*.png"))


def test_cli_train_single_day(tmp_path):
    write_days(tmp_path / "Alto", make_days("Alto", 1, trips_per_day=2, minutes=12))
    code = main(["train", "--data", str(tmp_path / "Alto"), "--car", "Alto",
                 "--out", str(tmp_path / "out"), "--no-weather"])
    assert code == 0
    report = (tmp_path / "out" / "Alto" / "report.md").read_text(encoding="utf-8")
    assert "insufficient data" in report
    assert not list((tmp_path / "out" / "Alto").glob("model_*.json"))


def test_cli_train_empty_folder_fails_cleanly(tmp_path, capsys):
    (tmp_path / "empty").mkdir()
    assert main(["train", "--data", str(tmp_path / "empty"), "--car", "Civic",
                 "--out", str(tmp_path / "out"), "--no-weather"]) == 2
    assert "No trip CSV files" in capsys.readouterr().err


def test_cli_score_uses_frozen_models(data, trained):
    new = data / "new"
    start = datetime(2026, 12, 10, 3, 0, tzinfo=timezone.utc)
    write_days(new, make_days("Civic", 1, trips_per_day=2, minutes=15, start=start))
    code = main(["score", "--data", str(new), "--car", "Civic", "--models", str(trained),
                 "--out", str(data / "scored"), "--no-weather"])
    assert code == 0
    scores = pd.read_csv(data / "scored" / "Civic" / "scores.csv")
    assert "unsure" in scores.columns and len(scores) > 0
    assert {"coolant", "charging", "trim", "idle"} <= set(scores["target"])
    assert (data / "scored" / "Civic" / "events.csv").exists()


def test_cli_accept_copies(trained, tmp_path):
    code = main(["accept", "--car", "Civic", "--out", str(trained.parent),
                 "--dest", str(tmp_path / "models")])
    assert code == 0
    copied = sorted(p.name for p in (tmp_path / "models" / "Civic").glob("model_*.json"))
    assert copied == sorted(p.name for p in trained.glob("model_*.json"))


def test_cli_accept_without_models_fails(tmp_path):
    assert main(["accept", "--car", "Civic", "--out", str(tmp_path),
                 "--dest", str(tmp_path / "models")]) == 1


def test_cli_score_with_nothing_scorable_fails_cleanly(data, trained, tmp_path, capsys):
    # New trips without outside temperature: every frozen model needs it except trim.
    from pulsedrive_ml.cli import main as run
    start = datetime(2026, 12, 11, 3, 0, tzinfo=timezone.utc)
    write_days(tmp_path / "new", make_days("Civic", 1, trips_per_day=1, minutes=12,
                                           start=start, with_pid46=False,
                                           with_fuel_system=False, with_voltage=False))
    only_coolant = tmp_path / "models"
    only_coolant.mkdir()
    (only_coolant / "model_coolant.json").write_text(
        (trained / "model_coolant.json").read_text(encoding="utf-8"), encoding="utf-8")
    code = run(["score", "--data", str(tmp_path / "new"), "--car", "Civic",
                "--models", str(only_coolant), "--out", str(tmp_path / "out"),
                "--no-weather", "--cars", str(tmp_path / "none.json")])
    assert code == 1
    assert "Nothing could be scored" in capsys.readouterr().err
