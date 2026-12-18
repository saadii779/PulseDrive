# Step 4: MIL Check and Training Pipeline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:**
- The app records each trip's engine-light (MIL) and code scan.
- A Python package trains, evaluates and exports per-car baseline models for E12–E15
  (plus Arslan's MAF reference) from exported recordings.

**Architecture:**
- **Dart side:**
  - a MIL/DTC parser and a `scanDtc()` call in the controller;
  - the recorder stores the scan in new trip columns (DB v2);
  - the CSV metadata gains the scan.
- **Python side:** `ml/pulsedrive_ml`, a pipeline driven by a command line:
  1. load;
  2. ambient;
  3. windows;
  4. driving state;
  5. gate;
  6. per-target candidate models;
  7. day-wise selection;
  8. frozen JSON;
  9. scoring with persistence, abstention and CUSUM;
  10. synthetic injection;
  11. Markdown report.
- **Format contract:** one golden CSV checked by both the Dart and the Python tests.

**Tech Stack:**
- Flutter 3.47.1 / sqflite (app).
- Python ≥3.11 with numpy, pandas, scikit-learn, matplotlib, pytest (pipeline).

**Spec:** `docs/superpowers/specs/2026-12-11-step4-training-pipeline-design.md`

## Global Constraints

**Read-only and credit**
- Read-only: only `0101`, `03`, `07` are added to use. They are already in
  `Elm327Client.isAllowed`. Mode `04` is never sent.
- Ported Python files carry
  `Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile), <path>.`

**Data handling**
- Missing readings are never filled. A window lacking a target's required columns is
  skipped for that target.
- No automatic retraining. Models are frozen JSON with `version`, `data_hash` and
  `created_utc`.
- `data/`, `ml/output/` and `ml/cache/` are git-ignored. Accepted models go in
  `ml/models/<car>/`.

**Pipeline numbers**

| Item | Value |
|---|---|
| Window length | 5 s, non-overlapping, per trip; never across a `gap_start`/`gap_end` span |
| Window value | mean of the valid readings |
| Engine running | rpm > 400 |
| Ambient priority | PID 46 window mean → Open-Meteo hourly (interpolated) → the car's `fallback_ambient_c` (flagged `assumed`) → missing |
| Selection | leave-one-day-out when there are ≥ 3 days; last-day holdout when there are 2 days; fewer → `insufficient`. Rank by MAE, then false alarms per hour |
| Residual scale | robust σ = 1.4826 × MAD (floor 1e-6) |
| Threshold | k = max(3, 99.5th percentile of the training \|z\|) |
| Event | ≥ 3 consecutive windows beyond k in the fault direction, same trip, no gap |
| Abstain (`unsure`) | condition cell (state \| ac \| 5 °C ambient band) has < 30 training windows, or ambient is outside [train min − 5, train max + 5] |
| CUSUM | per-trip mean residual, k = 0.5 σ_trip, h = 5 σ_trip |
| Gate | trips must be ≥ 1 min long, not tagged `test`/`known_fault`, MIL not on, no stored codes, and scan known (unless `--allow-unchecked`) |

**Cars**
- Yaris (Arslan's recordings, autopulse format): Islamabad 33.6844, 73.0479;
  `fallback_ambient_c` 18 (Saad: "around 18 degree").
- Reports say "synthetic" for injected-fault results and never claim real
  fault-detection accuracy.

## Review Focus

1. **AutoPulse CSV variants:** a BOM, `0x`-prefixed PIDs, an empty `value`, and no
   `requested_at_utc`. The loader should still read them. Test: Task 4,
   `test_autopulse_long_variants`.
2. **No internet and no ambient:** the weather fetch raises, so the car fallback is
   used and the report says `assumed`; with no fallback, ambient-dependent targets are
   skipped with a message instead of crashing. Test: Task 5,
   `test_ambient_offline_uses_fallback` and `test_ambient_missing_skips_targets`.
3. **A car without a signal** (no MAF, no PID 03, no ATRV): the targets needing it are
   reported "not available", and the rest still train. Test: Task 7,
   `test_missing_signal_target_not_available`.
4. **One recording day only:** `train` finishes with "insufficient data for
   selection", fits nothing and still writes the data summary. Test: Task 9,
   `test_cli_train_single_day`.
5. **A scan that times out** in the app: the trip still records and the scan columns
   stay null ("Not checked"). Test: Task 3, `scan failure leaves columns null`.

---

### Task 1: MIL and DTC parsing (Dart)

**Files:**
- Modify: `app/lib/services/obd/obd_parser.dart`
- Modify: `app/lib/models/obd.dart`, adding `class MilStatus` and `class DtcScan`
- Test: `app/test/obd/obd_parser_test.dart`

**Interfaces:**
- **Produces, in `obd.dart`:**
  - `class MilStatus { final bool milOn; final int dtcCount; }`
  - `class DtcScan { final bool? milOn; final int? dtcCount; final List<String>? stored; final List<String>? pending; final DateTime at; }`
- **Produces, in `ObdParser`:**
  - `static MilStatus? milStatus(String raw)`: from the `41 01 A B C D` reply. Bit 7 of
    A is the MIL; A & 0x7F is the count. Returns null when there is no valid reply.
  - `static List<String>? dtcs(String raw, {required int service})`, where `service` is
    `0x43` or `0x47`:
    - Returns `[]` for "NO DATA" or a zero count, and null for an unparseable reply.
    - **CAN:** group by header and prefer 7E8; join ISO-TP frames as in `vin()`; after
      the service byte, skip the count byte, then read pairs.
    - **ISO 9141/KWP:** for each line after the service byte, 3 pairs, padding pairs
      `00 00` dropped.
    - A pair decodes to `'PCBU'[A>>6] + (A>>4 & 3) + hex(A & 0xF) + hex(B)` in
      uppercase; for example `01 33` → `P0133`, `C1 23` → `U0123`.

- [ ] **Step 1: Write the failing tests:**
  - `milStatus reads MIL on with 2 codes`: `'7E8 06 41 01 82 07 65 04'` → milOn
    true, count 2.
  - `milStatus off`: `'7E8 06 41 01 00 07 65 04'` → false, 0.
  - `dtcs CAN single frame`: `'7E8 06 43 02 01 33 01 71'` → `['P0133','P0171']`.
  - `dtcs CAN multi frame`:
    `'7E8 10 0A 43 04 01 33 01 71\r7E8 21 03 00 C1 23 00 00 00'` →
    `['P0133','P0171','P0300','U0123']`.
  - `dtcs ISO lines`: `'48 6B 10 43 01 33 00 00 00 00 A1'` → `['P0133']`.
  - `dtcs NO DATA is empty`: `'NO DATA'` → `[]`.
  - `dtcs garbage is null`: `'?'` → null.
  - `pending service 47`: `'7E8 04 47 01 04 20'` → `['P0420']`.
- [ ] **Step 2:** Run `flutter test test/obd/obd_parser_test.dart`. Expected: FAIL
  (undefined).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests and `flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5:** Commit: `feat(obd): parse MIL status and trouble codes`.

---

### Task 2: Trip scan storage, migration and CSV (Dart)

**Files:**
- Modify: `app/lib/services/storage/pulse_database.dart`:
  - version 2;
  - `onUpgrade` 1→2 adds `trips.mil_on INTEGER, dtc_count INTEGER, stored_codes TEXT, pending_codes TEXT, scan_at INTEGER`;
  - `onCreate` creates v2 directly.
- Modify: `app/lib/models/trip.dart`:
  - `Trip` gains `bool? milOn, int? dtcCount, List<String>? storedCodes, List<String>? pendingCodes, DateTime? scanAt`;
  - plus `bool get scanned => scanAt != null`.
- Modify: `app/lib/services/storage/trip_repository.dart`: add
  `Future<void> setScan(String tripId, DtcScan scan)`.
- Modify: `app/lib/services/export/trip_csv.dart`: add metadata keys after `tag`:
  `mil_on` (`1`/`0`/empty), `dtc_count`, `stored_codes` (codes separated by spaces),
  `pending_codes`, `scan_utc`.
- Modify: `docs/CSV_FORMAT.md`: describe the 5 keys.
- Create: `app/test/export/trip_csv_golden_test.dart`
- Create: `ml/tests/fixtures/pulsedrive_raw_v2.csv`
- Test: `app/test/storage/trip_repository_test.dart`,
  `app/test/storage/migration_test.dart`

**Interfaces:**
- **Consumes:** `DtcScan` (Task 1).
- **Produces:** `TripRepository.setScan`; the `Trip` scan fields; the golden file at
  `ml/tests/fixtures/pulsedrive_raw_v2.csv`.

- [ ] **Step 1: Write the failing tests:**
  - `setScan stores MIL and codes`: `setScan(id, DtcScan(milOn:true, dtcCount:1, stored:['P0133'], pending:[], at:t0))`
    → trip.milOn true, storedCodes `['P0133']`, pendingCodes `[]`, scanned true.
  - `unscanned trip has null scan fields`.
  - `migration from v1 keeps trips and adds columns`:
    - create a v1 database with the Step 3 schema (copy the v1 `onCreate` SQL into
      the test) and one trip row;
    - reopen with `PulseDatabase.open`;
    - the trip is still listed with `milOn == null`.
  - `golden raw CSV matches the fixture`:
    - a fixed `TripExportData`: 2 samples, an AC event, a gap pair, scan with MIL off,
      no codes;
    - `TripCsv.raw(data) == File('../ml/tests/fixtures/pulsedrive_raw_v2.csv').readAsStringSync()`;
    - when the env var `UPDATE_GOLDEN=1` is set, it writes the file instead.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement. Then run once with `UPDATE_GOLDEN=1 flutter test test/export/trip_csv_golden_test.dart`
  to create the fixture, and read it to confirm the `# mil_on: 0` line.
- [ ] **Step 4:** Run all tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(storage): trip MIL/DTC scan columns, DB v2, CSV metadata`.

---

### Task 3: Scan at trip start, and showing it (Dart)

**Files:**
- Modify: `app/lib/services/obd/obd_controller.dart`: add `Future<DtcScan> scanDtc()`.
- Modify: `app/lib/services/recording/trip_recorder.dart`: after `_start` creates the
  trip, run an unawaited scan, then `trips.setScan`.
- Modify: `app/lib/features/trips/trip_detail_screen.dart`: an "Engine light" row in
  Context.
- Modify: `app/test/support/fake_car.dart`: `bool milOn=false`,
  `List<String> storedCodes=[]`, `List<String> pendingCodes=[]`, and
  `bool scanTimeout=false` (no reply to 03).
- Test: `app/test/obd/obd_controller_test.dart`,
  `app/test/recording/trip_recorder_test.dart`, `app/test/trips_ui_test.dart`

**Interfaces:**
- **Consumes:** `ObdParser.milStatus` and `dtcs` (Task 1); `TripRepository.setScan`
  (Task 2).
- **Produces:**
  - `ObdController.scanDtc()`. It sends `0101`, `03`, `07` through the client queue.
    Each failure leaves its field null. It never throws.
  - Car report line: `Engine light: <off|ON|unknown> · stored: <codes or none>`.
- **UI copy:**
  - `Engine light: off · No stored codes`;
  - `Engine light: ON · P0133, P0171`;
  - `Engine light: off · Stored: P0420`;
  - `Not checked`.

- [ ] **Step 1: Write the failing tests:**
  - `scanDtc reads MIL and codes`: FakeCar with milOn true and stored `['P0133']` →
    scan.milOn true, stored `['P0133']`, pending `[]`.
  - `scan is stored on the trip`: recorder trip → after flush,
    `repo.trip(id).storedCodes == []` and `scanned == true`.
  - **Review Focus 5**, `scan failure leaves columns null`: `scanTimeout=true` → the
    trip records samples; `milOn` stays as read from 0101 and `storedCodes` is null;
    the trip continues and its id is unchanged.
  - `detail shows engine light line`: a seeded trip with a scan → the text
    `Engine light: ON · P0133`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run all Dart tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(recording): MIL/DTC scan at trip start`.

---

### Task 4: Python package and loaders

**Files:**
- Create:
  - `ml/pyproject.toml`: package `pulsedrive_ml`, requires-python `>=3.11`;
    dependencies numpy, pandas, scikit-learn, matplotlib; extra `test = [pytest]`;
  - `ml/requirements.txt`;
  - `ml/pulsedrive_ml/__init__.py`;
  - `ml/pulsedrive_ml/names.py`;
  - `ml/pulsedrive_ml/io.py`.
- Create: `ml/tests/conftest.py`, `ml/tests/synth.py` (synthetic recording generator),
  `ml/tests/test_io.py`
- Modify: `.gitignore`: add `ml/output/`, `ml/cache/`, `*.egg-info/`, `.pytest_cache/`.

**Interfaces:**
- **Produces, in `names.py`:**
  - `PID_NAMES: dict[int, str]`. The names are exactly the Dart `ObdParameter` names:
    - `0x0C rpm`, `0x0D speed`, `0x04 load`, `0x11 throttle`, `0x05 coolant`;
    - `0x06 shortTrim`, `0x07 longTrim`, `0x10 maf`, `0x0B map`, `0x0F intake`;
    - `0x45 relativeThrottle`, `0x4C commandedThrottle`, `-1 batteryVoltage`;
    - `0x03 fuelSystem`, `0x46 ambient`, `0x2F fuelLevel`, `0x42 moduleVoltage`.
- **Produces, in `io.py`:**
  - `@dataclass Recording` with:
    - `source: str` (`'pulsedrive'|'autopulse'`), `path: Path`, `car: str`;
    - `meta: dict[str,str]`;
    - `samples: pd.DataFrame`, with columns `time` (UTC ns), `name` (str),
      `value` (float, NaN allowed), `quality` (str);
    - `events: pd.DataFrame`, with columns `time`, `type`, `value`;
    - properties `trip_id` (meta `trip_id` or the file stem), `tz_offset_min`
      (meta, else 300), `day: date` (local date of the first sample),
      `start: pd.Timestamp`.
  - `load_recording(path, car=None, tz_offset_min=300) -> Recording`, which sniffs the
    format:
    - a `#` first line → PulseDrive;
    - otherwise an AutoPulse long CSV (`received_at_utc` / `requested_at_utc`, `pid`,
      `value`, `quality`) or wide CSV (`timestamp_utc` + PID columns named like the
      PID names, or hex).
  - `load_folder(folder, car, tz_offset_min=300) -> list[Recording]`: sorted by start;
    skips `*_1s.csv`.
- **Produces, in `synth.py`:**
  `make_trip(start, minutes, *, ambient=25.0, ac='off', faults=None, seed=0, with_pid46=True, with_maf=True, with_fuel_system=True, scan={'mil_on':'0','dtc_count':'0'}) -> Recording`.
  It simulates realistic idle, city and highway segments with:
  - coolant warm-up toward 90 °C;
  - ATRV 14.1 V (minus 0.15 V with the AC on);
  - trims ±2 %;
  - idle rpm about 750 (plus 80 with the AC on);
  - MAF ∝ rpm·load.

  It writes nothing to disk unless `write_pulsedrive_csv(rec, path)` is called.

- [ ] **Step 1: Write the failing tests:**
  - `test_load_pulsedrive_golden`: loading `fixtures/pulsedrive_raw_v2.csv` → source
    `pulsedrive`; meta `car == 'Civic'`; `mil_on == '0'`; 2 samples with names
    `rpm`, `coolant`; events include `gap_start`.
  - `test_autopulse_long`: written in the test with the columns
    `received_at_utc,requested_at_utc,pid,value,quality` and rows for 0C, 0D → names
    `rpm`, `speed`.
  - **Review Focus 1**, `test_autopulse_long_variants`: a BOM, pid `0x0C`, one empty
    value (kept as NaN with its quality), no `requested_at_utc` column → loads and
    yields 3 rows.
  - `test_autopulse_wide`: `timestamp_utc,rpm,speed` → long rows.
  - `test_load_folder_skips_grid_and_sorts`.
  - `test_synth_roundtrip`: `write_pulsedrive_csv` then `load_recording` → the same
    sample count and names.
- [ ] **Step 2:** Run `cd ml && python -m pytest tests/test_io.py -q`.
  Expected: FAIL (module missing).
- [ ] **Step 3:** Implement. `synth.write_pulsedrive_csv` writes the exact format of
  `TripCsv.raw` (header block, the 11-column header, rows).
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ml): package skeleton and recording loaders`.

---

### Task 5: Cars, weather and ambient

**Files:**
- Create: `ml/pulsedrive_ml/cars.py`, `ml/pulsedrive_ml/weather.py`
- Create: `ml/cars.json` with:
  - Yaris (autopulse, automatic, 33.6844/73.0479, fallback 18);
  - Civic (pulsedrive, automatic);
  - Alto (pulsedrive, manual).
- Test: `ml/tests/test_weather.py`

**Interfaces:**
- **Produces, in `cars.py`:**
  - `@dataclass CarConfig` with `name`, `folder`, `source`, `transmission`,
    `lat: float|None`, `lon: float|None`, `tz_offset_min: int = 300`,
    `fallback_ambient_c: float|None = None`.
  - `load_cars(path) -> dict[str, CarConfig]`.
  - `car_or_default(cars, name) -> CarConfig`.
- **Produces, in `weather.py`:**
  - `class WeatherClient(cache_dir: Path, fetch: Callable[[str], dict] | None = None)`
    with `hourly(lat, lon, day: date) -> pd.Series`. The Series has a UTC hourly index
    and °C values. It is cached at `cache_dir/om_<lat:.2f>_<lon:.2f>_<day>.json`.
  - The URL is `https://archive-api.open-meteo.com/v1/archive?latitude=..&longitude=..&start_date=D&end_date=D&hourly=temperature_2m&timezone=UTC`.
    When every value is null (data too recent), it falls back to
    `https://api.open-meteo.com/v1/forecast?...same...`.
  - Errors raise `WeatherUnavailable`.
  - `attach_ambient(windows: pd.DataFrame, rec: Recording, car: CarConfig, client: WeatherClient | None) -> pd.DataFrame`
    adds `ambient_c` and `ambient_source`, in the priority set in Global Constraints.
    It uses rec meta `lat`/`lon` first, then the car's.

- [ ] **Step 1: Write the failing tests** (with a fake fetch):
  - `test_hourly_parses_and_caches`: the fake returns 24 values → a Series of length 24;
    a second call doesn't fetch.
  - `test_archive_empty_falls_back_to_forecast`.
  - `test_ambient_prefers_pid46`.
  - `test_ambient_uses_weather_interpolated`: windows at 08:30 between 08:00 = 10 °C
    and 09:00 = 12 °C → 11.0, with source `weather`.
  - **Review Focus 2**, `test_ambient_offline_uses_fallback`: fetch raises → 18.0,
    source `assumed`.
  - **Review Focus 2**, `test_ambient_missing_skips_targets`: no PID 46, no
    coordinates, no fallback → `ambient_c` all NaN and source `missing`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ml): car config and Open-Meteo ambient backfill`.

---

### Task 6: Windows, driving state, gate

**Files:**
- Create: `ml/pulsedrive_ml/windows.py`, `ml/pulsedrive_ml/context.py` (ported rules,
  credited `ml/driving_context/rules.py`), `ml/pulsedrive_ml/gate.py`
- Test: `ml/tests/test_windows.py`, `ml/tests/test_gate.py`

**Interfaces:**
- **Produces, in `windows.py`:**
  - `WINDOW_S = 5`.
  - `build_windows(rec) -> pd.DataFrame`, one row per 5 s bin with at least one valid
    reading. Columns:
    - `trip_id, car, day, start` (UTC);
    - `t_since_start_s`, from the first sample with rpm > 400;
    - one column per PID name, holding the mean of the valid values (NaN if none);
    - `ac` (`on`/`off`/`unknown`, from the last `ac` event at or before the bin end);
    - `closed_loop` (True if the fuelSystem mean == 2, False if another value, NaN if
      absent);
    - `running` (rpm > 400).

    Bins that overlap a gap span are dropped.
- **Produces, in `context.py`:** `driving_state(windows) -> pd.Series`, using Arslan's
  `evaluate()` rules on window means. Acceleration is
  `(speed_t − speed_{t−1}) / 3.6 / 5` within a trip, with hysteresis by the previous
  state. Values: `engineOff, idling, decelerating, aggressiveAcceleration, accelerating, heavyLoad, highwayCruising, cityCruising, insufficient`.
- **Produces, in `gate.py`:**
  - `@dataclass GateResult` with `accepted: list[Recording]` and
    `rejected: dict[str, str]`.
  - `gate_trips(recs, allow_unchecked=False, min_minutes=1.0) -> GateResult`.
  - Reasons: `short`, `tag:test`, `tag:known_fault`, `mil_on`, `stored_codes`,
    `unchecked`.

- [ ] **Step 1: Write the failing tests:**
  - `test_windows_mean_and_bins`: rpm samples 800, 900 in 0–5 s and 1000 in 5–10 s →
    two rows, rpm 850 and 1000.
  - `test_windows_skip_gap`: a gap 10–20 s → no window starting at 10 or 15.
  - `test_windows_ac_from_events`.
  - `test_windows_missing_stays_nan`: no coolant → the coolant column is NaN.
  - `test_driving_state_idle_and_highway`: speed 0 with rpm 750 → `idling`; speed 90
    steady → `highwayCruising`.
  - `test_gate_reasons`: synth trips with `mil_on='1'`, `stored_codes='P0133'`, tag
    `test`, 30 s long, and no scan → the matching reasons; one healthy trip accepted.
  - `test_gate_allow_unchecked` accepts the unscanned trip.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ml): windows, driving state and trip gate`.

