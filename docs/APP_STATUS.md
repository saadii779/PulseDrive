# PulseDrive app: what is built and what is missing

## 0. Rebuild, 22 Dec 2026 (read this first)

The app is being rebuilt from an empty project, version **1.0.0-dev.3+12**. Everything
below section 0 describes the **previous** app (v0.6.0, commit `f228558`), which is no
longer in `app/`. It stays here as the list of what the rebuild must bring back.

| Part of the new app | Code | Car or phone verified |
|---|---|---|
| Register, log in, log out, saved session (E10-US1) | Done, automated tests pass | No |
| Email code and password reset (E10-US1, E10-US5) | Done, automated tests pass | No. Needs custom SMTP in Supabase first |
| Screens with sample data until a car is added | Done, automated tests pass | No |
| Adapter connection, live readings, reconnect (E1) | Done, automated tests pass against a fake adapter | No |
| Reading trouble codes (E2) | Codes only. Their meanings are not built | No |
| AC button, driving state (E3) | Done. The passenger's Correct/Wrong check has no screen yet | No |
| Automatic recording, trips, graphs, tags, CSV export (E6) | Done, automated tests pass | No |
| Recording with the screen locked or the app swiped away | Swiped away: worked in the Android 12 emulator on 23 Dec 2026 (one trip, 4 min, longest gap 3.9 s, simulated car). Screen lock: not tried | No |
| Separate cars and trips per account | Done, automated tests pass | No |
| Simulated car, for trying the app without an adapter | Done, automated tests pass | No |
| Baselining: learn each car's normal on the phone (E4) | Done, tested on generated drives only | No |
| Outside temperature from Open-Meteo, after the owner agrees (E3-US1) | Done, tests use a made-up answer; the app itself has never called the service | No |
| Demo car with pretend drives | Done, automated tests pass. On 23 Dec 2026 it learnt all four systems in the Android 12 emulator and kept them after the app was closed | No |
| Fault detection and alerts | FYP-II. Engine kept on branch `claude/fault-checks`, no screens | No |
| Cloud backup | Not built | No |

Look since 22 Dec 2026: light green theme, a four-part health ring around a Civic
photo, and motion that stops by itself. Seen in test screenshots only, not on a phone.

**E4 after 23 Dec 2026** (code done, no car verified):

| Story | State |
|---|---|
| US1 Baselining period | Done: three days, 60 usable minutes, three minutes each of idle, town and highway. Progress is shown |
| US2 Conditional model | Done: ridge or condition median, whichever is better on days it did not see; stored with a version. Matches the Python pipeline within 1e-6 |
| US4 Contamination guard | Part: engine light, stored and pending codes, tags, short and patchy drives and impossible readings are left out, and the owner sees why. Readiness monitors are not read. A fault without any code during the first days would still be learnt |
| US6 Learn again after a repair | Done per family, can be undone. There is no service log to start it from (E7) |
| US3, US5, US7 Detection, sensitivity | FYP-II |

Designs: `docs/superpowers/specs/2026-12-23-baselining-design.md` and
`docs/superpowers/specs/2026-12-22-connection-and-recording-design.md`.
What to try on a phone: `docs/PHONE_TEST_CONNECTION.md`. The older `PHONE_TEST_STEP*`
files describe the previous app's screens.

State of the code on 18 Dec 2026, version **0.6.0+6**. Written by reading the code in this folder and comparing it with the acceptance criteria in `docs/USER_STORIES.md`. Update this file at the end of every epic.

## 1. Summary

- **Works today (in automated tests; the screens also run in the emulator, which has no Bluetooth):** connect to an adapter, live readings, automatic trip recording with the screen locked, live driving state, trip history, graphs, readings check, CSV export, and a Python pipeline that trains and scores per-car models.
- **Does not exist yet:** any alert, any fault check inside the app, code meanings, login, cloud, Urdu, workshop portal, AI assistant.
- **Car verified: nothing.** No phone test has been reported back and none of the 78 report test cases has been run in a car.

| Check | Result |
|---|---|
| Python pipeline tests | 76 passed, re-run on 18 Dec 2026 |
| Flutter tests | 188 passed on 18 Dec 2026 (176 + 12 login tests), run on Linux with Flutter 3.47.1. Not yet re-run on Saad's PC |
| Injected faults, synthetic 5-day Civic | 5 of 5 found, 0 false alarms (development log). Software check only, **not accuracy** |

