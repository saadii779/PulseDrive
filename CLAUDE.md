# PulseDrive: context for Claude Code

PulseDrive is a final year project (BS Software Engineering, CUST Islamabad). A Flutter Android app reads a car's OBD-II data through a cheap ELM327 Bluetooth adapter, learns that car's own normal behaviour under its driving conditions, and warns the owner early about four fault families: cooling, battery/charging, fuel mixture and idle.

- **Team:** Saad Afraz (lead; OBD, backend, integration), Rubab Zulfiqar (app UI), Sehar Mujtaba (ML). Supervisor: Mr. Zaheer Ahmed.
- **Deadline:** 15 June 2027.
- **Version:** 1.0.0-dev.3, being rebuilt from an empty project since 22 Dec 2026. Built so far: login, the new look, adapter connection, live readings, trip recording and export, and learning each car's normal (tested only against a fake adapter; `docs/APP_STATUS.md` section 0). The previous app (v0.6.0) is in Git history at `f228558`. **Nothing has been tested on a real car yet.**

The project was approved for its **context-aware** detection: it judges each reading against outside temperature, AC and driving state. Never simplify that to one fixed baseline or fixed thresholds.

## Read these first

| File | When |
|---|---|
| `docs/APP_STATUS.md` | Before any work: what is built, how it fits together, known gaps per story |
| `docs/USER_STORIES.md` | The requirements. Open only the epic you are working on |
| `docs/CSV_FORMAT.md`, `ml/README.md` | Before touching export or the training pipeline |
| `docs/superpowers/specs/` | Design of Steps 3, 4, 5a and 5b |

If a document disagrees with the code, trust the code and tell Saad. `docs/APP_STATUS.md` lists the documents known to be out of date.

## How to work with Saad

- He writes Roman Urdu mixed with English. Reply the same way, short and direct. Code, comments, commits and docs stay in English.
- Act as a senior developer. Give your honest opinion and the weakest point of an idea **before** starting. Do not agree by default and do not flatter.
- Ask the questions that change what gets built, then wait for his yes before you write code.
- Work in small steps. End each with something that runs, what was tested, and what was not.
- Never call something "done" or "working" on a car when only unit tests passed.

## The rebuild

On 22 Dec 2026 Saad decided to delete the old app and build a new one, with AutoPulseAI's look and flow as the reference. `ml/` and `docs/` stay. Login came first, at Saad's request. The epic rounds below still give the order for the rest. Reusing our own old code from `f228558` is fine when it fits.

**Every file adapted from AutoPulseAI** goes into `docs/REUSE_FROM_AUTOPULSEAI.md` and keeps a credit header.

Order by dependency, not by number (proposed 18 Dec 2026; confirm with Saad before Round 1):

| Round | Epics | Content |
|---|---|---|
| 1 | E1, E2, E3, E6 | Close the gaps in connection, codes, context and trips, then verify in a car |
| 2 | E4 (US1, US2, US4, US6) | Baselining: learn each car's normal on the phone |
| 3 | E10, E11 | Login, cloud backup, privacy (Step 5d) |
| FYP-II | E4 (US3, US5, US7), E5, E12-E15 | Anomaly detection and alerts for the four fault families |
| FYP-II | E7, E8, E9 | Service log, workshop portal, AI assistant |

**Scope, 23 Dec 2026 (Saad): baselining is FYP-I, anomaly detection is FYP-II.** The FYP-I app
must not score drives, raise alerts or say that a car is healthy. The detection engine written
before that decision is kept, tested but without screens, on branch `claude/fault-checks`.

Saad also chose to build and test the app before the first car test. A baseline from a car is
not to be trusted until E1, E3 and E6 have passed in at least one car: wrong readings give a
wrong baseline.

**For each epic**
1. Compare its stories with the code: built, gap, missing. Show Saad the list and get his yes.
2. Write a short design in `docs/superpowers/specs/` for anything that is not trivial.
3. Write the failing test first, then the code.
4. Run every check below.
5. Run the epic's test cases from `docs/USER_STORIES.md`. Say which ones need a car.
6. Update `docs/APP_STATUS.md`, then commit.

**Two separate statuses:** *Code done* (checks pass) and *Car verified* (Saad ran it in a car). Never merge them.

Saad also wants four subagents: business analyst (compares stories with code, guards scope, writes no code), UI designer (screens, theme and wording only), developer, and QA (runs tests and reports, does not fix). They are not created yet.

## Commands (Windows PowerShell)

```powershell
# App, from PulseDrive\app
flutter pub get
flutter analyze            # must report no issues
flutter test
flutter run --dart-define-from-file=supabase.json   # keys file is git-ignored; see app/README.md
flutter build apk --release

# ML, from PulseDrive\ml (venv is at PulseDrive\.venv, see ml/README.md to create it)
python -m pytest -q        # 76 tests at v0.6.0
python -m pulsedrive_ml check --data ..\data\Civic --car Civic
```

