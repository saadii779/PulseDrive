# Step 5b Driving State Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Show the live driving state computed exactly as training computes it. Record it per trip, and let a passenger mark it Correct or Wrong.

**Architecture:**
- A pure-Dart `DrivingStateTracker` bins readings into training's 5 s windows and applies Arslan's rules with hysteresis.
- `TripRecorder` feeds the tracker, saves `state` and `label` events, and exposes a snapshot to the UI.
- A shared JSON fixture, produced by the Python pipeline, proves that Dart and Python agree.
- Python `state_check.py` reports parity and passenger agreement.

**Tech Stack:** Flutter 3.47.1 / Dart 3.13 (no new packages), Python 3.11 + pandas.

**Spec:** docs/superpowers/specs/2026-12-17-step5b-driving-state-design.md

## Global Constraints

- **Rules and thresholds:** identical to `ml/pulsedrive_ml/context.py`. Do not change them.
- **Windows:** 5 s bins from the first sample time of the trip (pre-roll included). Each bin uses the mean of its valid readings. Readings that break `readingRules` are excluded. A bin that overlaps a Bluetooth gap is dropped.
- **Missing values:** missing load or throttle counts as 0. Missing speed or rpm gives `insufficient`, which updates neither the previous state nor the last speed.
- **Acceleration:** used only when the previous non-insufficient window started exactly 5 s earlier.
- **Events:** `state` events are saved only on change, with time = bin start. A `label` event has value `shown=<state>;actual=<state>`.
- **UI:** the Correct/Wrong buttons appear only while recording. There are no alerts on a state change.
- **Storage:** no DB migration, no new dependency, read-only OBD.

## Review Focus

- **Spike at a bin edge:** a reading whose neighbour falls in the next bin. Python marks it and the live tracker may not, which can cause a rare one-window mismatch. The report's parity figure shows this.
- **Trip start:** the tracker must re-anchor on the trip's pre-roll and replay it. Otherwise the bins are shifted from training's bins.
- **No readings for 10 s:** the card shows "No data" and never a stale state.
- **A label tap before any window has closed:** it is saved with shown=reading.
- **Python labels:** a recording with labels but no `state` events (older app) gives a passenger agreement figure, and the parity figure reads "no recorded states".

---

### Task 1: Shared fixture (Python)

- Create `ml/tests/make_state_fixture.py`. Its `build()` returns:
  - samples: `t_ms`, `name`, `value`, `quality`;
  - gaps: `[from_ms, to_ms]`;
  - windows: `start_ms`, speed, rpm, load, throttle, `state`.

  The data is a deterministic 4-minute synthetic trip. It includes idle, acceleration, highway, braking, city and heavy load, one Bluetooth gap, one mid-bin rpm spike, one noData reading, and one bin with only coolant readings.
- Write the result to `ml/tests/fixtures/driving_state_cases.json`.
- Test: `test_state_fixture_is_current`. The fixture equals `build()` run through `build_windows` + `driving_state`.

### Task 2: Dart tracker

- Create `app/lib/services/driving/driving_state.dart`, with:
  - `enum DrivingState` (`reading`, `noData` + the 9 training names), with `label`;
  - `evaluateState(...)`;
  - `StateWindow`;
  - `DrivingStateTracker` with `restart(DateTime anchor)`, `add(ObdSample) → StateWindow?`, `close() → StateWindow?`, `gapStart` / `gapEnd`, `latest`, and `snapshot(DateTime now)`.
- Tests in `app/test/driving/driving_state_test.dart`:
  - the fixture samples give the fixture windows: same starts, means within 1e-9, same states;
  - with no reading for 10 s, the snapshot is noData;
  - before the first close, the snapshot is reading;
  - restart resets the hysteresis.

### Task 3: Recorder

- `TripEventType` gets `state('state')` and `label('label')`.
- Wire the tracker into `TripRecorder`:
  - StartTrip: restart on the pre-roll's first sample, then replay the pre-roll;
  - RecordSample and idle samples: add;
  - Gap: forward to the tracker;
  - StopTrip: close, then restart.
- Add `drivingState` (snapshot) and `label(DrivingState actual)`.
- Tests in `trip_recorder_test.dart`:
  - a fake-car drive saves state events whose states match a tracker run on the saved samples;
  - `label` saves `shown=…;actual=…`;
  - `label` while not recording saves nothing.

### Task 4: UI

- Create `features/live/widgets/driving_state_card.dart`. It goes on the Live screen when connected.
- Trip detail gets a "Driving state" section: time per state and passenger checks.
- The Graphs screen gets a state band.
- Widget tests:
  - the card shows "City" for a window;
  - the buttons appear only while recording;
  - Wrong → Highway saves a label;
  - trip detail shows "2 checked, 1 correct (50%)".

### Task 5: Python report

- Create `ml/pulsedrive_ml/state_check.py`:
  - `parity(recs, frame) -> dict`;
  - `labels(recs, frame) -> dict`.
- Report: new section "8. Driving-state check"; Limits moves to 9.
- `check` prints one line.
- README: update the section list.
- Tests in `test_state_check.py`: parity 100% on matching events; a mismatch is counted; label agreement; no events → "no recorded states".

### Task 6: Finish

- Version 0.6.0+6.
- Add `docs/PHONE_TEST_STEP5B.md` and the DEVELOPMENT_PLAN row.
- Run analyze, test and pytest. Build the release APK.
- Merge, deliver the files to the PC, send the APK, and update the development log.