---

### Task 7: Targets, models, selection and export

**Files:**
- Create: `ml/pulsedrive_ml/targets.py`, `ml/pulsedrive_ml/models.py`,
  `ml/pulsedrive_ml/selection.py` (MAF model credited `ml/model.py`)
- Test: `ml/tests/test_models.py`

**Interfaces:**
- **Produces, in `targets.py`:**
  - `@dataclass(frozen=True) Target` with `key`, `family`, `column`,
    `features: tuple[str,...]`, `direction: str` (`up|down|both`), and
    `where: Callable[[DataFrame], Series]`.
  - `prepare(windows) -> DataFrame` adds:
    - `total_trim = shortTrim + longTrim`;
    - `ac_on` (1/0);
    - `ac_unknown` (1/0);
    - `idle` (state == `idling`);
    - `warm` (t_since_start_s > 600 or coolant > 75).
  - `TARGETS`:

    | Key | Family | Column | Features | Direction | Scored where |
    |---|---|---|---|---|---|
    | `coolant` | E12 | coolant | ambient_c, speed, load, rpm, ac_on, ac_unknown | both | running & warm |
    | `charging` | E13 | batteryVoltage | rpm, ac_on, ac_unknown, load, ambient_c | down | running |
    | `trim` | E14 | total_trim | rpm, load, idle, coolant | both | running & closed_loop is True; if the car never reports fuelSystem: running & warm & state != heavyLoad |
    | `idle` | E15 | rpm | ac_on, ac_unknown, coolant, ambient_c | both | state == idling & coolant > 75 |
    | `maf` | ref | maf | rpm, speed, throttle, coolant, intake | both | running |

  - `available(frame, target) -> tuple[bool, str]` reports a missing column, for
    example `"no maf readings"`.