## 2. What the user sees

| Tab | Content |
|---|---|
| **Home** | Selected car, car picker, Add car, connection card |
| **Live** | Adapter picker (paired devices), recording panel with AC ON/OFF and Stop, driving-state card with passenger Correct/Wrong, live tiles with age and stale mark, VIN conflict card, ignition-off card, "Copy car report" |
| **Trips** | List with chips (short, interrupted, tag) and storage used. Detail: duration, distance, engine check, resting voltage, minutes per driving state, readings check, graphs, tag and note, export, delete |
| **Alerts** | Placeholder: always "No alerts" |
| **More** | My cars, background recording setup, export all trips, About. Service log and Workshop are disabled entries marked FYP-II |

Text is English only.

## 3. How it fits together

```
ELM327 adapter (Bluetooth Classic)
  -> ElmBluetoothBridge.kt        channels pulsedrive/obd/*
  -> BluetoothTransport
  -> Elm327Client                 one command at a time, read-only allow-list
  -> ObdController                connect, discover PIDs, poll, reconnect
       -> Live screen
       -> TripRecorder            uses TripStateMachine + DrivingStateTracker
            -> TripRepository -> SQLite (pulsedrive.db)
                 -> trip detail, graphs, readings check
                 -> TripExporter -> CSV -> laptop: ml/pulsedrive_ml -> model JSON
                                                   (not read by the app yet)
```

`DriveSession` sits on top: selected car, VIN check, foreground service, auto-connect, idle disconnect. `createAppServices()` in `core/app_services.dart` builds everything once; tests pass fakes there. State is shared with `provider`.

| Folder in `app/lib` | Content |
|---|---|
| `core/` | Theme, navigation, shared widgets, formatting, `kAppVersion` |
| `features/` | Screens: `dashboard`, `live`, `trips`, `alerts`, `more`, `cars`, `setup`, `shell` |
| `models/` | `obd.dart`, `trip.dart`, `vehicle.dart` |
| `services/obd/` | Transport, client, parser, controller |
| `services/recording/` | Trip state machine and recorder |
| `services/driving/` | 5-second windows and driving state |
| `services/quality/` | Sensor-error rules, readings check, graph points |
| `services/storage/` | Database and repositories |
| `services/export/`, `location/`, `background/`, `session/` | CSV, coarse location, foreground service, drive session |

Kotlin (`app/android/app/src/main/kotlin/com/pulsedrive/pulsedrive/`): `ElmBluetoothBridge`, `RecordingService` (foreground service, type `connectedDevice`, wake lock), `ServiceBridge`, `MainActivity`.

### Signals read

| Tier | Signals |
|---|---|
| Every loop | RPM `0C`, speed `0D`, load `04`, throttle `11` |
| Every 2 s | Coolant `05`, short/long trim `06`/`07`, MAF `10`, MAP `0B`, intake `0F`, relative/commanded throttle `45`/`4C`, battery voltage `ATRV` |
| Every 10 s | Fuel system `03`, outside temperature `46`, fuel level `2F`, ECU voltage `42` |
| Once per connection | Supported PIDs, protocol, VIN `0902` |
| Once per trip | Engine light `0101`, stored codes `03`, pending codes `07` |

### Timing rules

| Rule | Value | Where |
|---|---|---|
| Trip starts | RPM > 400 for 3 readings, plus 10 s pre-roll | `TripRules` |
| Trip stops | 20 s engine off, 3 min adapter lost, or the user | `TripRules` |
| Reconnect | every 5 s for 3 min | `ObdTimings` |
| Disconnect when idle | 2 min after a trip, 10 min with no trip | `SessionTimings` |
| Driving state | 5 s windows; "No data" after 10 s of silence | `DrivingStateTracker` |
| Live value marked stale | 12 s | `LiveTile` |

### Database (`PulseDatabase`, version 2)

- `vehicles`: car details, VIN, saved adapter
- `settings`: key and value
- `trips`: start/end, end reason, resting voltage, coarse location, distance, tag, note, app version, engine light and codes
- `samples`: one row per reading, with request and receipt time, latency and quality
- `events`: `ac`, `gap_start`, `gap_end`, `note`, `state`, `label`

## 4. Training pipeline (`ml/pulsedrive_ml`)

Commands: `check`, `weather`, `train`, `accept`, `score`. Chain: load CSV -> gate -> drop sensor errors -> 5 s windows with outside temperature, AC and state -> choose a model on held-out days -> freeze to JSON -> evaluate -> report.

