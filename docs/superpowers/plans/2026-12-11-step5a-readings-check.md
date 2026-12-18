# Step 5a Readings Check Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Show, per trip and per signal, whether the readings are trustworthy (counts, gaps, sensor-error marks, graphs). Keep sensor-error readings out of training.

**Architecture:**
- One rules table in `ml/reading_rules.json`, mirrored as Dart constants and checked by a parity test.
- Pure Dart quality logic and thinning under `lib/services/quality/`.
- A `CustomPainter` chart and a Graphs screen under `lib/features/trips/`.
- On the Python side, `plausibility.py` marks the same readings and `build_windows` drops them.

**Tech Stack:** Flutter 3.47.1 / Dart 3.13 (no new packages), Python 3.11 + pandas.

**Spec:** docs/superpowers/specs/2026-12-11-step5a-readings-check-design.md

## Global Constraints

- Stored readings are never modified or deleted by this feature.
- No new Flutter or Python dependency.
- Rules mark only values a working sensor cannot produce (spec table). They never mark fuel trims or MAP.
- Line break: interval > max(6 s, 3 × the signal's median interval), a non-valid reading, or a recorder gap.
- Thinning: about 300 buckets. Keep the first, minimum, maximum and last reading of each bucket and segment. Draw every reading when the window holds ≤ 600.

## Review Focus

- A trip with a signal that has 0 valid readings: the screen must not crash. It shows "no valid readings".
- A trip of a few seconds (1–2 readings per signal): the median interval is undefined, so there is no gap rule and no crash.
- Only invalid or noData readings in the visible zoom window: draw the marks, no line.
- A spike at the first or last reading: it has no neighbour on one side, so it is never marked as an isolated spike.
- A Python recording whose `name` has no rule (for example `map`): passes through untouched.

---

### Task 1: Rules and readings quality (Dart + JSON)

**Files:**
- Create: `ml/reading_rules.json`
- Create: `app/lib/services/quality/reading_rules.dart`
- Create: `app/lib/services/quality/reading_quality.dart`
- Test: `app/test/quality/reading_quality_test.dart`

**Interfaces:**
- Produces: `ReadingRule{min?, max?, sentinels, maxStepPerS?, allowed?}` and `const Map<ObdParameter, ReadingRule> readingRules`.
- Produces: `enum ReadingMark { ok, noData, invalid, suspicious }`.
- Produces: `class SignalQuality`, built by `SignalQuality.of(ObdParameter, List<StoredSample>, {List<(DateTime, DateTime)> gaps})`. Its fields:
  - `marks` (one per sample);
  - `segments` (`List<List<int>>` of sample indexes);
  - `validCount`, `noDataCount`, `invalidCount`, `suspiciousCount`;
  - `medianInterval` (Duration?), `longestGap` (Duration?);
  - `needsLook` (bool: suspicious > 0, or valid % < 80, or longest gap > 60 s).
- Produces: `class TripQuality { Map<ObdParameter, SignalQuality> signals; int get needsLook; }`.

- [ ] Tests:
  - sentinel −40 is marked suspicious;
  - an isolated rpm spike 800→7000→820 is marked, but a ramp 800→3000→5000 is not;
  - a spike at the first reading is not marked;
  - a slow signal read every 10 s has no segment breaks;
  - a 20 s hole in a 1 s signal breaks the segment;
  - a recorder gap breaks it;
  - empty and one-reading lists do not crash;
  - Dart rules equal `../ml/reading_rules.json`.
- [ ] Run them and watch them fail. Implement. Run all tests. Commit.

### Task 2: Thinning for the chart

**Files:**
- Create: `app/lib/services/quality/plot_points.dart`
- Test: `app/test/quality/plot_points_test.dart`

**Interfaces:**
- Produces: `List<List<PlotPoint>> plotSegments(List<StoredSample> s, SignalQuality q, DateTime from, DateTime to, {int buckets = 300})`.
  - `PlotPoint(DateTime at, double value, ReadingMark mark, int index)`.
  - Suspicious points stay in their segment, with their mark.
- Produces: `List<PlotPoint> plotMarks(...)` for the noData and invalid times inside the window.

- [ ] Tests:
  - 10 000 readings with one spike: the spike survives and at most 4×300 points come back;
  - a window of ≤ 600 readings returns every reading;
  - no output segment spans a break;
  - readings outside the window are excluded.
- [ ] Fail → implement → pass → commit.

### Task 3: Repository, chart, Graphs screen, trip detail card

**Files:**
- Modify: `app/lib/services/storage/trip_repository.dart`: add `samplesOf(String tripId, int pid)`.
- Create: `app/lib/features/trips/signal_chart.dart`: a CustomPainter that takes the segments, marks, AC and gap events, and a shared window.
- Create: `app/lib/features/trips/trip_graphs_screen.dart`.
- Create: `app/lib/features/trips/trip_quality_loader.dart`: `Future<(TripQuality, Map<ObdParameter, List<StoredSample>>)> loadTripQuality(TripRepository, Trip)`.
- Modify: `app/lib/features/trips/trip_detail_screen.dart`: "Recorded data" becomes "Readings check", with the verdict and a Graphs button.
- Test: `app/test/trips_graphs_test.dart` (widget tests) and `app/test/storage/trip_repository_test.dart` (`samplesOf`).

- [ ] Widget tests:
  - detail shows "Readings look fine" for a clean recorded trip;
  - a trip with a −40 coolant reading shows "1 signal needs a look" and ⚠ on Coolant;
  - the Graphs button opens a screen where Coolant is pre-selected and its quality line reads "1 suspicious";
  - a signal with 0 valid readings shows "no valid readings".
- [ ] Fail → implement → pass → analyze → commit.

### Task 4: Python, same rules in training

**Files:**
- Create: `ml/pulsedrive_ml/plausibility.py`: `load_rules(path=None) -> dict` and `mark(samples: DataFrame, rules) -> Series[bool]` (True = suspicious, using the same spike rule).
- Modify: `ml/pulsedrive_ml/windows.py`: drop marked readings and set `windows.attrs["suspicious"] = {name: count}`.
- Modify: `ml/pulsedrive_ml/frame.py`, `pipeline.py`, `report.py`, `cli.py`: total the counts per signal; report section 1 adds the "Readings dropped as sensor errors" table; `check` prints it.
- Test: `ml/tests/test_plausibility.py`.

- [ ] Tests:
  - −40 coolant is marked and the isolated spike is marked;
  - the ramp and the first-reading spike are not;
  - `map` passes through;
  - build_windows excludes a −40 coolant from the window mean;
  - the report contains the table.
- [ ] Fail → implement → pass → commit.

### Task 5: Verify, docs, APK, deliver

- [ ] Run `flutter analyze`, `flutter test` and `pytest`. Build the release APK to `builds/PulseDrive-step5a-release.apk`.
- [ ] Docs:
  - `docs/PHONE_TEST_STEP5A.md`: open a trip, check the verdict, open Graphs, zoom;
  - DEVELOPMENT_PLAN rows.
- [ ] Bump the version to 0.5.0+5 / kAppVersion '0.5.0'.
- [ ] Merge locally, copy the changed files to `C:\Users\USER\Desktop\fyp\PulseDrive\`, send the APK, and update the project development log.
