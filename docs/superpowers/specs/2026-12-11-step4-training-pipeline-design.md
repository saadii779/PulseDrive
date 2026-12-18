# Step 4 design: engine-light check in the app, and the training pipeline

Date: 11 Dec 2026. Status: waiting for Saad's approval.
Epics: E2 (read codes only), E3 (context), E4 (baseline engine), E12–E15 (the four fault families).

## Why

Saad's scope for now: **an app that collects data from the cars, and a way to train the
models on that data.** Cloud login, the workshop portal and the AI assistant wait.

The app part is almost done (Step 3). What is missing:
1. A record of whether the car already had a fault when a trip was recorded, so faulty
   trips never become "normal" in the baseline.
2. The Python side that turns recordings into trained, evaluated, frozen models for the
   four fault families.

Saad chose to follow the approach his friend Arslan used in AutoPulseAI (permission
given): a Python package in `ml/` with a command line, held-out-day validation, a frozen
baseline, three-window persistence, and saying nothing when unsure. PulseDrive adds:
- outside temperature and AC as conditions;
- four targets instead of only MAF;
- CUSUM across trips;
- trip-level checks: warm-up, resting voltage, fuel economy.

**Success:**
- `python -m pulsedrive_ml train --data data/Civic` on Saad's laptop or Google Colab
  produces, for each car:
  - one frozen model per fault family;
  - a report (Markdown + charts) with prediction error on held-out days, false alarms
    per hour on healthy data, and synthetic fault tests;
  - JSON model files the app can load later.
- It runs today on Arslan's Yaris recordings, and on the team's cars as data arrives.

## Goals

- **App:** at each trip start, read the engine light (MIL) state and the stored and
  pending trouble codes, and save them with the trip and in the CSV. Read only.
- **Python:**
  - load PulseDrive CSVs and Arslan's AutoPulseAI CSVs;
  - fill in the outside temperature;
  - build 5-second windows;
  - tag the driving state;
  - keep only healthy trips;
  - train and compare candidate models per fault family;
  - calibrate thresholds;
  - score with persistence, CUSUM and abstention;
  - evaluate;
  - export.

## Non-goals (later)

- Running the models inside the app and showing alerts (E5): the next step, once real
  data shows the models work.
- Cloud sync, login, the workshop portal, the AI assistant, the service log.
- Claims of real fault-detection accuracy. Without confirmed faults, the report says
  "healthy-data error and false alarms" and "synthetic fault tests", nothing more.
  Real fault labels come from the partner workshop's before/after-repair recordings.

## Anti-goals

- **Training on a faulty car.** Trips with the MIL on, stored codes, or the tags
  `known_fault` or `test` are never training data.