| Model | Epic | Predicts | Inputs |
|---|---|---|---|
| `coolant` | E12 | Coolant, after 10 min running | Outside temp, speed, load, RPM, AC |
| `charging` | E13 | Battery voltage, engine running | RPM, AC, load, outside temp |
| `trim` | E14 | Short + long trim, closed loop | RPM, load, idle, coolant |
| `idle` | E15 | Warm idle RPM | AC, coolant, outside temp |
| `maf` | reference | Airflow | RPM, speed, throttle, coolant, intake |

A window is "unsure" when its condition (state + AC + 5 °C band) has under 30 training windows, or the outside temperature is more than 5 °C beyond the trained range. No model has been trained on real PulseDrive trips; `ml/models/` is empty.

## 5. Status of every story

**Built** = meets its criteria in code and tests. **Gap** = works, but a criterion is not met. **Part** = only some of it exists. **None** = not started.

**Total of 63: 7 Built, 10 Gap, 15 Part, 31 None.**

### E1 Connection and live data
| Story | Status | Missing |
|---|---|---|
| US1 Pair adapter | Built | |
| US2 Auto-reconnect | Built | |
| US3 Live readings | Gap | Criteria: other values every 5 s, stale after 5 s. Code: slow tier every 10 s, stale after 12 s |
| US4 Offline buffering | Part | Saved on the phone; sync needs E10 |
| US5 Connection status | Gap | Status is shown; there is no signal indicator |
| US6 Parameter selection | None | |

### E2 Trouble codes
| Story | Status | Missing |
|---|---|---|
| US1 Read codes | Gap | Read once at trip start and shown in trip detail. No diagnostics screen to read them on demand |
| US2 Code meaning | None | Urdu/English descriptions |
| US3 Freeze frame | None | Needs mode 02 (read-only) added to the allow-list |
| US4 Clear-code protection | Gap | Mode 04 is blocked. No explanation to the user and no log of the attempt |
| US5 Vehicle information | Part | VIN is read and matched to a car, not decoded |
| US6 Readiness monitors | None | `0101` is already read; the monitor bytes are not decoded |

### E3 Context
| Story | Status | Missing |
|---|---|---|
| US1 Outside temperature | Part | App stores the location only. Weather is added on the laptop, or PID 46 is used if the car has it |
| US2 AC state | Part | Toggle works; automatic inference does not exist |
| US3 Driving state | Gap | No "stop-and-go" label and no separate "warm-up" label |
| US4 Trip segments | Built | State changes are saved and shown as a band and minutes per state |

### E4 Baseline and detection (pipeline only; nothing runs in the app)
| Story | Status | Missing |
|---|---|---|
| US1 Baselining period | Part | Criteria: 3 days, 60 min usable, idle/city/highway coverage, 80% usable windows. Code: 2 days are enough and the rest is not checked |
| US2 Conditional model | Gap | No fallback when a car has no MAF |
| US3 Persistent residuals | Gap | Three-window events work. CUSUM uses one mean per trip, not per condition group; no 5-minute minimum; no check that a condition's tolerance is tight enough |
| US4 Contamination guard | Gap | Engine light, stored codes, tags and sensor errors are handled. **Pending codes** and incomplete monitors do not block training |
| US5 Multi-parameter | None | |
| US6 Re-baseline | None | |
| US7 Sensitivity | None | |

### E5 Alerts
All six stories: **None**. The Alerts tab is a placeholder.

### E6 Trips
| Story | Status | Missing |
|---|---|---|
| US1 Record, US2 History, US3 Graphs, US6 Delete | Built | |
| US4 Export | Gap | CSV only; the story also names PDF |
| US5 Compare trips | None | |

### E7, E8, E9
All stories: **None** (FYP-II). E8 was postponed on 11 Dec, but its before/after-repair data is still wanted for the evaluation.

### E10 Accounts and cloud
| Story | Status | Missing |
|---|---|---|
| US1 Login | Code done (18 Dec) | Email + password on Supabase Auth, 6-digit email code. Not run on a phone or against the live server yet. No roles (TC1 says role-based home) |
| US5 Recovery | Code done (18 Dec) | Reset by 6-digit email code. Needs the Supabase email template change in `docs/superpowers/specs/2026-12-18-step5d-login-design.md` |
| US2 Sync | None | Trips are not linked to the account yet; next part of Step 5d |
| US3 Multiple vehicles | Part | Add, edit, delete and select work on the phone, without an account |
| US4 Edit profile | Part | Car details can be edited; there is no user profile |