Flutter 3.47.1 is in `C:\src` (PATH has `C:\src\bin`). Android SDK platform 36, NDK 28.2.

## Rules that must never be broken

1. **Read-only car access.** Only commands allowed by `Elm327Client.isAllowed` may reach the adapter. Mode 04 (clear codes) and any write to the ECU are forbidden. Adding any command to the list needs a reason, a test and Saad's yes.
2. **Never invent data.** AC is `unknown` until someone taps it. Missing readings stay missing. Stale values are marked, never shown as live. Outside learned conditions the detector says "unsure".
3. **Synthetic results are a software check.** The 5-of-5 injected-fault result is not accuracy on real cars. Never present it as accuracy in the app, report or slides.
4. **Faulty trips never teach the baseline.** Keep the training gate (engine light, codes, tags).
5. **No secrets or recordings in Git:** `data/`, trip CSVs, `.env`, keys, the Supabase service-role key. VINs and locations are personal data.
6. **Keep the credit.** Files ported from AutoPulseAI (Arslan, github.com/Arslan30000/autoPulse-mobile) keep their header comment. Keep the README and About acknowledgement too.
7. **Never lose trips.** A schema change needs a new version in `PulseDatabase`, an upgrade step and a migration test.

## Contracts: change both sides together

| Contract | App side | Python side |
|---|---|---|
| Sensor-error rules | `app/lib/services/quality/reading_rules.dart` | `ml/reading_rules.json` |
| Driving state and 5 s windows | `app/lib/services/driving/driving_state.dart` | `ml/pulsedrive_ml/context.py`, `windows.py` |
| State fixture | `app/test/driving/driving_state_test.dart` | `ml/tests/fixtures/driving_state_cases.json` |
| Trip CSV | `app/lib/services/export/trip_csv.dart` | `ml/pulsedrive_ml/io.py`, `docs/CSV_FORMAT.md` |
| Signal names | `ObdParameter` in `app/lib/models/obd.dart` | `ml/pulsedrive_ml/names.py` |
| Learning and prediction | `app/lib/services/health/` (`condition_model.dart`, `baseline.dart`, `drive_window.dart`) | `models.py`, `selection.py`, `targets.py`; both checked against `ml/tests/fixtures/baseline_cases.json` to 1e-6 |
| Which trips teach | `teachBlock` in `learning.dart` | `gate.py` (the phone is stricter: 5 minutes, 80% usable) |

## Decisions already made (do not reopen without a reason)

- **Android only.** ELM327 over Bluetooth **Classic** (SPP), with our own Kotlin bridge. Not BLE.
- **Petrol cars only.** No CNG handling.
- **AC:** one-tap toggle now; automatic inference is only a later fallback.
- **Models:** ridge and condition median are the baseline, Random Forest is the comparison. LightGBM was dropped. No failure-date prediction.
- **Each car's normal is learnt on the phone** (ridge and condition median), agreed by Saad on 23 Dec 2026. Python on a laptop stays the reference and runs the Random Forest comparison. The report still says laptop only and must change.
- **Detection (FYP-II):** three 5-second windows in a row make an event; CUSUM across trips finds slow drift; an alert comes from CUSUM, not from one spike.
- **Login:** Supabase Auth, email and password, as built on 18 Dec 2026 (this matches the report).
- **AI assistant (FYP-II):** self-hosted open-source model with RAG, no fine-tuning.
- **Look:** light green theme with the four-part health ring around a real Civic photo (Saad's pick, 22 Dec 2026, replacing the dark theme). Motion must show something real (a reading, a state, an arrival), stop by itself, and respect the phone's "remove animations" setting. Photo credit: `app/assets/car/CREDIT.txt` and About.
- **Outside temperature:** from the car (PID 46), else Open-Meteo after the owner agrees, else missing.
- **Adapter:** Vgate iCar Pro BT3.0 (photo from Saad, 23 Dec 2026). Pairs as `V-LINK`, PIN 1234, and sleeps about 30 minutes after the car stops, according to shop listings.
- **Data:** the team's own cars, Arslan's Yaris recordings for development only, and a partner workshop for before/after-repair data.

**Dropped, do not build:** subscription and billing, nearby-workshop finder, mechanic search, parts prices, repair-cost estimates, iOS.

**Old documents still describe dropped features.** `PulseDrive_FYP_Report_Ch1-3_Final` (V1.0) has subscription, LightGBM, BLE and iOS, and uses E12/E13 for other epics. Never take requirements from it.

## Open questions for Saad

1. Does the approved proposal promise any alert in FYP-I?
2. What is the third test car? `ml/cars.json` has only Civic and Alto, plus Arslan's Yaris.
3. Is Arslan's permission in writing? His repo has no licence file.
4. Report V1.10 is not on this computer (only V1.8). Can he add it?