- **Produces, in `models.py`:**
  - Classes `RidgeModel`, `CellMedianModel` and `ForestModel`, each with:
    - `name`;
    - `fit(frame, target)`;
    - `predict(frame) -> np.ndarray`;
    - `to_json() -> dict`.
  - `condition_cell(frame) -> Series` gives `state|ac|band`, where band =
    floor(ambient_c/5)·5 or `na`.
  - `CellMedianModel` uses cells with ≥ 20 windows, else the global median.
  - `ForestModel`: `n_estimators=100, max_depth=8, min_samples_leaf=20, random_state=0`.
  - `predict_from_json(model_json, frame) -> np.ndarray`, an evaluator independent of
    sklearn.
- **Produces, in `selection.py`:**
  - `@dataclass Selection` with `target`, `method`
    (`leave_one_day_out|last_day|insufficient`), `scores: list[dict]` (keys `name`,
    `mae`, `alerts_per_hour`), and `winner: str|None`.
  - `select_model(frame, target) -> Selection`.
  - `freeze(frame, target, winner, car) -> dict` returns the model JSON plus:
    - `version: 1`, `target`, `family`, `car`;
    - `sigma`, `threshold_k`;
    - `ambient_range: [min,max]`, `cell_counts`;
    - `trained_windows`, `data_hash` (sha256 of trip ids + row counts), `created_utc`.

