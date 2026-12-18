# Step 3 Trip Recording Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The three team cars can record every drive automatically once the adapter is
connected. Recording keeps going with the screen locked, survives adapter resets, stores
everything in SQLite, and exports trips as CSV.

**Architecture:**
- **`ObdController`** gains two connection levels: the adapter is connected, and the ECU
  may be awake or asleep. It also gains auto-reconnect, a VIN read, and sample and link
  streams.
- **`TripStateMachine`** is a pure class. It turns samples, link changes and clock ticks
  into trip actions.
- **`TripRecorder`** carries those actions out against `TripRepository` (sqflite).
- **`DriveSession`** owns:
  - the selected car;
  - the VIN gate;
  - auto-connect;
  - the Android foreground service (own Kotlin `RecordingService`);
  - the linger and idle timeouts.
- **Screens** read these through `provider`.

**Tech Stack:**
- Flutter 3.47.1 / Dart 3.13.1, `provider`.
- `sqflite` 2.4.6, `path` 1.9.1, `path_provider` 2.1.6, `uuid` 4.7.0, `share_plus` 13.3.1,
  `geolocator` 14.2.0.
- `sqflite_common_ffi` 2.4.7 (dev only).
- Kotlin with `androidx.core`.

**Spec:** `docs/superpowers/specs/2026-12-10-step3-trip-recording-design.md`

## Global Constraints

**Platform**
- Android only; minSdk 24, compileSdk 36. Every task ends with `flutter analyze`
  reporting "No issues found!"
- The UI copy is in English.

**Read-only rule**
- The ELM327 allow-list in `Elm327Client.isAllowed` is not changed. No command other than
  `ATZ ATE0 ATL0 ATS1 ATH1 ATSP0 ATRV ATDPN`, `03 07 0A 0902` and `01xx` is ever sent.

**Code and data hygiene**
- Ported code carries the header:
  `Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile), <path>.`
- Times are stored as epoch milliseconds UTC. Each trip stores `tz_offset_min`.
- No recordings, `.env` files or keys are ever committed. `data/` and `*.csv` stay
  git-ignored.

**Values from the spec**

| Rule | Value |
|---|---|
| Trip start | RPM > 400 in 3 consecutive RPM readings |
| Engine-off stop | RPM 0 or ECU silent for 20 s |
| Pre-roll | 10 s |
| Short trip | under 60 s |
| Adapter lost | reconnect every 5 s for up to 3 min, then the trip closes with `adapter_lost` |
| Ignition off | probe `0100` every 5 s with a 10 s timeout; ATRV every 10 s |
| After engine stop | keep the connection 2 min, then disconnect |
| Idle connection | no trip for 10 min → disconnect (my call, see Task 7) |
| Sample flush | one transaction per 1 s |
| Location | one coarse fix at trip start, 20 s limit; never prompts during a trip |
| 1-second CSV | a value is blank once it is 5 s old or older |

**Safety and labels**
- AC state starts as `unknown` on every trip and never carries over.
- The selected car cannot change during a trip. A VIN mismatch blocks starting a trip
  until the user resolves it.
- Swiping the app away ends recording. Recovery on the next launch closes the trip as
  `interrupted`.

## Review Focus

1. **Bluetooth switched off mid-trip, so reconnects keep failing.** The trip closes as
   `adapter_lost` at the moment of loss, the service stops, and nothing crashes.
   Test: Task 5, "bluetooth off mid-trip closes as adapter_lost".
2. **A database write fails (storage full).** `recorder.lastError` is set and shown on the
   banner. Polling and the trip carry on, the unsaved batch is kept for the next flush,
   and nothing crashes.
   Test: Task 5, "storage error is reported and retried".
3. **The engine restarts within the 2-minute linger.** The second trip has no resting
   voltage, AC starts as `unknown` again, and its pre-roll is fresh.
   Test: Task 5, "second trip in one connection".
4. **The car gives no VIN** (`0902` returns NO DATA). There is no conflict, and recording
   proceeds under the selected car.
   Test: Task 7, "no VIN means no conflict".
5. **A trip note contains commas, quotes or newlines.** The CSV still parses, with one
   metadata line per key.
   Test: Task 8, "note with comma quote newline stays one line".

---

### Task 0: Repository baseline

**Files:**
- Create: `.git` (workspace only, at `/home/claude/pd/PulseDrive`)

- [ ] **Step 1:** Run `cd /home/claude/pd/PulseDrive && git init -q && git add -A && git commit -qm "chore: Step 2 baseline"`.
  Expected: one commit; `git status` is clean.
- [ ] **Step 2:** Run `cd app && flutter test`. Expected: 18 tests pass, which is the
  baseline.

---

### Task 1: Database, cars and settings

**Files:**
- Modify: `app/pubspec.yaml`:
  - add `sqflite: ^2.4.6`, `path: ^1.9.1`, `path_provider: ^2.1.6`, `uuid: ^4.7.0`,
    `share_plus: ^13.3.1`, `geolocator: ^14.2.0`;
  - add dev `sqflite_common_ffi: ^2.4.7`;
  - set `version: 0.3.0+3`.
- Create: `app/lib/core/app_info.dart`, holding `const kAppVersion = '0.3.0';`
- Create: `app/lib/models/vehicle.dart`
- Create: `app/lib/services/storage/pulse_database.dart`
- Create: `app/lib/services/storage/vehicle_repository.dart`
- Create: `app/test/support/test_db.dart`
- Test: `app/test/storage/vehicle_repository_test.dart`

**Interfaces:**
- **Produces, in `vehicle.dart`:**
  - `enum Transmission { manual, automatic }`, stored as `name`.
  - `class Vehicle` with fields `id, name, make, model` (all `String`),
    `int year`, `Transmission transmission`, `int? engineCc`, `String? vin`,
    `String? adapterAddress`, `String? adapterName`, `DateTime createdAt`.
    It also has `copyWith(...)`, `toRow()` and `Vehicle.fromRow(Map)`.
  - `class VehicleDraft` with fields `name, make, model, year, transmission, engineCc`.
- **Produces, in `pulse_database.dart`:**
  - `class PulseDatabase` with
    `static Future<Database> open({String? path, DatabaseFactory? factory})`.
  - When `path` is null, it uses `getDatabasesPath()/pulsedrive.db`.
  - Schema version 1, with `PRAGMA foreign_keys=ON` in `onConfigure`.
  - The file gets the AutoPulseAI credit header for
    `lib/repositories/obd_recording_repository.dart`, because the sessions/samples layout
    comes from there.
  - Tables:
    - `vehicles(id TEXT PK, name, make, model, year INT, transmission, engine_cc INT, vin, adapter_address, adapter_name, created_at INT)`
    - `settings(key TEXT PK, value TEXT)`
    - `trips(id TEXT PK, vehicle_id TEXT NOT NULL REFERENCES vehicles(id), adapter_name, adapter_identity, protocol, ecu_source, supported_pids TEXT, started_at INT NOT NULL, ended_at INT, tz_offset_min INT, end_reason TEXT, resting_voltage_v REAL, resting_voltage_at INT, lat REAL, lon REAL, location_accuracy_m REAL, distance_km REAL, sample_count INT NOT NULL DEFAULT 0, tag TEXT NOT NULL DEFAULT 'normal', note TEXT, app_version TEXT)`
    - `samples(id INTEGER PK AUTOINCREMENT, trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE, pid INT NOT NULL, value REAL, quality TEXT NOT NULL, requested_at INT NOT NULL, received_at INT NOT NULL, latency_ms INT NOT NULL, ecu_source TEXT)`
    - `events(id INTEGER PK AUTOINCREMENT, trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE, at INT NOT NULL, type TEXT NOT NULL, value TEXT)`
  - Indexes: `samples(trip_id, received_at)` and `events(trip_id, at)`.
