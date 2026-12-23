# PulseDrive

Context-aware car health monitoring: a Flutter Android app reads a car's OBD-II data
through a low-cost ELM327 Bluetooth Classic adapter, learns each car's own normal
behaviour under its driving conditions (outside heat, AC, traffic), and warns the
owner early about four fault families: cooling, charging and battery, fuel mixture
and idle stability.

Final Year Project, Department of Software Engineering, Capital University of
Science and Technology (CUST), Islamabad.
Team: Saad Afraz (BSE233146), Rubab Zulfiqar (BSE233167), Sehar Mujtaba (BSE233143).
Supervisor: Mr. Zaheer Ahmed. Deadline: 15 June 2027.

## Folder structure

| Folder | What it holds | Main owner |
|---|---|---|
| `app/` | Flutter Android app (owner app and, later, the workshop portal) | Rubab (UI), Saad (OBD, sync) |
| `backend/` | Supabase: database schema (SQL migrations), row-level security, storage | Saad |
| `ml/` | Python: recording loader, 5-second windows, baselines, CUSUM, replay simulator, evaluation | Sehar |
| `docs/` | Development plan, decisions, phone-test notes | everyone |
| `data/` | Raw recordings (CSV). Never committed to Git | everyone |

## Setup (Windows)

1. Flutter: run `flutter --version`. The project was generated and tested with
   **Flutter 3.47.1 / Dart 3.13.1**. A nearby stable version usually works; if
   `flutter pub get` complains about the Dart SDK, switch to 3.47.1.
2. An **Android phone** with Developer options and USB debugging on. Bluetooth
   Classic does not work in the emulator, so the phone is required from Step 2.
3. Run the app (phone test: `docs/PHONE_TEST_CONNECTION.md`; CSV format:
   `docs/CSV_FORMAT.md`):

```powershell
cd PulseDrive\app
flutter pub get
flutter analyze
flutter test
flutter run --dart-define-from-file=supabase.json
```

## Technology (from the report, Chapter 1)

| Part | Choice |
|---|---|
| App | Flutter (Dart), Android only |
| Adapter link | ELM327 over Bluetooth Classic (SPP / RFCOMM) |
| Phone storage | SQLite via `sqflite` (encrypted with SQLCipher later) |
| Background recording | Own Android foreground service (`RecordingService.kt`) with a wake lock |
| Sharing recordings | CSV files through the Android share sheet (`share_plus`) |
| Location | One coarse fix per trip (`geolocator`), for the weather lookup |
| Login | Supabase Auth (email and password), see `app/README.md` |
| Cloud data | Supabase (PostgreSQL, row-level security, storage), postponed |
| Learning a car's normal | On the phone, in Dart; Python (`ml/`, pandas, scikit-learn) on a laptop is the reference and the model comparison |
| Weather | Open-Meteo |

Note: the app is being rebuilt from an empty project since 22 Dec 2026. This table
is the target; `docs/APP_STATUS.md` says what is built. The previous app is in Git
history at commit `f228558`.

## Acknowledgement

The OBD-II Bluetooth layer (ELM327 client, PID discovery, recording and sync) and the
per-vehicle baseline pipeline (5-second windows, three-window persistence, candidate
models selected on a held-out day, frozen baseline, abstention, scan-qualified
training) are adapted, with permission, from the **AutoPulseAI** project
(<https://github.com/Arslan30000/autoPulse-mobile>, FAST-NUCES, project F26-046).
The report cites it as references [9] and [10].

PulseDrive's own additions are the ambient-temperature and AC context, battery
voltage (ATRV), CUSUM across trips and the four named fault families (E12–E15).
Every ported file keeps a header comment naming its AutoPulseAI source, and
`docs/REUSE_FROM_AUTOPULSEAI.md` lists them.