- [ ] **Step 1: Write the failing tests:**
  - `test_ridge_learns_linear_relation`: a synthetic coolant = 85 + 0.2·ambient plus
    noise → holdout MAE < 0.8.
  - `test_cell_median_uses_global_for_small_cells`.
  - `test_json_parity`: for each candidate, `predict_from_json(m.to_json(), X)` is
    within 1e-6 of `m.predict(X)`.
  - `test_select_lodo_with_three_days`: method `leave_one_day_out`; winner not None;
    3 folds.
  - `test_select_two_days_last_day`.
  - `test_select_one_day_insufficient`.
  - **Review Focus 3**, `test_missing_signal_target_not_available`: no maf column →
    `available(..maf..) == (False, 'no maf readings')`; coolant is still available.
  - `test_freeze_has_metadata`: the keys listed above; `threshold_k >= 3`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ml): targets, candidate models, day-wise selection, frozen export`.

---

### Task 8: Scoring, CUSUM, trip checks, synthetic faults

**Files:**
- Create: `ml/pulsedrive_ml/score.py` (persistence rule credited `ml/model.py score()`),
  `ml/pulsedrive_ml/cusum.py`, `ml/pulsedrive_ml/trip_checks.py`,
  `ml/pulsedrive_ml/inject.py`
- Test: `ml/tests/test_score.py`, `ml/tests/test_inject.py`

**Interfaces:**
- **Produces, in `score.py`:**
  - `robust_sigma(r) -> float`.
  - `calibrate(z) -> float`.
  - `score_frame(frame, target, model_json) -> DataFrame`, with columns
    `trip_id, start, expected, actual, r, z, unsure, reason`.
  - `events(scored, k, direction, min_windows=3) -> list[dict]`, where each dict has
    `trip_id, started, ended, windows, peak_z, direction`.
- **Produces, in `cusum.py`:**
  - `trip_means(scored) -> DataFrame` (`trip_id, start, mean_r, n`).
  - `cusum(values, sigma, k=0.5, h=5.0) -> list[dict]` (`s_pos, s_neg, alarm`).
- **Produces, in `trip_checks.py`:**
  - `warmup_minutes(windows_of_trip) -> float|None`: from the first running window
    until coolant ≥ 80.
  - `fuel_l_per_100km(windows_of_trip) -> float|None`: fuel g/s = maf / 14.7, density
    745 g/L, distance from speed; None if there is no MAF or the distance is < 1 km.
  - `trip_summary(frame, recs) -> DataFrame`.
- **Produces, in `inject.py`:**
  - `FAULTS = {'fan':'coolant','thermostat':'coolant','alternator':'charging','vacuum_leak':'trim','idle_drift':'idle'}`.
  - `inject(frame, fault, severity=1.0) -> DataFrame`, which returns a copy:

    | Fault | Change |
    |---|---|
    | fan | coolant +6 where speed < 20 |
    | thermostat | coolant −10 where speed > 40 |
    | alternator | batteryVoltage −0.6 where ac_on == 1; if there are no AC-on windows, where load > median, with `frame.attrs['note']` set |
    | vacuum_leak | total_trim +8 where idle |
    | idle_drift | rpm +150·i/(n−1) for the trip index i of n, at idle |

- [ ] **Step 1: Write the failing tests:**
  - `test_robust_sigma_ignores_outliers`.
  - `test_calibrate_floor_3`.
  - `test_events_need_three_consecutive`: z = [4,4,2,4,4,4] → one event of 3 windows.
  - `test_events_direction_down_ignores_up`.
  - `test_events_break_on_unsure_and_trip_change`.
  - `test_abstain_unseen_cell_and_ambient`: cell count 10 → unsure
    `reason='rare_condition'`; ambient 40 with training range [10,25] → unsure
    `reason='ambient_out_of_range'`.
  - `test_cusum_detects_drift_not_noise`: means 0 with noise over 20 trips → no alarm;
    then a +0.4σ step per trip → an alarm `up` within 10 trips.
  - `test_warmup_minutes`, `test_fuel_economy_none_without_maf`.
  - `test_inject_fan_detected`: synth healthy days (coolant model) → frozen model →
    inject `fan` into a held-out trip → at least 1 event in direction up; the healthy
    held-out trip has 0 events.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ml): scoring with persistence and abstention, CUSUM, trip checks, synthetic faults`.

