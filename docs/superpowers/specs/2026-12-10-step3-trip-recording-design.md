# Step 3 design: trip recording

Date: 10 Dec 2026. Status: waiting for Saad's approval. Epics: E1, E3, E6 (report V1.10).

## Why

The baseline models (E4) and all four fault families (E12–E15) need weeks of normal
driving from the team's own three cars, across seasons. Recording must start now so we
have winter data in December–February and hot-weather data from April. Step 3 is the
first step that produces data the ML side (Step 7) can use.

**Success:** each of the three cars records every normal drive without anyone having to
remember to press Record. Each trip exports as a CSV with:
- a timestamp on every reading;
- which car it was;
- AC state;
- a location the weather can later be looked up from.

## Goals

- Trips start automatically once the adapter is connected and the engine is running, and
  stop automatically when the engine stops (Saad chose option B).
- Recording continues with the screen locked or another app open.
- The app survives the adapter dropping when the engine is cranked, and carries on
  recording the same trip.
- AC on/off is captured with one tap.
- The trip list and CSV export (share sheet: WhatsApp, Drive) let the team pass
  recordings to the ML side.

## Non-goals (later steps)

- Cloud sync and login: Step 4.
- Trouble codes: Step 5.
- Weather lookup and driving-state classification: Step 6. Step 3 only stores what
  Step 6 needs (location and time).
- Detection and alerts: Step 8+.
- Recording without opening the app (option C, rejected): Android's background
  restrictions make it fragile across phone brands.

## Anti-goals (a failure even if it "works")

- **Wrong labels.** For example, AC state carried over from the last trip and assumed
  correct. An unknown state must stay "unknown".
- **Trips under the wrong car.** One car's data mixed into another's baseline poisons
  both.
- **Asking the driver to interact while driving.** Anything needed must be one large
  tap, done before moving or by a passenger.
- **Silent data loss.** If recording stops, the trip and the notification must say so.
- **Any ECU-changing command.** The read-only allow-list from Step 2 stays unchanged.

## Approaches considered

| | How a trip starts | Trade-off |
|---|---|---|
| A | The user taps Start | Simplest, but forgotten trips are lost |
| **B (chosen)** | The user opens the app; it connects to the adapter, and the trip starts when the engine runs | Few missed trips, small extra work |
| C | Fully hands-free, without opening the app | Most data, but Android background-start limits and OEM battery killers make it unreliable |

## Design

### 1. Connection lifecycle (change to the Step 2 controller)

**Two levels of "connected".** Step 2 treats "the ECU answers" as connected. Step 3
separates two states:
- `adapterConnected`: the socket is open and ATRV works. The adapter is powered from the
  OBD socket even with the ignition off.
- `ecuAwake`: mode-01 requests answer.

**Ignition off.**
- Connecting with the ignition off is no longer an error. The app shows
  "Adapter connected, ignition off".
- It probes `0100` every 5 seconds with a 10-second timeout.
- It reads ATRV every 10 seconds.

**Resting battery voltage (for E13).** The first ATRV reading taken while the ECU is
asleep is kept as the resting battery voltage, together with when it was taken.

**Auto-connect.** When the app opens and a car with a remembered adapter is selected, it
connects once automatically. The user can always connect or disconnect by hand.

**Auto-reconnect.** After an unexpected drop (adapter reset while cranking, or Bluetooth
glitch), the app reconnects every 5 seconds for up to 3 minutes:
- A trip in progress stays open, and the gap is recorded as an event.
- After 3 minutes without the adapter, the trip is closed and the service stops.

**After the engine stops.** The connection is kept for 2 more minutes, which catches a
quick restart at a shop. Then the app disconnects and the service stops, so the phone
does not drain in the user's pocket.

### 2. Background running

**Own Kotlin foreground service.** I chose this over a plugin: it is small (one service
class), easy to explain in the viva, and works with the Bluetooth bridge we already
have.
- Service type: `connectedDevice`.
- A notification is always visible: "PulseDrive: connected" or "Recording trip: 12 min".
- A partial wake lock is held only while connected.