- **Produces, in `vehicle_repository.dart`:**
  - `class VehicleRepository(Database db)` with:
    - `all()`: ordered by `created_at`;
    - `byId(id)`, `byVin(vin)`, `add(VehicleDraft)` (uuid v4 id), `update(Vehicle)`;
    - `delete(id)`;
    - `rememberAdapter(id, ObdDevice)`, `setVin(id, vin)`;
    - `selectedId()`: settings key `selected_vehicle`;
    - `select(String? id)`.
  - `delete(id)` throws `VehicleInUseException(int tripCount)` when trips exist.
- **Produces, in `test_db.dart`:**
  `Future<Database> openTestDb()`, which uses `databaseFactoryFfiNoIsolate` and
  `inMemoryDatabasePath`. It works inside `testWidgets` without `runAsync`.

- [ ] **Step 1:** Run `flutter pub add` for the packages above, then `flutter pub get`.
  Expected: it resolves with no conflicts.
- [ ] **Step 2: Write the failing tests** in `vehicle_repository_test.dart`:
  - `add then all returns the car with its fields`: name "Civic", year 2021,
    `Transmission.automatic`, `engineCc` 1500, VIN null.
  - `select persists and selectedId reads it back`.
  - `byVin finds the car after setVin`.
  - `rememberAdapter stores address and name`.
  - `delete with trips throws VehicleInUseException(tripCount: 1)`. The test inserts a raw
    trips row.
  - `delete without trips removes it and clears selection if it was selected`.
- [ ] **Step 3:** Run `flutter test test/storage/vehicle_repository_test.dart`.
  Expected: FAIL, because the imports do not exist yet.
- [ ] **Step 4:** Implement the models, `PulseDatabase` and `VehicleRepository` exactly as
  in the Interfaces block.
- [ ] **Step 5:** Run the test again, then `flutter analyze`. Expected: PASS and no
  issues.
- [ ] **Step 6:** Commit: `feat(storage): database schema and car repository`.

---

### Task 2: Trip repository

**Files:**
- Create: `app/lib/models/trip.dart`
- Create: `app/lib/services/storage/trip_repository.dart`
- Test: `app/test/storage/trip_repository_test.dart`

**Interfaces:**
- **Consumes:** `PulseDatabase`, `openTestDb()`, and `ObdSample` / `ObdSampleStatus`
  from `models/obd.dart`.
- **Produces, in `trip.dart`:**
  - Enums:
    - `TripEndReason { engineOff, adapterLost, user, interrupted }`, stored as
      `engine_off`, `adapter_lost`, `user`, `interrupted`.
    - `TripTag { normal, knownFault, afterRepair, test }`, stored as `normal`,
      `known_fault`, `after_repair`, `test`.
    - `AcState { unknown, on, off }`.
    - `TripEventType { ac, gapStart, gapEnd, note }`, stored as `ac`, `gap_start`,
      `gap_end`, `note`.
  - `class TripLocation` with `double lat`, `double lon`, `double? accuracyM`.
  - `class TripStart` with:
    - `vehicleId`, `adapterName`;
    - `String? adapterIdentity, protocol, ecuSource`;
    - `List<int> supportedPids`, `DateTime startedAt`, `int tzOffsetMin`;
    - `double? restingVoltageV`, `DateTime? restingVoltageAt`, `String appVersion`.
  - `class Trip`:
    - all `trips` columns as typed fields;
    - `int acEventCount`;
    - getters `Duration? duration`, `bool isOpen`, and
      `bool isShort` (true when duration < 60 s);
    - `Trip.fromRow(Map)`.
  - `class TripEvent` with `DateTime at`, `TripEventType type`, `String? value`.
  - `class StoredSample` with `int pid`, `double? value`, `ObdSampleStatus quality`,
    `DateTime requestedAt`, `DateTime receivedAt`, `int latencyMs`, `String? ecuSource`.
- **Produces, in `trip_repository.dart`:**
  - `double distanceKm(List<StoredSample> speed)`:
    - trapezoid rule over consecutive valid PID `0x0D` samples by `receivedAt`;
    - intervals over 5 s are skipped as gaps.
  - `class TripRepository(Database db)` with:
    - `Future<Trip> start(TripStart)`;
    - `Future<void> appendSamples(String tripId, List<ObdSample>)`: one transaction,
      writing `pid = parameter.pid` (−1 for ATRV);
    - `addEvent(tripId, TripEvent)`;
    - `setLocation(tripId, TripLocation)`;
    - `Future<Trip> finish(tripId, {required DateTime endedAt, required TripEndReason reason})`:
      sets `sample_count` and `distance_km`;
    - `Future<int> recoverInterrupted()`: every open trip gets
      `ended_at = max(received_at)` (or `started_at` if it has no samples) and reason
      `interrupted`, plus its count and distance;
    - `Future<List<Trip>> list({String? vehicleId})`: newest first, filling
      `acEventCount`;
    - `trip(id)`, `samples(tripId)` (ordered by `received_at`), `events(tripId)`;
    - `Future<Map<int,int>> sampleCounts(tripId)`;
    - `updateNotes(tripId, {required TripTag tag, String? note})`;
    - `delete(tripId)`: cascades;
    - `Future<int> storageBytes()`: `page_count * page_size`.

- [ ] **Step 1: Write the failing tests:**
  - `start, append, finish stores counts and distance`:
    - 11 speed samples at 36 km/h, 1 s apart → `distanceKm` is 0.1 (±0.001);
    - `sampleCount` is 11;
    - `endReason` is `engineOff`.
  - `distance skips gaps over 5 s`: samples at 0 s, 1 s and 10 s at 36 km/h → 0.01 km.
  - `recoverInterrupted closes an open trip at its last sample`:
    - `endedAt` equals the last `receivedAt`;
    - the reason is `interrupted`;
    - it returns 1.
  - `recoverInterrupted with no samples ends at startedAt`.
  - `list is newest first and counts AC events`: 2 trips; the newer one has 3 `ac`
    events → `acEventCount` is 3.
  - `sampleCounts groups by pid including ATRV as -1`.
  - `delete cascades samples and events`: the `samples` and `events` row counts become
    0.
  - `isShort below 60 s`: 59 s → true, 60 s → false.