---

### Task 9: Evaluation, report, command line, notebook

**Files:**
- Create: `ml/pulsedrive_ml/pipeline.py`, `ml/pulsedrive_ml/report.py`,
  `ml/pulsedrive_ml/cli.py`, `ml/pulsedrive_ml/__main__.py`
- Create: `ml/notebooks/train_colab.ipynb`, `ml/models/.gitkeep`
- Modify: `ml/README.md`, a full guide covering setup on Windows and on Colab, each
  command, reading the report, and the limits.
- Test: `ml/tests/test_cli.py`

**Interfaces:**
- **Produces, in `pipeline.py`:**
  - `@dataclass CarRun` with `car`, `recordings`, `gate`, `frame`, `selections`,
    `models: dict[str,dict]`, `evaluation`, `notes: list[str]`.
  - `run_car(data_dir, car: CarConfig, *, allow_unchecked=False, weather: WeatherClient|None, out_dir) -> CarRun`.
    It runs the whole chain and writes:
    - `out_dir/<car>/model_<target>.json`;
    - `report.md`;
    - `figures/*.png`;
    - `windows.csv.gz`;
    - `summary.json`.
- **Evaluation:**
  - for each frozen target, alerts per hour on the held-out healthy days (the last
    day), and CUSUM over trips;
  - for each synthetic fault, the detection rate over held-out trips and the median
    minutes to the first event.
