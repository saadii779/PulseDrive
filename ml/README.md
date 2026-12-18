# PulseDrive ML: per-car baseline training

This package learns what **normal** looks like for one car from its own healthy trips.
It then reports when a reading leaves that normal. It runs on a laptop or on Google
Colab. It never talks to the car; it only reads the CSV files the app exports.

Fault families covered (report Chapter 1):

| Key | Family | What is predicted | A fault pushes it |
|---|---|---|---|
| `coolant` | E12 Cooling | coolant °C from outside temperature, speed, load, rpm, AC | up or down |
| `charging` | E13 Charging and battery | battery/charging voltage (ATRV) from rpm, AC, load, outside temperature | down |
| `trim` | E14 Fuel mixture | short + long fuel trim from rpm, load, idle, coolant | up or down |
| `idle` | E15 Idle stability | warm idle rpm from AC, coolant, outside temperature | up or down |
| `maf` | reference | airflow (MAF) from rpm, speed, throttle, coolant, intake (AutoPulseAI's model) | up or down |

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile):
- the driving-state rules;
- the ridge and condition-median models;
- day-wise validation;
- three-window events;
- the command-line layout.

Get the permission in writing before submission.

---

## 1. Setup on Windows

1. Install **Python 3.11 or newer** from python.org. Tick "Add python.exe to PATH".
2. Open PowerShell in the repository folder (`C:\Users\USER\Desktop\fyp\PulseDrive`).
3. Create a virtual environment and install the packages:

```powershell
py -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r ml\requirements.txt
cd ml
```

If PowerShell refuses to run `Activate.ps1`, run
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once and try again.

4. Check that everything works (the tests use generated data only, about 20 seconds):

```powershell
pip install pytest
python -m pytest -q
```

## 2. Setup on Google Colab

Open `ml/notebooks/train_colab.ipynb` in Colab (File → Upload notebook). Put the `ml`
folder and the car's CSVs in your Google Drive as the first cell explains, then run the
cells from top to bottom. The notebook runs the same commands as below.

## 3. Where the recordings go

```
PulseDrive/
  data/            <- never committed (git-ignored)
    Civic/         <- one folder per car, name as in ml/cars.json
      Civic-...._raw.csv
    Alto/
    Yaris/         <- Arslan's AutoPulseAI exports, as he gave them
  ml/
    cars.json      <- one entry per car
    output/        <- train and score results (git-ignored)
    models/        <- accepted models, small JSON files (committed)
    cache/         <- downloaded weather (git-ignored)
```

**Exporting from the app:**
1. Open Trips, then a trip, then Export.
2. Copy only the `_raw.csv` files into the car's folder.
3. The `_1s.csv` files are for Excel and are skipped automatically.

**Adding a car to `ml/cars.json`:**
- `name` must match the `--car` argument.
- Set `transmission` (`manual` or `automatic`).
- Set `lat` and `lon`, used for the weather when a trip has no location.
- Set `fallback_ambient_c` only when neither the car nor the weather can give the outside
  temperature. The Yaris uses 18 °C (Islamabad, November).

## 4. Commands

Run every command from the `ml` folder: `python -m pulsedrive_ml <command> ...`
(on Linux/Colab `python3` may be needed).

### `check`: look before training

```
python -m pulsedrive_ml check --data ..\data\Civic --car Civic
```

`check` trains nothing. It prints:
- trips, hours and days;
- how many trips the gate leaves out, and why;
- readings dropped as sensor errors;
- whether the app's driving states match training, and the passenger checks;
- the share of windows that has each signal;
- where the outside temperature comes from;
- whether each fault family has enough data.

Weather here comes from the cache only.

### `weather`: fill the weather cache

```
python -m pulsedrive_ml weather --data ..\data\Civic --car Civic
```

This downloads hourly outside temperature from Open-Meteo (free, no key) for each
recording day. It tries the archive first, then the recent forecast. It needs internet
once; after that the cache is used. You can skip it when the car reports outside
temperature itself (PID 46).

### `train`: select, freeze, evaluate

```
python -m pulsedrive_ml train --data ..\data\Civic --car Civic
```

Options:
- `--allow-unchecked`: also learn from trips without an engine-light scan. This is
  needed for AutoPulseAI files. Use it only if the car was healthy.
- `--no-weather`: never go online. Use it for the car's own PID 46 or the assumed
  temperature.
- `--out DIR`: where results go. The default is `ml/output`.

It writes `ml/output/<car>/`:
- `report.md`: the report to read (section 5 below).
- `figures/*.png`: the report's figures.
- `model_<target>.json`: one frozen model per fault family that had enough data.
- `summary.json`: the same results as numbers.
- `windows.csv.gz`: every 5-second window used, for your own analysis.

**How much data is enough:**
- 3 or more recording days: every day is held out once (leave-one-day-out).
- 2 days: the last day is held out.
- 1 day: "insufficient data", and no model is frozen.

Aim for 5+ days that include idling, city and highway driving, with AC on and off.

### `accept`: approve the models

```
python -m pulsedrive_ml accept --car Civic
```