- [ ] **Step 2:** Run `flutter test test/storage/trip_repository_test.dart`.
  Expected: FAIL (missing files).
- [ ] **Step 3:** Implement `trip.dart` and `trip_repository.dart` per the Interfaces
  block.
- [ ] **Step 4:** Run the tests and analyze. Expected: PASS, no issues.
- [ ] **Step 5:** Commit: `feat(storage): trip repository with recovery and distance`.

---

### Task 3: Trip state machine (pure)

**Files:**
- Create: `app/lib/services/recording/trip_state_machine.dart`
- Modify: `app/lib/models/obd.dart` (add `LinkState`)
- Test: `app/test/recording/trip_state_machine_test.dart`

**Interfaces:**
- **Consumes:** `ObdSample`, `ObdParameter`, `ObdSampleStatus`, `TripEndReason`.
- **Produces:**
  - `enum LinkState { ecuAwake, ecuAsleep, adapterLost, closed }`, placed in
    `app/lib/models/obd.dart`: the controller in Task 4 emits it, so it lives with the
    OBD models.
  - `class TripRules`, `const` with these defaults:
    - `startRpm = 400`, `startReadings = 3`;
    - `engineStopAfter = Duration(seconds: 20)`;
    - `adapterLostLimit = Duration(minutes: 3)`;
    - `preRoll = Duration(seconds: 10)`.
  - Actions: `sealed class TripAction` with these subclasses:
    - `StartTrip(DateTime at, List<ObdSample> preRoll)`;
    - `RecordSample(ObdSample sample)`;
    - `StopTrip(DateTime at, TripEndReason reason)`;
    - `GapStart(DateTime at)`, `GapEnd(DateTime at)`.
  - `enum TripPhase { idle, recording, waitingForEngineStop }`.
  - `class TripStateMachine({TripRules rules})` with:
    - `TripPhase phase`;
    - `bool allowStart = true`;
    - `List<TripAction> onSample(ObdSample)`;
    - `onLink(LinkState, DateTime at)`;
    - `onTick(DateTime now)`;
    - `stopByUser(DateTime at)`.

**Rules (the algorithm the signatures leave open):**
- **Pre-roll buffer.** In `idle` and `waitingForEngineStop`, every sample goes into a
  buffer. The buffer is trimmed to samples whose `receivedAt` is no more than `preRoll`
  before the newest sample.
- **Start count.** A valid RPM reading with a value over `startRpm` increments the count.
  Any other RPM reading resets it. Other PIDs do not touch the count.
- **Start.** In `idle`, the trip starts when the count reaches `startReadings` and
  `allowStart` is true:
  - emit `StartTrip(at: requestedAt of the first counted RPM reading, preRoll: buffered samples with receivedAt >= at − preRoll)`;
  - set the phase to `recording`;
  - set `lastEngineAt` to that sample's `receivedAt`.
- **While recording:**
  - every sample becomes `RecordSample`;
  - a valid RPM reading with value > 0 sets `lastEngineAt = receivedAt`.
- **Engine-off stop.** In `recording`, if the link is `ecuAwake` or `ecuAsleep` and
  `now − lastEngineAt >= engineStopAfter`, emit `StopTrip(now, engineOff)` and go to
  `idle`.
- **Adapter lost.** `onLink(adapterLost)` while recording:
  - emit `GapStart(at)` and remember `lostAt`;
  - on a later tick, if `now − lostAt >= adapterLostLimit`, emit
    `StopTrip(lostAt, adapterLost)` and go to `idle`.
- **Link back.** `onLink(ecuAwake | ecuAsleep)` after `adapterLost`, while recording,
  emits `GapEnd(at)` and sets `lastEngineAt = at` as a grace period.
- **Link closed while recording.** Emit `StopTrip(lostAt, adapterLost)` if the previous
  link was `adapterLost`; otherwise emit `StopTrip(at, user)`. Either way the phase goes
  to `idle`.
- **User stop.** `stopByUser` while recording emits `StopTrip(at, user)` and sets the
  phase to `waitingForEngineStop`.
- **Back to idle.** `waitingForEngineStop` goes to `idle`, resetting the count, on a
  valid RPM reading of 0 or on any link other than `ecuAwake`.

- [ ] **Step 1: Write the failing tests.** Each test feeds samples built by a helper
  `rpm(double v, DateTime t)` and `other(ObdParameter p, DateTime t)`.
  - `three readings over 400 start a trip at the first one`: readings 500/600/700 at
    t0, t0+1s and t0+2s → exactly one `StartTrip` with `at == t0`.
  - `a low reading resets the count`: 500, 300, 500, 600 → no start;
    a further 700 → start.
  - `pre-roll keeps only the last 10 s`:
    - 30 coolant samples 1 s apart, then the 3 RPM readings;
    - the pre-roll has no sample older than `at − 10s`;
    - the pre-roll contains the 3 RPM readings.
  - `pre-roll buffer stays bounded`: 1000 samples over 100 s in `idle` → the internal
    buffer length is at most the number of samples in the last 10 s. Expose
    `@visibleForTesting int get bufferLength`.
  - `rpm 0 for 20 s stops with engineOff`:
    - a tick at `last + 19s` → nothing;
    - a tick at `last + 20s` → `StopTrip(engineOff)`.
  - `ecu asleep counts toward the stop`: link `ecuAsleep` with no RPM, tick at +20 s →
    stop.
  - `adapter lost emits gap and recovers within 3 min`:
    - `GapStart`, then link `ecuAwake` at +60 s → `GapEnd`;
    - a tick at +70 s → no stop, because of the grace period.
  - `adapter lost for 3 min stops at the loss time`:
    `StopTrip(at: lostAt, reason: adapterLost)` at tick `lostAt + 3min`.
  - `closed after adapterLost stops as adapterLost; closed otherwise stops as user`.
  - `user stop waits for engine stop before auto-start`:
    - `stopByUser` → `StopTrip(user)`;
    - 3 more readings over 400 → no start;
    - an RPM reading of 0, then 3 readings over 400 → start.
  - `allowStart false blocks start until set true`.
- [ ] **Step 2:** Run `flutter test test/recording/trip_state_machine_test.dart`.
  Expected: FAIL.