- **Commands** (`python -m pulsedrive_ml <cmd>`):
  - `check --data DIR --car NAME [--cars ml/cars.json] [--allow-unchecked]` prints:
    trips, hours, days, gate reasons, PID coverage %, ambient sources, and per-target
    availability.
  - `weather --data DIR --car NAME` fills the cache.
  - `train --data DIR --car NAME [--out ml/output] [--allow-unchecked] [--no-weather]`.
  - `score --data DIR --car NAME --models DIR` scores new recordings with frozen models
    and writes `scores.csv` plus events.
  - `accept --car NAME [--out ml/output]` copies the JSONs to `ml/models/<car>/`.
- **Report sections:**
  1. Data;
  2. Gate;
  3. Ambient;
  4. Models (comparison table per target);
  5. Healthy holdout;
  6. Synthetic faults (labelled "synthetic: software check, not real-fault accuracy");
  7. Trip checks;
  8. Limits.

- [ ] **Step 1: Write the failing tests** (with synthetic data written to `tmp_path`):
  - `test_cli_check_prints_summary`: 4 days × 3 trips → output contains `Days: 4`.
  - `test_cli_train_end_to_end`:
    - `model_coolant.json`, `model_charging.json`, `model_trim.json`,
      `model_idle.json` and `report.md` exist;
    - the report contains `Synthetic faults`;
    - `summary.json["selections"]["coolant"]["method"] == "leave_one_day_out"`.
  - **Review Focus 4**, `test_cli_train_single_day`: exit code 0; the report contains
    `insufficient data`; there is no `model_*.json`.
  - `test_cli_score_uses_frozen_models`: `scores.csv` exists with an `unsure` column.
  - `test_cli_accept_copies`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement (matplotlib `Agg` backend).
- [ ] **Step 4:** Run the whole suite, `cd ml && python -m pytest -q`. Expected: all
  pass.
- [ ] **Step 5:** Commit: `feat(ml): pipeline, report, command line, Colab notebook`.

---

### Task 10: Verification and delivery

- [ ] **Step 1:** Run `cd app && flutter analyze && flutter test`, then
  `cd ml && python -m pytest -q`. Expected: no issues; everything passes.
- [ ] **Step 2:** Run `flutter build apk --release` and copy it to
  `builds/PulseDrive-step4-release.apk`.
- [ ] **Step 3:** Run a demo on synthetic data: write 5 days of synthetic Civic trips
  to `/tmp/demo/Civic`, then run
  `python -m pulsedrive_ml train --data /tmp/demo/Civic --car Civic --no-weather`.
  Read the report, and attach it to the delivery as an example.
- [ ] **Step 4:** Docs:
  - `docs/DEVELOPMENT_PLAN.md`: Step 4 done, Step 5 = "run on Yaris + own data, then
    in-app scoring and alerts";
  - `docs/PHONE_TEST_STEP4.md`: an engine-light check on each car.
- [ ] **Step 5:** Commit, write the files to the PC, send the APK and a source zip,
  and update `claude/development-log.md`.