This copies `output/Civic/model_*.json` to `models/Civic/`. Step 5 of the app uses
these files. Accept only after reading the report.

### `score`: check new trips against frozen models

```
python -m pulsedrive_ml score --data ..\data\Civic-new --car Civic --models models
```

It writes two files to `output/scored/<car>/`:
- `scores.csv`: one row per judged window, with the expected value, the actual value,
  the residual, z, and `unsure`.
- `events.csv`: three windows in a row beyond the threshold, plus trip-level CUSUM drift
  alarms.

Trips with the engine light on are still scored here. Only training leaves them out.

## 5. Reading the report

1. **Data.** Check the trip count, the days and the signal coverage. A signal under about
   50% usually means the car does not support it, or the adapter was slow.
   - The section also lists readings dropped as **sensor errors**: values no working
     sensor gives, such as exactly −40 °C coolant or a one-reading RPM spike. The rules
     are in `ml/reading_rules.json`, and the app's readings check uses the same rules.
     Many drops on one signal point to a loose connector or a failing sensor. Check
     that trip's graphs in the app.
2. **Gate.** Trips are left out when they are:
   - shorter than 1 minute;
   - tagged as a test or a known fault;
   - recorded with the engine light on or stored codes;
   - unchecked (no engine-light scan).
3. **Ambient.** The outside temperature comes from one of these sources, best first:
   - `pid46`: the car's own sensor.
   - `weather`: the area's hourly value.
   - `assumed`: one value for everything. With `assumed`, the cooling model cannot learn
     heat effects.
4. **Models.** For each family, three candidates are compared on days they did not see:
   - error (MAE) is the average miss, in the signal's unit;
   - the "false alarms / hour" column comes from the same held-out days.

   The ✓ marks the winner. The threshold is in σ, the model's normal spread, and is never
   below 3.
5. **Healthy holdout.** The models are retrained without the last day, then run on it.
   - Every event on this day is a false alarm, so you want 0.
   - "Unsure %" is the share of windows in conditions never recorded before: a rare
     driving state, an AC setting, or a temperature band with fewer than 30 windows, or
     more than 5 °C outside the trained range. These windows are not judged.
6. **Synthetic faults.** Software writes five fault shapes into the held-out day:
   - radiator fan;
   - thermostat stuck open;
   - weak alternator;
   - vacuum leak;
   - idle drift.

   The table shows how many trips raised an event and how fast. This proves the detector
   reacts to those shapes. **It is not fault-detection accuracy on real cars**, and it
   must never be presented as such.
7. **Trip checks.** These per-trip numbers need no model:
   - warm-up minutes to 75 °C (cold starts only);
   - fuel use estimated from MAF (petrol, 14.7:1). Read it as a trend, not a meter.
8. **Driving-state check.** Only for trips recorded with app 0.6 or later.
   - *Phone vs laptop*: the laptop rebuilds each trip's driving states from the raw
     readings and compares them with what the app showed. Same windows, same rules, so
     this should be 100%. Anything less is a bug: send the listed trip to the developer.
   - *Passenger checks*: how often the shown state was right, per state, and which
     states were confused. This measures the rules against real driving. Under 30
     checks it is too early to judge.
9. **Limits.** Read them before quoting any number.

## 6. Limits

- A model knows only the conditions it was recorded in. Record varied driving before
  trusting it.
- No real faulty car has been tested yet. Synthetic results are a software check.
- Hourly area weather is an approximation of the air the radiator sees.
- The engine-light scan runs once at trip start. A fault that starts mid-trip can still
  enter training, so tag such trips "known fault" in the app.
- Cooling is judged only after 10 minutes of running. Shorter trips get no cooling
  verdict.
- Random Forest models are large (up to about 1 MB of JSON). Step 5 will decide whether
  the phone evaluates them or gets a smaller model.
- PulseDrive is strictly read-only. It never clears codes or changes anything in the ECU.

## 7. For developers

| Module | Purpose |
|---|---|
| `io.py` | loads PulseDrive raw CSVs and AutoPulseAI long/wide exports |
| `cars.py` | reads `cars.json` |
| `weather.py` | Open-Meteo client with a cache, and outside temperature per window |
| `windows.py` | 5-second windows (means), engine-off gaps dropped |
| `context.py` | driving state (AutoPulseAI rules) |
| `gate.py` | decides which trips are healthy enough to learn from |
| `frame.py` | recordings → one table of windows |
| `targets.py` | the five targets and the windows each one is judged in |
| `models.py` | ridge, condition-cell median and Random Forest, with JSON export |
| `selection.py` | day-wise model selection, and freezing with metadata |
| `score.py` | residuals, abstention, threshold, three-window events |
| `cusum.py` | drift across trips |
| `trip_checks.py` | warm-up and fuel economy |
| `inject.py` | synthetic faults |
| `pipeline.py` | the whole chain for one car |
| `report.py` | `report.md` and the figures |
| `cli.py` | the commands |

`predict_from_json` in `models.py` is the reference evaluator for the exported JSON. The
app's evaluator must match it to 1e-6. Tests: `python -m pytest -q`; they use generated
data only.