- [ ] **Step 3:** Implement per the rules above.
- [ ] **Step 4:** Run the tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(recording): trip state machine`.

---

### Task 4: Two-level connection, reconnect and VIN in `ObdController`

**Files:**
- Modify: `app/lib/models/obd.dart`:
  - add `ecuAsleep` and `reconnecting` to `ObdConnectionStatus`;
  - add `class ObdTimings`.
- Modify: `app/lib/services/obd/obd_parser.dart`: add `static String? vin(String raw)`.
- Modify: `app/lib/services/obd/obd_controller.dart`.
- Modify: `app/test/support/fake_car.dart`.
- Modify: `app/test/obd/obd_controller_test.dart` and `app/test/obd/obd_parser_test.dart`.
- Modify: `app/lib/features/live/live_screen.dart` and
  `app/lib/features/dashboard/dashboard_screen.dart`. These only need to compile against
  the new statuses (show "Ignition off" and "Reconnecting…"); the full UI comes in
  Task 9.

**Interfaces:**
- **Produces, in `obd.dart`:** `class ObdTimings`, `const`, with defaults:
  - `probeInterval = 5s`, `probeTimeout = 10s`;
  - `asleepVoltageInterval = 10s`;
  - `reconnectInterval = 5s`, `reconnectLimit = 3min`;
  - `silentCyclesForAsleep = 2`.
- **Produces, in `obd_controller.dart`:**
  - The constructor is `ObdController({required BluetoothTransport transport, ObdTimings timings = const ObdTimings()})`.
    The `observeLifecycle` parameter and the pause-disconnect are removed.
  - New members:
    - `Stream<ObdSample> get sampleStream` (broadcast);
    - `Stream<LinkState> get linkStream` (broadcast; emits only on change);
    - `LinkState get link`;
    - `String? vin`, `ObdSample? restingVoltage`, `int connectionId`.
  - `connectionId` increments on each user `connect`, not on a reconnect.
  - `carReport()` adds the line `VIN (0902): <vin or "not given">`.
- **Produces, in `ObdParser`:** `static String? vin(String raw)`:
  - CAN with headers: group lines by the 3-character header and prefer `7E8`. Strip the
    PCI bytes: 2 for a first frame (`1x`), 1 for consecutive frames (`2x`) and single
    frames (`0x`). Find `49 02`, skip 3 bytes, and take 17 bytes as ASCII.
  - ISO 9141 / KWP lines (`48 6B 10 49 02 nn d1 d2 d3 d4 cs`): take the 4 data bytes of
    each line in `nn` order, drop leading `00` padding, and keep the last 17 characters.
  - Return null unless the result matches `^[A-HJ-NPR-Z0-9]{17}$`.

**Behaviour (the algorithm the signatures leave open):**
- **`connect(device)`:**
  1. Socket connect, then `initialize()`.
  2. The first `_wake()` attempt: `0100` with `probeTimeout`.
  3. If it answers: run discovery once per `connectionId` (bitmaps 0100/0120/0140,
     `ATDPN`, then `0902` once, parsed with `ObdParser.vin`; a failure leaves `vin`
     null), then set the status to `ready` and start the poll loop.
  4. If it does not answer (`UNABLE TO CONNECT`, `NO DATA` or `ERROR`): set the status to
     `ecuAsleep` and start the probe loop.
  5. `connect` returns after this first wake attempt, so the status is already `ready`
     or `ecuAsleep`. The loops continue unawaited.
- **Poll loop:** as in Step 2. In addition:
  - every sample is also added to `sampleStream`;
  - a full cycle in which no ECU parameter is valid increments `silentCycles`;
  - at `silentCyclesForAsleep` the status becomes `ecuAsleep` and the probe loop
    starts.
- **Probe loop (`ecuAsleep`):**
  - Every `asleepVoltageInterval`, read `ATRV` and emit a `batteryVoltage` sample. The
    first one in each `connectionId` is kept as `restingVoltage`.
  - Every `probeInterval`, send `0100` with `probeTimeout`. A valid bitmap means wake:
    discovery (if not yet done), then `ready` and the poll loop.
- **Unexpected loss** (the transport `disconnected` event, or an `ElmException` timeout
  in any loop, while the user has not disconnected):
  - set the status to `reconnecting` and the link to `adapterLost`;
  - every `reconnectInterval`, try socket connect plus `initialize()`; on success,
    resume with `_wake()`;
  - after `reconnectLimit`, set the status to `disconnected`, the error to
    `'Adapter lost. Reconnect when you are back in the car.'`, and the link to
    `closed`.
- **User `disconnect()`:** the link becomes `closed`, no reconnect is attempted, and
  `restingVoltage` and `vin` are cleared.
- **Link mapping:**
  - `ready` → `ecuAwake`;
  - `ecuAsleep` → `ecuAsleep`;
  - `reconnecting` → `adapterLost`;
  - `disconnected` / `error` → `closed`.
  - While `connecting` or `initializing`, the link keeps its last value.
- **`FakeCar` additions:**
  - `bool ignitionOn = true`: when false, `01xx`/`0902` reply
    `'SEARCHING...\rUNABLE TO CONNECT'` and `ATRV` replies `'12.4V'`;
  - `double rpm = 1726`: `010C` is built from it (`rpm*4` as 2 bytes);
  - `String? vin`: `0902` returns a 3-frame CAN reply built from it, or `NO DATA` when
    null;
  - `bool refuseConnect = false`: `connect` throws;
  - `int connectCount`;
  - `void dropConnection()`: emits `BluetoothEvent('disconnected', null)`.

- [ ] **Step 1: Write the failing tests.** All controller tests use fast timings:
  probe 20 ms, timeout 200 ms, voltage 20 ms, reconnect 20 ms, limit 300 ms.
  - Parser:
    - `vin parses a 3-frame CAN reply`: `'7E8 10 14 49 02 01 4D 41 54\r7E8 21 33 39 31 30 30 30\r7E8 22 30 30 30 30 30 30 30'`
      → `'MAT39100000000000'`;
    - `vin parses ISO 9141 lines` (5 lines with padding) → the expected 17 characters;
    - `vin rejects garbage` → null.
  - Controller:
    - `ignition off connects as ecuAsleep with resting voltage`:
      `ignitionOn=false` → after connect, status is `ecuAsleep`, link is `ecuAsleep`,
      and within 200 ms `restingVoltage.value` is 12.4.
    - `waking up switches to ready and discovers once`: set `ignitionOn=true` → status
      becomes `ready` and `car.sent.where((c) => c == '0120').length == 1`.
    - `ignition off while ready goes back to ecuAsleep after 2 silent cycles`.
    - `vin is read once per connection` → `obd.vin` equals `car.vin`; `0902` is sent
      once.
    - `no VIN leaves vin null and still ready`.
    - `adapter drop reconnects and keeps connectionId`: `dropConnection()` → status
      `reconnecting`, then `ready`; `connectCount` is 2; `connectionId` is unchanged;
      `linkStream` emitted `[ecuAwake, adapterLost, ecuAwake]`.
    - `reconnect gives up after the limit`: `refuseConnect=true` after the drop → status
      `disconnected`, link `closed`, error contains `'Adapter lost'`.
    - `user disconnect does not reconnect`: `connectCount` stays 1.
    - `sampleStream emits every polled sample`.
    - `carReport includes VIN line`.
  - Update the existing 3 controller tests to the new constructor.
- [ ] **Step 2:** Run `flutter test test/obd`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement the parser, the timings and the controller behaviour above,
  and the minimal Live/Dashboard status labels.
- [ ] **Step 4:** Run `flutter test` (all tests) and `flutter analyze`. Expected: PASS,
  including the Step 2 widget tests, updated for the new constructor.
- [ ] **Step 5:** Commit: `feat(obd): ignition-off state, auto-reconnect, VIN read`.

---

### Task 5: Trip recorder

**Files:**
- Create: `app/lib/services/location/location_provider.dart`
- Create: `app/lib/services/recording/trip_recorder.dart`
- Create: `app/test/support/fakes.dart`, holding `FakeLocation` and `ThrowingTripRepository`.
- Test: `app/test/recording/trip_recorder_test.dart`

**Interfaces:**
- **Consumes:**
  - from Task 4: `ObdController.sampleStream`, `linkStream`, `restingVoltage`,
    `connectionId`, `device`, `adapterIdentity`, `protocol`, `ecuSource`,
    `supportedPids`;
  - `TripStateMachine` (Task 3);
  - `TripRepository` (Task 2);
  - `Vehicle` (Task 1).
- **Produces, in `location_provider.dart`:**
  - `abstract interface class LocationProvider` with:
    - `Future<bool> hasPermission()`;
    - `Future<bool> requestPermission()`;
    - `Future<TripLocation?> coarse({Duration timeLimit = const Duration(seconds: 20)})`.
  - `coarse()` returns null without prompting when permission is missing, and returns
    null on timeout or error.
  - `class GeolocatorLocationProvider` implements it with
    `LocationAccuracy.low` and `timeLimit`.
- **Produces, in `trip_recorder.dart`:**
  - The class is
    `class TripRecorder extends ChangeNotifier`. Its constructor is
    `TripRecorder({required ObdController obd, required TripRepository trips, required LocationProvider location, TripRules rules = const TripRules(), DateTime Function() now = DateTime.now, Duration flushInterval = const Duration(seconds: 1), Duration tickInterval = const Duration(seconds: 1)})`.
  - Members:
    - `Vehicle? vehicle`: starting requires a non-null vehicle;
    - `bool blocked`: the setter updates `machine.allowStart = vehicle != null && !blocked`;
    - `Trip? current`, `AcState acState`, `String? lastError`;
    - `Stream<TripEndReason> get tripEnded`;
    - `Future<void> setAc(bool on)`;
    - `Future<void> stop()`;
    - `@visibleForTesting Future<void> tick()`;
    - `@visibleForTesting Future<void> flush()`.

**Behaviour:**
- **Ordering.** All actions run on one serial `Future` chain, so database order matches
  event order.
- **`StartTrip`:**
  - `repository.start(...)` with `tzOffsetMin = now().timeZoneOffset.inMinutes` and
    `appVersion = kAppVersion`;
  - the resting voltage fields come from `obd.restingVoltage`, only for the first trip of
    the current `obd.connectionId`;
  - append the pre-roll;
  - set `acState = unknown`;
  - start an unawaited `location.coarse()`, then `setLocation` if it returns a fix.
- **`RecordSample`:** add the sample to the pending list. The flush timer calls
  `appendSamples`.
- **A failed flush** keeps the pending list, sets `lastError` to
  `'Could not save readings. Free some storage.'`, and clears it after the next
  successful flush.
- **`StopTrip`:** flush, call `finish`, set `current = null`, emit on `tripEnded`.
- **`GapStart` / `GapEnd`:** call `addEvent`.
- **`setAc`:** works only while recording. It sets `acState` and adds an `ac` event with
  value `on` or `off`.

- [ ] **Step 1: Write the failing tests.** They use `FakeCar`, `openTestDb()`, fast
  `ObdTimings` and `TripRules(engineStopAfter: 200ms, adapterLostLimit: 300ms)`, call
  `tick()` and `flush()` directly, and use `now` = `DateTime.now`.
  - `engine running starts a trip with pre-roll and AC unknown` → `current != null`, the
    stored samples include the pre-roll, and `acState == AcState.unknown`.
  - `no vehicle means no trip`.
  - `setAc writes an ac event` → `events(...).single.value == 'on'`.
  - `engine off stops with engineOff and stores distance`: `car.rpm = 0`, wait, tick →
    the trip is finished with reason `engineOff`.
  - `resting voltage is stored on the first trip only`:
    - start asleep → wake → trip 1 has `restingVoltageV` 12.4;
    - engine off → trip ends;
    - engine on → trip 2 has `restingVoltageV == null`.
  - **Review Focus 3**, `second trip in one connection`: AC is `unknown` again on trip 2,
    and trip 2's first stored sample is newer than trip 1's `endedAt`.
  - `adapter drop inside a trip records a gap and continues`: `dropConnection()` → the
    events contain `gap_start` then `gap_end`, and the same trip id continues.
  - **Review Focus 1**, `bluetooth off mid-trip closes as adapter_lost`:
    - drop with `refuseConnect = true`;
    - the trip ends with `adapterLost`;
    - `endedAt` is no later than the drop time + 50 ms.
  - **Review Focus 2**, `storage error is reported and retried`:
    - `ThrowingTripRepository` fails once in `appendSamples`;
    - `lastError` is set;
    - the next flush succeeds, `lastError` becomes null, and no sample is lost (the
      count equals the number of samples emitted).
  - `user stop ends trip and does not restart while engine runs`.
  - `location is stored when available`: `FakeLocation` returns 33.6844, 73.0479 → the
    trip has that `lat` and `lon`.
- [ ] **Step 2:** Run `flutter test test/recording/trip_recorder_test.dart`.
  Expected: FAIL.
- [ ] **Step 3:** Implement `LocationProvider`, `GeolocatorLocationProvider` and
  `TripRecorder`.
- [ ] **Step 4:** Run all tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(recording): trip recorder with gaps, AC and location`.