### E11 Security and privacy
| Story | Status | Missing |
|---|---|---|
| US1 Read-only | Gap | Forbidden commands are blocked but not logged |
| US2 Encryption | None | The database is not encrypted |
| US3 Consent | None | Only Android's permission prompts; no consent screen |
| US4 Data rights | Part | Export and delete per trip on the phone |
| US5 Secure sessions | None | Login exists; idle timeout and auto-logout not built |

### E12-E15 Fault families (pipeline only; no alerts and no named patterns)
| Story | Status | Missing |
|---|---|---|
| E12-US1 Fan failure | Part | The coolant model reacts; nothing separates "low speed only" from "every speed" |
| E12-US2 Thermostat | Part | Warm-up minutes are calculated but never compared with the car's normal |
| E13-US1 Weak battery | Part | **The app saves a resting voltage, but no code judges it.** The 4-hours-parked rule is missing, so a reading taken 20 minutes after a drive is saved as resting (E13-US1-TC2 would fail). `AT CV` calibration is not supported |
| E13-US2 Alternator | Part | The charging model uses AC as an input; the voltage drop at the AC switch is not measured |
| E14-US1 Vacuum leak | Part | The trim model reacts; "idle only" is not recognised as a pattern |
| E14-US2 Fuel economy | Part | L/100 km per trip (needs MAF, at least 1 km); no trend check |
| E15-US1 Throttle body | Part | Idle model and CUSUM in `score`; throttle position at idle is not used |

**This is stricter than the 18 Dec presentation**, which counts 18 stories as Built and says the E13 pipeline is built. Where they differ, this table is based on the acceptance criteria.

## 6. Other known issues

- Scan commands time out after 3 s while normal reads use 4 s. A timeout forces a reconnect.
- The trips list does not refresh when a trip starts while it is open.
- The first VIN seen is saved to whichever car is selected at that moment.
- Swiping the app away ends the recording; the trip is marked "interrupted".
- Opening a trip of an hour or more loads every reading and takes a few seconds.
- Random Forest JSON is 0.35-0.75 MB per model.

## 7. Before the next work

**Before the first car test**
1. **Put this folder in Git.** It has no `.git`. Commit the current state first, then push to a *private* repository.
2. **Choose one signing key.** The release build uses the debug key of the computer that built it. `builds/PulseDrive-step5b-release.apk` was built elsewhere, so an APK built on this PC will not install over it, and uninstalling **deletes all trips**. Switch to PC builds before real trips are recorded, or export the trips first. Back up `C:\Users\USER\.android\debug.keystore`.
3. Run `flutter test` and `flutter analyze` on this PC.
4. Follow `docs/PHONE_TEST_STEP2.md` to `STEP5B.md`, and keep each car's "Copy car report" text: it shows whether the car has MAF (10) and outside temperature (46).

**Design questions for Step 5c (fault check in the app)**
1. **Outside temperature on the phone.** The coolant, charging and idle models need it. The app has no weather client, and the main `AndroidManifest.xml` has no `INTERNET` permission, so a release build cannot go online. Use PID 46 where the car has it, otherwise Open-Meteo, otherwise "not judged".
2. How accepted model files reach the phone: bundled in the build or imported.
3. The Dart evaluator must match `predict_from_json` to 1e-6, including the `state|ac|band` cell key. Use a shared fixture, as for the driving state.
4. CUSUM totals per car must be stored (database version 3 with a migration).
5. What the user sees while a car is still learning or a trip is "unsure".

## 8. Documents that are out of date

| Document | Problem |
|---|---|
| `docs/DEVELOPMENT_PLAN.md` | "Later" and "FYP-II" rows use wrong epic numbers: workshop is E8 (not E11), AI assistant is E9 |
| `docs/CSV_FORMAT.md` | Does not list the `state` and `label` events added in 0.6.0 |
| `../PulseDrive_FYP_Report_Ch1-2_Final_v1.8.docx` | Has 11 epics. V1.10 has 15, and is not on this computer |
| Report V1.10 | Says Supabase Auth; the decision is Firebase Authentication. Ch. 1 and 3 still show cloud, workshop and AI as in scope for now |