- **Filling in missing readings.** A window without the readings a target needs is
  skipped, never zero-filled or guessed (Arslan's rule).
- **Scoring outside the training conditions.** A window whose conditions were never
  seen in training is reported "unsure", not scored.
- **Retraining automatically** on new data. That would teach a developing fault as
  normal. Re-baselining is an explicit command that makes a new version.

## Approaches considered (Saad picked A)

| | What | Trade-off |
|---|---|---|
| **A (chosen: "jo dost ne use kiya")** | Python package + command line in `ml/`, pytest, plus one notebook that calls it (laptop or Colab) | Testable, shareable by 3 people, easy to defend in the viva |
| B | Jupyter notebooks only | Quick to show, but untestable and messy to share |
| C | Training inside the app | No scikit-learn on the phone, and the report says Python |

## Design

### 1. App: engine-light and code check (Dart)

**When.** When a trip starts, the recorder asks the controller for a scan. It sends
`0101`, `03` and `07`, which are already allowed. The commands go through the same
serial queue as polling, so polling pauses for about a second.

**Parsing.**
- `0101` byte A: bit 7 is the MIL, bits 0–6 are the number of stored codes.
- `03` and `07` list the codes:
  - **CAN:** a count byte, then pairs; multi-frame replies are joined as for the VIN.
  - **ISO 9141 / KWP:** three pairs per line; `00 00` is padding.
- A pair decodes to P/C/B/U plus 4 digits, for example `0133` → P0133.

**Storage** (DB version 2 migration, new `trips` columns):
- `mil_on` (0/1/null);
- `dtc_count`;
- `stored_codes` (comma-separated);
- `pending_codes`;
- `scan_at`.

If the scan fails or the ECU does not answer, the columns stay null, meaning
"unknown". Unknown is not healthy: the training gate treats it as not-checked, and a
switch decides whether to allow it.

**Shown in:**
- the trip detail, as "Engine light: off · No stored codes", "Engine light: ON · P0133",
  or "Not checked";
- the CSV metadata: `mil_on`, `dtc_count`, `stored_codes`, `pending_codes`;
- the car report, which gets the same line.

**Never sent:** mode 04 (clear codes).

### 2. Python package `ml/pulsedrive_ml/`

The package takes AutoPulseAI's `ml/model.py` and `ml/driving_context/` as its
starting point, with credit in each file header.

| Module | Job |
|---|---|
| `io.py` | Load a PulseDrive raw CSV: `#` metadata, long rows, events. Load an AutoPulseAI CSV: long (`received_at_utc`, `requested_at_utc`, `pid` hex, `value`, `quality`) or wide (`timestamp_utc` + columns). Either way it returns one `Recording` with `meta`, `samples` and `events` |
| `cars.py` | `ml/cars.json`: per car its name, folder, transmission, default lat/lon (for recordings with no location, such as Arslan's) and fuel type (petrol) |
| `weather.py` | Open-Meteo hourly `temperature_2m` by lat/lon/date, cached in `ml/cache/`. Ambient per window: PID 46 if the car gives it, else the weather interpolated to the window, else missing |
| `windows.py` | Non-overlapping 5 s windows per trip. Each parameter is the mean of its valid readings in the window. Windows never cross a gap event. AC comes from events (unknown → missing). The closed-loop flag comes from PID 03. Also time since engine start, trip id and day |
| `context.py` | Driving state per window: idle, city, highway, accelerating, decelerating, heavy load. Uses Arslan's rules (ported); his weak-label Random Forest is the compared option, as in the report |
| `gate.py` | Trip and window filters. Trips: not short, not `test` or `known_fault`, MIL off, no stored codes, and scan known (or the `--allow-unchecked` switch, needed for Arslan's data, which has no scan). Windows: the engine is running and each target's required readings are present |
| `targets.py` | The four fault families (table below) and the MAF reference |
| `models.py` | Candidates per target: Ridge on condition features; condition-cell median (Arslan's "regime" model); Random Forest (compared). Exported as JSON: Ridge coefficients and scaler, median table, and RF trees as arrays |
| `select.py` | Leave-one-day-out when there are at least 3 recording days; otherwise last-day holdout (Arslan's rule); fewer than 2 days → "insufficient data". Ranked by holdout MAE, then false alarms per hour. The winner is refit on all healthy data and frozen with a version and the training-data hash |
| `score.py` | Residual z = (actual − expected) / robust σ (1.4826 × MAD of training residuals). Threshold k = the 99.5th percentile of the training \|z\| (at least 3). An event needs 3 consecutive windows (≈15 s) beyond k, in the fault's direction. Abstention: if a window's condition cell (driving state × AC on/off/unknown × 5 °C ambient band) had fewer than 30 training windows, or its ambient is more than 5 °C outside the training range → `unsure` |
| `cusum.py` | Per trip, the mean residual per target, then a one-sided CUSUM across trips (k = 0.5 σ_trip, h = 5 σ_trip) for slow drift: idle, LTFT, charging voltage and resting voltage |
| `trip_checks.py` | Trip-level signals: warm-up time to 80 °C against ambient (thermostat); resting voltage trend (battery); L/100 km from MAF and speed (fuel economy; cars without MAF are reported as "not available", with no guessed estimate). Each is compared with the car's own history |
| `inject.py` | Synthetic faults on held-out healthy trips (below), giving the detection rate and the time to first event. Always labelled "synthetic" |
| `report.py` | `ml/output/<car>/report.md` and PNG charts: data summary, model comparison, residual timelines, CUSUM, synthetic results, limits |
| `cli.py` / `__main__.py` | The commands: `check` (data summary), `weather`, `train`, `evaluate`, `export` |

**Targets** (each one is scored only in its "where" windows):

| Family | Window target | Conditions (features) | Where scored |
|---|---|---|---|
| E12 cooling | coolant °C | ambient, speed, load, rpm, AC | warmed up (time since start > 10 min or coolant > 75 °C) |
| E13 battery | ATRV while charging | rpm, AC, load, ambient | engine running |
| E14 fuel mixture | STFT + LTFT % | rpm, load, idle flag, coolant | closed loop only |
| E15 idle | idle rpm (and throttle %, when the car gives it) | AC, coolant, ambient (one model per car, so transmission is a fixed fact, not a feature; an automatic's D/N gear is unknown and widens its band) | idle, warm |
| Reference | MAF g/s (Arslan's) | rpm, speed, throttle, coolant, IAT | engine running, when the car has MAF |

**Synthetic faults** (`inject.py`):

| Fault | Injected change |
|---|---|
| Radiator fan | coolant +6 °C below 20 km/h |
| Stuck thermostat | warm-up stretched ×2 |
| Weak alternator | charging voltage −0.6 V with the AC on |
| Vacuum leak | trim +8 % at idle only |
| Carbon | idle rpm drifting +150 over trips |

### 3. Data layout and running

- Recordings: `data/<car>/*.csv` (git-ignored). Each person copies their exports there.
- `ml/requirements.txt`: numpy, pandas, scikit-learn, matplotlib.
- `pip install -e ml`.
- `ml/notebooks/train_colab.ipynb` mounts Google Drive and runs the same commands.
- `ml/README.md` explains each command and how to read the report.
- Outputs go to `ml/output/` (git-ignored). Accepted models are copied to
  `ml/models/<car>/` (committed, small JSON).

### 4. Format contract between the app and Python

A golden fixture `ml/tests/fixtures/pulsedrive_raw_v2.csv` is produced from the Dart
exporter by a Dart test helper, and committed. A Dart test checks that the exporter
still writes it byte for byte; a Python test checks that the loader reads it. If either
side changes the format, a test fails.

### 5. Tests

**Dart:**
- DTC parser for CAN (single and multi-frame), ISO 9141 and NO DATA;
- the `0101` MIL bit;
- the recorder storing the scan with the trip;
- the migration from v1 keeps existing trips;
- trip detail lines;
- the CSV golden.

**Python (pytest)**, on a synthetic recording generator with realistic physics:
- both loaders;
- weather (fake HTTP);
- windows (gaps, means, missing → skipped);
- gate;
- each model fit and export;
- persistence;
- abstention;
- CUSUM;
- injection detection;
- the CLI end-to-end on a small folder;
- the golden fixture.

**On real data:** run `check` and `train` on Arslan's Yaris files as soon as Saad
shares them.

## My calls (Saad to check)

- **Trips with no MIL scan** (Arslan's data, old Step 3 trips) are excluded unless
  `--allow-unchecked` is given. The report then states the trips were not scanned.
- **Window value:** the mean of the readings in the window. Arslan uses the latest; the
  mean is steadier for slow signals like coolant.
- **Selection:** leave-one-day-out instead of a single last-day holdout when there are
  3 or more days, because one day is too few for a fair comparison.
- **Thresholds:** the 99.5th percentile of training |z| (at least 3), and 3 windows.
  CUSUM k = 0.5σ, h = 5σ. To be re-tuned on real data.
- **pandas + scikit-learn** (as the report says). Arslan's MAF code is plain Python; it
  is ported to pandas, keeping his rules.

## Left to the builder

- Plot styling.
- Exact feature scaling.
- Internal function layout.
- Cache file format.

## Report sections to update later

- **E2:** the MIL and code check at trip start.
- **E3:** ambient priority PID 46 → Open-Meteo.
- **E4:** selection method, thresholds, abstention rule and CUSUM parameters.
- **Chapter 1 §1.5:** tools (Python package, Colab).