---

### Task 6: Android foreground service

**Files:**
- Create: `app/android/app/src/main/kotlin/com/pulsedrive/pulsedrive/RecordingService.kt`
- Create: `app/android/app/src/main/kotlin/com/pulsedrive/pulsedrive/ServiceBridge.kt`
- Modify: `app/android/app/src/main/kotlin/com/pulsedrive/pulsedrive/MainActivity.kt`
- Modify: `app/android/app/src/main/AndroidManifest.xml`
- Modify: `app/android/app/build.gradle.kts`: add
  `implementation("androidx.core:core-ktx:1.15.0")`, or the version Gradle resolves.
- Create: `app/lib/services/background/background_service.dart`
- Test: `app/test/background/background_service_test.dart`, a MethodChannel mock.

**Interfaces:**
- **Produces, Dart:**
  - `abstract interface class BackgroundService` with:
    - `Future<void> start(String text)`, `update(String text)`, `stop()`;
    - `Future<bool> notificationsAllowed()`, `requestNotifications()`;
    - `Future<bool> batteryUnrestricted()`;
    - `Future<void> requestBatteryUnrestricted()`.
  - `class AndroidBackgroundService` implements it over
    `MethodChannel('pulsedrive/service')`, with methods `start`, `update`, `stop`,
    `notificationsAllowed`, `requestNotifications`, `batteryUnrestricted` and
    `requestBatteryUnrestricted`, each taking the argument `{'text': String}` where
    needed.
