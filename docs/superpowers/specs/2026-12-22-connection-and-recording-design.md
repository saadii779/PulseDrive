# Connection and recording in the rebuilt app

22 Dec 2026. Epics E1, E2 (reading only), E3, E6. Code done, run once in the
emulator with the simulated car, **not on a phone or a car**.

## What changed from v0.6.0

The service layer (`services/obd`, `recording`, `driving`, `quality`, `storage`,
`export`, `session`) is our own tested code from `f228558`. The screens are new. New in
this step:

| Decision | Why |
|---|---|
| The Flutter engine belongs to the app process (`PulseEngine.kt`), not to the screen | Before, swiping the app away destroyed the engine and ended the recording. The foreground service now keeps both alive |
| A simulated car sits below the ELM327 client | Everything above it is the real code, so the app can be tried with no adapter. Its trips are tagged `test`, and the tag cannot be changed |
| Each car has an owner (database version 3) | Two accounts on one phone must not see each other's trips. The first account to log in claims cars saved before accounts existed |
| Slow signals are read every 4 s, not 10 s | E1-US3 asks for at least every 5 s |
| Sample screens show until a car is added, then only real data | Sample and real numbers must never mix. Profile can switch the sample back on for a demo |
| Driving-state windows count from whole milliseconds | Trips are saved in milliseconds; finer times could put a reading in another window than training does |

## Risks to check on a phone first

1. Some phones (Xiaomi, Oppo, Vivo, Infinix) stop foreground services anyway.
2. Swiping away and opening again must show the running trip, not a new start.
3. The adapter must be Bluetooth **Classic**. A BLE-only one will not appear.

## Not in this step

Fault checks, alerts, code meanings, cloud backup, and the passenger's
Correct/Wrong check of the driving state (the recorder supports it; no screen has it).
