# PulseDrive development plan

Each step ends with something that runs on the phone and is checked before the next
step starts. Epic numbers refer to report V1.10.

| Step | What | Epics | Status |
|---|---|---|---|
| 1 | Project skeleton: folders, theme, five tabs, About screen with credit | – | Done (10 Dec 2026) |
| 2 | Bluetooth Classic connection, ELM327 start-up, supported-PID discovery (01–60), protocol, live data screen, battery voltage (ATRV), car report | E1 | Done (10 Dec 2026), needs phone test |
| 3 | Trip recording to SQLite (foreground service so the screen can lock), AC toggle, trip list, CSV export. **Start recording all three cars.** | E1, E3, E6 | Done (10 Dec 2026), needs phone test (docs/PHONE_TEST_STEP3.md) |
| 4 | Engine-light check at trip start (0101/03/07, read-only). Python training pipeline (`ml/`): PulseDrive and AutoPulseAI loaders, Open-Meteo ambient, 5-second windows, driving state, healthy-trip gate, E12–E15 and MAF baselines (ridge / condition median / Random Forest, leave-one-day-out), abstention, 3-window events, CUSUM, synthetic faults, report, command line, Colab notebook | E2 (part), E3, E4, E5 | Done (11 Dec 2026), needs phone test (docs/PHONE_TEST_STEP4.md) |
| 5a | Readings check and graphs: per-signal valid %, interval, longest gap and sensor-error marks (rules shared with training in `ml/reading_rules.json`); stacked graphs with zoom, gap bands, AC lines; the training pipeline leaves sensor errors out of windows | E3, E6 | Done (11 Dec 2026), needs phone test (docs/PHONE_TEST_STEP5A.md) |
| 5b | Live driving state on the Live screen, using training's 5-second windows and Arslan's rules; state changes saved per trip; passenger Correct/Wrong checks; trip summary and graphs band; laptop re-checks phone vs training and sums the checks (report section 8) | E3 | Done (17 Dec 2026), needs phone test (docs/PHONE_TEST_STEP5B.md) |
| 5c | Baselining on the phone: learn each car's normal and show it, with progress and the contamination guard | E4 (US1, US2, US4, US6) | Code done (23 Dec 2026), needs car test |
| 6 | Full trouble codes, freeze frame, readiness monitors (read-only, clearing blocked) | E2 | |
| 5d | Login and cloud backup (brought back by Saad on 11 Dec 2026, after 5a–5c) | E10 | |
| Later | Workshop portal | E11 | Postponed (scope decision, 11 Dec 2026) |
| FYP-II | Anomaly detection, explained alerts, AI assistant, evaluation on real faults | E4 (US3, US5, US7), E5, E8, E12–E15 | FYP-II |

## Rules we follow

- Record real drives as early as possible: the baseline needs several weeks of data,
  and the hottest conditions only come in May–June.
- The app is strictly read-only: no command that changes the ECU, no code clearing.
- Never commit raw recordings, `.env` files, keys or the Supabase service-role key.
- Keep the report and the code in step: when a decision changes the design, note
  which report section must change.

## Open decisions and report changes to make

- E1: two connection levels (adapter connected / ECU awake), auto-reconnect for 3 min,
  auto-start of trips (RPM > 400 for 3 readings) and auto-stop (20 s engine off).
- E3: one coarse location per trip is stored for the weather backfill in Step 6.
- E6: CSV export format (docs/CSV_FORMAT.md): raw long format plus a 1-second grid.
- E13: resting voltage is read with ATRV while the ignition is off, before the engine
  runs in that connection.
- Step 3 design: docs/superpowers/specs/2026-12-10-step3-trip-recording-design.md.
- Scope (11 Dec 2026): FYP-I builds the data-collection app and model training only.
  Cloud sync and login, and the workshop portal, are postponed. The AI assistant moves
  to FYP-II. Report Ch. 1 (scope) and Ch. 3 (E10, E11, workshop) must change.
- Scope (23 Dec 2026, Saad): baselining is FYP-I, anomaly detection and alerts are FYP-II.
  Report Ch. 1 and Ch. 3 (E4, E5, E12–E15) must say so.
- E4 (changed 23 Dec 2026): each car's normal is learnt on the phone. Python on a laptop is
  the reference and the Random Forest comparison. The report must change. Selection
  is leave-one-day-out from 3 days (last day for 2 days); below that, no model is made.
- E5: a window is not judged ("unsure") when its condition cell (driving state, AC,
  5 °C band) has fewer than 30 training windows, or the outside temperature is more
  than 5 °C outside the trained range.
- E12: cooling is judged only after 10 minutes of running. The end of the warm-up is
  left out, so a stuck-open thermostat still shows.
- E2: the engine light and stored/pending codes are read once at trip start. Trips with
  the light on or stored codes are kept out of training.
- Step 4 design: docs/superpowers/specs/2026-12-11-step4-training-pipeline-design.md.
- Scope update (11 Dec 2026, later): Saad asked for the app to match Arslan's real features:
  graphs (5a), live driving state (5b), fault check + alerts (5c), login + cloud backup (5d),
  in that order. Arslan's AI and mechanic screens are mock data and are not copied.
- Sensor-error rules (5a): one table in `ml/reading_rules.json`, mirrored in the app. A reading
  no working sensor gives is shown as suspicious and left out of training; fuel trims and MAP
  have no rule, since extreme values there are real fault evidence.
- Step 5a design: docs/superpowers/specs/2026-12-11-step5a-readings-check-design.md.
- Driving state (5b): the app keeps 5-second windows anchored at the trip's first reading, the same as training, so the laptop can check the phone window by window. Saved as `state` events on change and `label` events (`shown=…;actual=…`) from the passenger.
- Step 5b design: docs/superpowers/specs/2026-12-17-step5b-driving-state-design.md.

- Login (postponed): Firebase Authentication + Supabase data (report says Supabase Auth).
- Idle (E15): add throttle position at idle (PIDs 11/45/4C) where the car reports it.
- Fuel (E14): check whether each test car reports MAF (PID 10).