- **Produces, Kotlin `RecordingService`:**
  - actions `ACTION_START` and `ACTION_UPDATE` with the extra `text`;
  - notification channel `pulsedrive_recording`, `IMPORTANCE_LOW`;
  - title "PulseDrive", icon `android.R.drawable.stat_sys_data_bluetooth`;
  - tapping opens `MainActivity` (`PendingIntent.FLAG_IMMUTABLE`);
  - `ServiceCompat.startForeground(..., FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)` on
    API 29+;
  - partial wake lock tag `pulsedrive:recording`, acquired for 10 h and released in
    `onDestroy`;
  - `START_NOT_STICKY`.
- **Produces, `ServiceBridge`:**
  - uses `ContextCompat.startForegroundService` and `stopService`;
  - requests `POST_NOTIFICATIONS` (API 33+, request code 7002) through the Activity;
  - opens `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` with `package:` URI;
  - `MainActivity` forwards permission results to both bridges.
- **Manifest:**
  - permissions `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`,
    `WAKE_LOCK`, `POST_NOTIFICATIONS`, `ACCESS_COARSE_LOCATION`,
    `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`;
  - `<service android:name=".RecordingService" android:exported="false" android:foregroundServiceType="connectedDevice"/>`.

- [ ] **Step 1: Write the failing test:** `start, update, stop call the channel with text`,
  using `TestDefaultBinaryMessengerBinding` to record method calls.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement the Dart class, the Kotlin service and bridge, and the
  manifest.
- [ ] **Step 4:** Run `flutter test` and `flutter build apk --debug`.
  Expected: PASS, and `Built build/app/outputs/flutter-apk/app-debug.apk`. This proves
  the Kotlin compiles and the manifest merges with `geolocator` and `share_plus`.
- [ ] **Step 5:** Commit: `feat(android): foreground recording service`.

---

### Task 7: Drive session coordinator

**Files:**
- Create: `app/lib/services/session/drive_session.dart`
- Modify: `app/test/support/fakes.dart`: add `FakeBackgroundService`, which records
  calls and texts.
- Test: `app/test/session/drive_session_test.dart`

**Interfaces:**
- **Consumes:** `ObdController` (Task 4), `TripRecorder` (Task 5), `VehicleRepository`
  (Task 1), `BackgroundService` (Task 6).
- **Produces:**
  - `class SessionTimings`, `const`, with `lingerAfterTrip = 2min` and
    `idleLimit = 10min`.
  - `class VinConflict` with `String vin` and `Vehicle? matching`.
  - The class is `class DriveSession extends ChangeNotifier with WidgetsBindingObserver`.
    Its constructor is
    `DriveSession({required ObdController obd, required TripRecorder recorder, required VehicleRepository vehicles, required BackgroundService service, SessionTimings timings = const SessionTimings(), bool observeLifecycle = true, DateTime Function() now = DateTime.now})`.
  - Members:
    - `Future<void> load()`;
    - `List<Vehicle> vehicles`, `Vehicle? selected`;
    - `selectVehicle(id)`: throws `StateError` while `recorder.current != null`;
    - `addVehicle(VehicleDraft)`, `updateVehicle(Vehicle)`, `deleteVehicle(id)`;
    - `Future<void> connect(ObdDevice)`: throws `StateError('Choose a car first')` when
      `selected == null`;
    - `autoConnect()`, `disconnect()`;
    - `VinConflict? vinConflict`;
    - `Future<void> resolveVinConflict({required bool switchToMatching})`;
    - `String get notificationText`;
    - `@visibleForTesting Future<void> tick()`.

**Behaviour:**
- **`connect`:**
  - call `service.start('Connecting to adapter')` first, while the app is in front;
  - then `obd.connect(device)`;
  - on reaching `ready` or `ecuAsleep`, call `vehicles.rememberAdapter(selected, device)`.
- **The recorder's vehicle** is set to `selected` whenever it changes.
- **VIN gate**, run when `obd.vin` becomes non-null for a `connectionId`:
  - selected has no VIN and `byVin` finds nothing → `setVin`;
  - selected VIN equals the read VIN → OK;
  - otherwise → `vinConflict = VinConflict(vin, matching: byVin(vin))` and
    `recorder.blocked = true`. This covers both another saved car and an unknown VIN
    (my call, extending the spec under anti-goal 2).
- **`resolveVinConflict`:**
  - `switchToMatching: true` → select the matching car;
  - `false` → record as the selected car for this connection only, without saving the
    VIN;
  - both clear the conflict and set `blocked = false`.
- **Notification text**, pushed with `service.update` only when it changes:
  - connecting or initializing → `'Connecting to adapter'`;
  - ECU asleep → `'Adapter connected · ignition off'`;
  - ready with no trip → `'Connected · waiting for engine'`;
  - recording → `'Recording trip · N min'`, where N is whole minutes;
  - reconnecting → `'Adapter lost · reconnecting'`.
- **Service stop.** `service.stop()` is called when `obd.status` becomes `disconnected`
  or `error`.
- **Linger and idle** (run from `tick()`, with a 1 s timer in production):
  - after a trip ends with `engineOff`, disconnect if no new trip has started within
    `lingerAfterTrip`;
  - while connected with no trip and no earlier trip in this connection, disconnect
    after `idleLimit` (my call: it stops an idle adapter draining the car battery and
    the phone).
- **`autoConnect`** is called after `load()` and on `AppLifecycleState.resumed`. It does
  something only if:
  - `selected?.adapterAddress != null`;
  - `obd.status` is `disconnected` or `error`;
  - it has not already been tried in this foreground period (the flag resets on
    `paused`).

  The device name is `adapterName ?? 'Saved adapter'`.
- **Deleting the selected car** clears the selection.

- [ ] **Step 1: Write the failing tests:**
  - `connect without a car throws`.
  - `connect starts the service first and remembers the adapter`: the first
    `FakeBackgroundService` call is `start`, and the car's `adapterAddress` is set.
  - `first VIN is learned`: `car.vin = 'MAT39100000000000'`, so the selected car's `vin`
    becomes that value.
  - `VIN of another saved car blocks recording`: two cars, and the read VIN belongs to
    the second. Then `vinConflict.matching.id == second.id`, `recorder.blocked == true`,
    and with the engine running no trip starts.
  - `resolve by switching selects the matching car and unblocks`.
  - **Review Focus 4**, `no VIN means no conflict`: `car.vin = null` → `vinConflict` is
    null and a trip starts.
  - `selectVehicle during a trip throws StateError`.
  - `linger disconnects 2 min after engine off`: with timings `lingerAfterTrip: 200ms`,
    the engine stops → trip ends → `tick()` after 250 ms → `obd.status` is
    `disconnected` and `service.stop` is called.
  - `idle connection disconnects after the idle limit`.
  - `notification text follows the state`: the texts include
    `'Adapter connected · ignition off'` and `'Recording trip · 0 min'`.
  - `autoConnect uses the saved adapter once per foreground`.
  - `deleting the selected car clears selection`.