**When it starts.** The service starts when the user connects, while the app is in front.
Android 12+ forbids starting it later from the background, so it is never started at trip
start. It stops when the connection ends.

**Polling stays in Dart.** The Dart engine keeps running while the process is alive.

**Known limit.** Swiping the app away from recent apps ends recording. On the next
launch, recovery closes that trip at its last saved reading and marks it "interrupted".

**Setup screen**, shown on the first trip and reachable from More. Each item stays
optional; nothing is forced:
- notification permission (Android 13+);
- "Allow background battery use" (battery optimisation exemption);
- a short note for Xiaomi, Oppo, Vivo, Infinix and Tecno phones (autostart / no
  restrictions).

**Manifest permissions added:**
- `FOREGROUND_SERVICE`
- `FOREGROUND_SERVICE_CONNECTED_DEVICE`
- `WAKE_LOCK`
- `POST_NOTIFICATIONS`
- `ACCESS_COARSE_LOCATION`
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`

### 3. Cars

There is a local "My cars" list, and a car must be selected before connecting. Each car
records:
- name, make, model, year;
- transmission: manual or automatic (E15 idle depends on it);
- engine size (optional);
- the last adapter address used;
- VIN, if the car gives it.

**VIN check.** The app reads `0902` once per connection.
- If the car returns a VIN that belongs to a different saved car, recording is blocked
  until the user confirms which car this is.
- If the car gives no VIN (common on some local models), the selected car is used.

The selected car cannot be changed during a trip.

### 4. Trip rules

**Start.** RPM > 400 in 3 consecutive readings starts a trip. The last 10 seconds of
readings before the start are kept from a rolling buffer and saved into the trip, which
captures the idle right after start-up.

**Stop.** A trip stops when one of these holds:
- RPM is 0, or the ECU is silent, for 20 seconds;
- the adapter has been unreachable for 3 minutes;
- the user taps Stop.

**Minimum length.** A trip shorter than 60 seconds of engine running is kept but marked
"short", and the export skips it by default.

**After a manual Stop.** No new trip auto-starts until the engine has stopped once.
Otherwise Stop would restart the trip at once.

**Polling during a trip** is the same as Step 2: all supported parameters, three tiers.

**Permissions** (location, notifications) are asked on the setup screen or when adding a
car, never by a pop-up during an auto-started trip.

**AC state.**
- Starts as "unknown" on every trip.
- One large toggle on the recording screen sets it on or off.
- Every change is a timestamped event.
- Nothing carries over from the last trip (anti-goal 1).

**Location.**
- One coarse location fix at trip start, so the weather can be looked up in Step 6.
- If permission is denied or there is no fix within 20 seconds, the trip is saved
  without one.
- No GPS track.

**Notes.** A trip can get a free-text note and a tag, editable after the trip. Tags:
- normal;
- known fault;
- after repair;
- test (excluded from ML).

### 5. Storage (SQLite, `sqflite`)

The schema follows AutoPulseAI's sessions/samples layout (credited), with PulseDrive's
context added.

- `vehicles`:
  - `id` (uuid), `name`, `make`, `model`, `year`;
  - `transmission`, `engine_cc`, `vin`, `adapter_address`;
  - `created_at`.
- `trips`:
  - `id` (uuid), `vehicle_id`, `adapter_name`, `adapter_identity`, `protocol`,
    `ecu_source`, `supported_pids`;
  - `started_at`, `ended_at` (epoch ms UTC), `tz_offset_min`;
  - `end_reason`: engine_off | adapter_lost | user | interrupted;
  - `resting_voltage_v`, `resting_voltage_at`;
  - `lat`, `lon`, `location_accuracy_m`;
  - `distance_km`, `sample_count`;
  - `tag`, `note`, `app_version`.
- `samples`:
  - `trip_id`, `pid`, `value`, `quality`;
  - `requested_at`, `received_at` (epoch ms), `latency_ms`, `ecu_source`.

  This is one row per reading, the long format. It is not a fake simultaneous snapshot.
- `events`:
  - `trip_id`, `at`;
  - `type`: ac | gap_start | gap_end | note;
  - `value`.

**Write path.** Samples are queued and written in one transaction per second. A crash
loses at most about one second of readings.

**Recovery on launch.** Any trip without `ended_at` is closed at its last sample and
marked `interrupted`.

**Distance.** Integrated from speed readings over time.

**Size.** Roughly 3–5 MB per driving hour. The trip list shows the storage used.

### 6. Screens

**Home.**
- Selected car with a switcher.
- Connection state.
- When a trip is running, a "Recording 12:34" banner.

**Live** (from Step 2), plus:
- a recording banner;
- the AC toggle;
- a Stop button.

**Trips tab.**
- Trips are grouped by car and listed newest first. Each row shows date, duration,
  distance, AC events, end reason, and flags for "short" and "interrupted".
- Trip detail shows:
  - a summary;
  - which PIDs were recorded and their average rate;
  - gaps;
  - resting voltage;
  - the note and tag;
  - buttons for Export CSV and Delete (with confirmation).

**More.**
- My cars: add, edit, delete. A car with trips cannot be deleted without deleting its
  trips first.
- Background recording setup.
- Export all trips of a car.

### 7. Export

Export uses the share sheet (`share_plus`). One trip produces:
- `<car>_<date>_<time>_raw.csv`: the samples in long format, plus the events, with a
  metadata header block as `#` comment lines: car, transmission, protocol, resting
  voltage, location, tag.