- [ ] **Step 2:** Run `flutter test test/session`. Expected: FAIL.
- [ ] **Step 3:** Implement `DriveSession`.
- [ ] **Step 4:** Run all tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(session): drive session with VIN gate, auto-connect and service`.

---

### Task 8: CSV export

**Files:**
- Create: `app/lib/services/export/trip_csv.dart`
- Create: `app/lib/services/export/trip_exporter.dart`
- Create: `docs/CSV_FORMAT.md`
- Test: `app/test/export/trip_csv_test.dart`
- Test: `app/test/export/trip_exporter_test.dart`

**Interfaces:**
- **Consumes:** `Trip`, `TripEvent`, `StoredSample`, `TripRepository`, `Vehicle`,
  `VehicleRepository`, `ObdParameter` (to map a pid to `name`, `unit` and `decimals`;
  pid −1 is `batteryVoltage`).
- **Produces, in `trip_csv.dart`:**
  - `class TripExportData` with `Trip trip`, `Vehicle vehicle`,
    `List<StoredSample> samples`, `List<TripEvent> events`.
  - `class TripCsv` with:
    - `static String baseName(TripExportData)` →
      `<car>_<yyyy-MM-dd>_<HHmm>`, using local time from `tzOffsetMin`; the car name
      keeps only `[A-Za-z0-9_-]`, and spaces become `_`;
    - `static String raw(TripExportData)`;
    - `static String grid(TripExportData)`.
  - **Raw file:**
    - Metadata lines `# key: value`, in this order: `car, make, model, year,
      transmission, engine_cc, vin, trip_id, started_utc, ended_utc, tz_offset_min,
      end_reason, tag, note, adapter, adapter_identity, protocol, ecu, resting_voltage_v,
      resting_voltage_utc, lat, lon, location_accuracy_m, distance_km, app_version`.
    - In the note, newlines become spaces.
    - Then the header:
      `kind,time_utc,time_ms,requested_ms,latency_ms,name,pid,value,unit,quality,ecu_source`
    - Then rows sorted by time:
      - samples: `kind=sample`, where `name` is the `ObdParameter` enum name and `pid`
        is hex, or `ATRV`;
      - events: `kind=event`, where `name` is the event type and `value` is the event
        value.
    - Cells holding a comma, quote or newline are RFC 4180-quoted.
  - **Grid file:**
    - Header: `time_utc,t_s,<names of the parameters present, in ObdParameter order>,ac`.
    - One row per whole second, from the floor of the first `receivedAt` to the last.
    - Each cell holds the newest valid sample with `receivedAt <= t` and
      `t − receivedAt < 5s`, formatted with the parameter's `decimals`; otherwise it is
      blank.
    - `ac` is the AC state at `t`: `unknown`, `on` or `off`.
- **Produces, in `trip_exporter.dart`:**
  - The constructor is `TripExporter({required TripRepository trips, required VehicleRepository vehicles, Future<Directory> Function()? tempDir, Future<void> Function(List<String> paths)? share})`.
    The default `share` uses `SharePlus.instance.share(ShareParams(files: ...))`.
  - `Future<List<String>> writeFiles(String tripId)` returns the paths of the raw and
    grid files.
  - `Future<void> shareTrip(String tripId)`.
  - `Future<int> shareAll(String vehicleId)` covers finished trips that are not short and
    not tagged `test`, and returns the trip count.

- [ ] **Step 1: Write the failing tests:**
  - `raw has metadata, header and time-ordered rows`:
    - 3 samples and 1 `ac` event;
    - the first line is `# car: Civic`;
    - `# transmission: automatic` is present;
    - the header line matches exactly;
    - the event row appears between samples by time.
  - **Review Focus 5**, `note with comma quote newline stays one line`:
    - the note is `'fan, "loud"\nafter wash'`;
    - there is exactly one line starting with `# note:`;
    - `pandas`-style parsing is simulated by splitting the non-comment lines with a
      minimal RFC 4180 reader in the test, and every row has 11 cells.
  - `grid blanks values 5 s old`:
    - coolant at t=0 with value 80, nothing after;
    - rows at t=0..4 → `80`;
    - row at t=5 → blank.
  - `grid ac column follows events`: `unknown` before the first event, then `on`, then
    `off`.
  - `baseName uses local time and safe car name`: car `"Alto VXR"`, start 08:30 UTC,
    offset +300 → `Alto_VXR_2026-12-10_1330`.
  - Exporter: `writeFiles writes two files into the temp dir`.
  - Exporter: `shareAll skips short and test trips`.
- [ ] **Step 2:** Run `flutter test test/export`. Expected: FAIL.
- [ ] **Step 3:** Implement `TripCsv` and `TripExporter`. Write `docs/CSV_FORMAT.md`
  with both formats and a pandas snippet:
  `pd.read_csv(path, comment='#')`, then pivot on `name`.
- [ ] **Step 4:** Run the tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(export): raw and 1-second CSV with share sheet`.

---

### Task 9: App wiring, cars, Home and Live

**Files:**
- Create: `app/lib/core/app_services.dart`
- Modify: `app/lib/main.dart` and `app/lib/app.dart`
- Create: `app/lib/features/cars/cars_screen.dart`
- Create: `app/lib/features/cars/car_form_screen.dart`
- Create: `app/lib/features/cars/car_picker_sheet.dart`
- Create: `app/lib/core/widgets/recording_banner.dart`
- Modify: `app/lib/features/dashboard/dashboard_screen.dart`
- Modify: `app/lib/features/live/live_screen.dart`
- Modify: `app/lib/features/live/widgets/device_picker_sheet.dart`
- Create: `app/lib/features/setup/background_setup_screen.dart`
- Modify: `app/test/widget_test.dart`
- Modify: `app/test/support/fakes.dart`: add `Future<AppServices> testServices({FakeCar? car})`.

**Interfaces:**
- **Consumes:** everything above.
- **Produces:**
  - `class AppServices` with `obd`, `recorder`, `session`, `trips`, `vehicles`,
    `exporter`, `background` and `location`.
  - `Future<AppServices> createAppServices({BluetoothTransport? transport, Database? db, BackgroundService? background, LocationProvider? location})`:
    calls `PulseDatabase.open()` when `db` is null, then `trips.recoverInterrupted()`,
    then `session.load()`.
  - `PulseDriveApp({required AppServices services})` provides each service with
    `ChangeNotifierProvider.value` or `Provider.value`.
  - `main()`: `WidgetsFlutterBinding.ensureInitialized()`, then
    `createAppServices()`, then `runApp`.

**Screens:**
- **Home vehicle card:**
  - shows the selected car (or "Add your car" leading to `CarFormScreen`) and a switch
    button that opens `showCarPicker`;
  - shows the connection state;
  - `RecordingBanner` shows `'Recording · mm:ss'` with the AC state, plus
    `recorder.lastError` in red when set; tapping it goes to the Live tab.
- **Device picker:** before it opens, if `session.selected == null`, push
  `CarFormScreen` instead.
- **Live:**
  - `ecuAsleep` → a card "Adapter connected · ignition off" with the battery voltage and
    the line "Resting voltage saved" once it is taken;
  - `reconnecting` → "Adapter lost · reconnecting…";
  - while recording:
    - a recording panel with two large buttons **AC ON** / **AC OFF**; the selected one
      is filled, and both are outlined while the state is unknown;
    - the line "AC: not set" while unknown;
    - a **Stop trip** button with a confirmation dialog;
  - `vinConflict` → a card. With a matching car it offers "This looks like
    <matching.name>. Switch?" with the buttons **Switch** and
    **Record as <selected.name>**. Without one it offers "This car's VIN doesn't match
    <selected.name>." with **Record anyway** and **Disconnect**.
- **CarFormScreen:**
  - fields name, make, model, year (1990 to the current year + 1), transmission as a
    `SegmentedButton`, and engine cc (optional, 600–5000);
  - validation messages appear inline;
  - after the first car is saved, push `BackgroundSetupScreen`.
- **BackgroundSetupScreen:**
  - three rows, each with a status chip and an action button: notifications
    (`requestNotifications`), battery (`requestBatteryUnrestricted`), and location for
    weather (`location.requestPermission`);
  - a note for Xiaomi, Oppo, Vivo, Infinix and Tecno phones: "Settings → Apps →
    PulseDrive → Battery → No restrictions, and allow Autostart".

- [ ] **Step 1: Write the failing widget tests.** They use `testServices()`, with
  `FakeCar`, the no-isolate in-memory database, `FakeBackgroundService` and
  `FakeLocation`, and drive time with `pump(Duration)` loops as in Step 2.
  - `no car: connect asks to add a car first` → `CarFormScreen` is shown.
  - `adding a car selects it and shows setup`.
  - `engine running shows recording banner and AC buttons` → find
    `'Recording · 00:0'`, `'AC: not set'`, **AC ON**.
  - `tapping AC ON records an event and fills the button`.
  - `ignition off shows the ignition-off card` (`car.ignitionOn = false`).
  - `vin conflict card offers switch`.
  - Update the 3 existing Step 2 widget tests to `PulseDriveApp(services: ...)`.
- [ ] **Step 2:** Run `flutter test test/widget_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the wiring and the screens, using the existing theme colours
  (`AppColors.teal`, `amber`, `red`).