- `<car>_<date>_<time>_1s.csv`: a 1-second grid with one column per PID. Each column
  holds the last value only if it is under 5 seconds old, otherwise it is blank. It also
  has an AC column.

  This file is for looking at in Excel. The ML side (Step 7) builds its own 5-second
  windows from the raw file.

"Export all" shares every non-test trip of a car as separate files. Recordings are never
committed to Git (`data/` is ignored).

### 8. Tests (run before anything reaches the phone)

- **Trip state machine with the fake car:**
  - auto-start;
  - the pre-start buffer;
  - auto-stop on RPM 0;
  - ECU silent → stop;
  - adapter drop during cranking → reconnect into the same trip;
  - 3-minute loss → closed;
  - short trip flagged.
- **Repository with in-memory SQLite (`sqflite_common_ffi`):**
  - create trip, append, finish;
  - recovery of an unfinished trip;
  - delete cascade.
- **CSV:**
  - header block;
  - long rows;
  - 1-second grid with the 5-second staleness rule.
- **VIN mismatch** blocks recording.
- **Widget tests:**
  - car required before connecting;
  - recording banner;
  - AC toggle writes an event;
  - trip list and detail.
- **Build checks:** `flutter analyze` must be clean; the debug and release APKs must
  build, which also compiles the Kotlin service.

**On the phone (needs Saad).** Drive with the screen locked for 10+ minutes and confirm
there are no gaps. Then confirm the export opens in Excel.

## My calls (Saad to check)

- Trip start at RPM > 400 for 3 readings; stop after 20 s at RPM 0 or ECU silent.
- Reconnect for 3 minutes; keep the connection 2 minutes after the engine stops.
- AC starts as "unknown" every trip.
- One coarse location per trip, no GPS track.
- Car must be selected before connecting; a VIN mismatch blocks recording.
- Own Kotlin foreground service, not a plugin.
- Swiping the app away ends recording (documented limit).
- New packages:
  - `sqflite`, `path`, `path_provider`, `uuid`, `share_plus`, `geolocator`;
  - `sqflite_common_ffi` (tests only).

## Left to the builder

- Exact widget layout, which follows the Step 1 theme.
- Notification text.
- Batch sizes.
- Code structure under `lib/services/recording/` and `lib/features/trips/`.

## Report sections to update later

- **E1:** the two-level connection (adapter vs ECU), auto-reconnect and auto-start.
- **E3:** location stored once per trip for the weather backfill.
- **E6:** CSV export format.
- **E13:** resting voltage is taken from ATRV with the ignition off.