- [ ] **Step 4:** Run all tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ui): cars, recording controls, ignition-off and VIN states`.

---

### Task 10: Trips tab, trip detail, More menu

**Files:**
- Modify: `app/lib/features/trips/trips_screen.dart`
- Create: `app/lib/features/trips/trip_detail_screen.dart`
- Create: `app/lib/features/trips/trips_controller.dart`
- Modify: `app/lib/features/more/more_screen.dart`
- Test: `app/test/trips_ui_test.dart`

**Interfaces:**
- **Consumes:** `TripRepository`, `TripExporter`, `DriveSession` and `TripRecorder`
  (`tripEnded` triggers a reload).
- **Produces:** `class TripsController extends ChangeNotifier` with:
  - `Future<void> reload()`;
  - `String? vehicleFilter`;
  - `List<Trip> trips`;
  - `int storageBytes`.

**Screens:**
- **Trips list:**
  - filter chips "All" plus one per car;
  - a row per trip with: the date and time, the duration (`h:mm` or `m:ss`), distance
    to 1 decimal place in km, the number of AC events, an end-reason icon, and chips
    for "Short", "Interrupted" and the tag when it is not `normal`;
  - the footer shows the storage used in MB;
  - the empty state reads: "No trips yet. Connect in the car and start the engine."
- **Trip detail:**
  - Summary: car, start and end in local time, duration, distance, end reason.
  - Context: resting voltage (or "Not measured, ignition was on at connect"),
    location (lat/lon to 3 decimals, or "Not recorded").
  - Recorded data: a list of PID names, each with its count and average rate
    `count / duration` in readings/s to 2 decimal places.
  - Gaps: the count and total seconds, from `gap_start` / `gap_end` events.
  - Tag: a dropdown.
  - Note: a text field with **Save**.
  - Buttons: **Export CSV**, which calls `exporter.shareTrip`, and **Delete**, which
    asks "Delete this trip and its readings?" and then deletes.
- **More:** new entries for "My cars" (`CarsScreen`), "Background recording setup" and
  "Export all trips" (pick a car, then `shareAll`, then a SnackBar
  `'Shared N trips'`). The About entry stays.
- **CarsScreen:** list, add, edit and delete. Deleting a car that has trips shows
  "Delete its N trips first" instead of deleting.

- [ ] **Step 1: Write the failing widget tests:**
  - `trips list shows a finished trip with distance and AC count`: seed via the
    repository.
  - `short and interrupted chips appear`.
  - `detail shows resting voltage and per-PID rate`.
  - `delete asks for confirmation then removes the trip`.
  - `export calls share with two files`: the fake share in `TripExporter` records the
    paths.
  - `deleting a car with trips is refused with the count`.
- [ ] **Step 2:** Run `flutter test test/trips_ui_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the screens.
- [ ] **Step 4:** Run all tests and analyze. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(ui): trips list, trip detail, export, cars management`.

---

### Task 11: Verification, docs and delivery

**Files:**
- Create: `docs/PHONE_TEST_STEP3.md`
- Modify: `docs/DEVELOPMENT_PLAN.md`: Step 3 becomes "Done (date), needs phone test" and
  Step 4 becomes "Next". Add the report changes from the spec's last section.
- Modify: `README.md`, the packages list.

- [ ] **Step 1:** Run `flutter analyze && flutter test`.
  Expected: "No issues found!" and every test passes. Record the count.
- [ ] **Step 2:** Run `flutter build apk --release`.
  Expected: `app-release.apk` is built. Copy it to
  `builds/PulseDrive-step3-release.apk`.
- [ ] **Step 3:** Run
  `grep -rn "'04'\|\"04\"" app/lib/services/obd/`.
  Expected: no command builder sends mode 04. Then confirm that
  `Elm327Client.isAllowed('04')` is false in `elm327_client_test` (the test already
  exists).
- [ ] **Step 4: Write `PHONE_TEST_STEP3.md`.** It covers:
  - install;
  - the setup screen;
  - Test 1: ignition off → resting voltage;
  - Test 2: a 10+ minute drive with the screen locked, with an AC change before
    moving;
  - Test 3: a restart at a shop within 2 minutes → two trips;
  - Test 4: export → open in Excel;
  - what to send back: the trip CSVs, the phone model, and any gaps shown in trip
    detail.
- [ ] **Step 5:** Commit: `docs: Step 3 phone test and plan update`.
- [ ] **Step 6: Deliver.**
  - Stage the changed files under `/mnt/user-data/outputs/PulseDrive/`.
  - Write them to `C:\Users\USER\Desktop\fyp\PulseDrive\` with `device_commit_files`:
    source in batches, with the APK separately by `fileUuid` after `SendUserFile`.
  - Send the APK and a source zip in chat.
  - Update the project doc `claude/development-log.md`.
