# Baselining, fault checks and alerts on the phone

**Status, 23 Dec 2026: FYP-II.** Saad moved anomaly detection to FYP-II. The FYP-I app has the
baselining only (branch `claude/baselining`). This branch keeps the detection engine, its tests
and the start of alert storage. No screen uses them yet.

Date: 23 Dec 2026. Epics: E4, E5 (US1, US2, US5, US6), E3-US1, E12 to E15.
Built and tested against generated drives only. **Nothing here has been checked on a real car.**

## Why

A car's own normal, learnt from its healthy drives, is the core of the project. Until
now it existed only in the laptop pipeline, so the app could never warn anyone.

## Decision that changes: the phone learns

Until 23 Dec 2026 the rule was "train on a laptop, the phone only evaluates". Saad asked
for baselining in the app. Three ways were considered:

| Way | For | Against |
|---|---|---|
| Import model files made on a laptop | Python stays the only trainer | Every car needs a CSV export and a Python run; no owner would do it |
| Train on a server | Same code as the laptop | Needs hosting, internet, and all raw drives uploaded |
| **Learn on the phone (chosen)** | Works offline, for any car | Two implementations must agree |

The two models that are cheap to fit (ridge and condition median) run on the phone.
Random Forest stays a laptop comparison. A shared fixture
(`ml/tests/fixtures/baseline_cases.json`) holds the app to the Python result within 1e-6
for windows, fitted models, predictions and the chosen model.
**The report must change where it says training runs only on a laptop.**

## How it works

```
trip closes -> 5 s windows (cached) -> outside temperature
  -> replay of all the car's drives in time order, per check:
       gate -> learn until ready -> freeze version 1 -> score later drives
       -> per-drive mean difference per condition group -> CUSUM -> alert
```

**Replay.** The result is a pure function of the windows, the tags and the owner's
settings. Nothing about learning is stored as hidden state, so a drive that is later
tagged as faulty, deleted, or given its outside temperature late simply changes the next
replay. Models and alerts are saved for display and history.

**Which drives teach (E4-US4).** Engine light read and off, no stored or pending codes,
tag normal or after repair, at least 80% usable windows. Readings no sensor can give are
dropped first. Readiness monitors are not read yet, so they are not part of the gate.

**When learning ends (E4-US1).** Three days, 60 usable minutes, three minutes each of
idle, city and highway, and at least one condition group that could be calibrated.

**Calibration (E4-US3).** Each baseline day is left out in turn and predicted from the
others. The spread of those per-drive differences sets the group's tolerance, widened for
few drives and never below a floor. A group whose tolerance is wider than the smallest
fault worth finding is not scored.

**Alert.** CUSUM (slack 0.5, limit 5) on each group's per-drive difference in tolerance
units. One drive counts at most 3 units, and the middle of the last three drives must be
off by at least half the smallest fault, so one drive can never raise an alert: it takes at
least two. Sensitivity changes only the CUSUM limit. An alert closes after three drives in
a row close to normal.

**New conditions.** Summer or AC use is outside a winter baseline, so those windows are
"not judged". Once a new condition has enough windows on clean drives while that check is
quiet, a new baseline version adds it. Known conditions are never re-taught, so slow drift
cannot creep into normal. A fault that exists only in the new condition would be learnt;
no baseline method avoids that.

**Outside temperature (E3-US1).** The car's own sensor (PID 46), otherwise Open-Meteo for
the drive's rough location (rounded to 0.1 degree, about 11 km) after the owner agrees,
otherwise missing. The laptop's "assumed" temperature is never used on the phone. Checks
that need the temperature say so instead of judging.

## Checks

| Check | Compared | Groups | Smallest fault | Patterns named |
|---|---|---|---|---|
| Coolant (E12) | °C after 10 min | under 20, 20 to 60, over 60 km/h | 5 °C | fan, hot at all speeds, thermostat |
| Warm-up (E12) | minutes from 50 to 75 °C | one | 50% | thermostat |
| Charging (E13) | V | AC on, AC not on | 0.3 V | alternator under load, weak charging |
| Resting voltage (E13) | V, first of the day, 4 h parked | one | 0.3 V | weak battery |
| Fuel trim (E14) | % in closed loop | by speed as above | 5% | vacuum leak, lean, rich |
| Fuel use (E14) | L/100 km, drives of 5 km or more | one | 15% | using more fuel |
| Idle (E15) | rpm, warm | one | 80 rpm | throttle body |

The smallest faults, floors and limits are engineering guesses. They need real healthy
drives and before/after-repair data before anyone quotes a detection rate.

## Alerts (E5)

Family, pattern, evidence (drive by drive), next step, low/medium/high, English and Urdu,
history, snooze, mute, sensitivity, and "repaired, learn again" per family. A phone
notification is shown when a new alert appears after a drive.

**Not built:** WhatsApp/SMS (E5-US3) needs a paid gateway and a server. The offline queue
(E5-US4) exists only to serve it; alerts are made on the phone, so none is lost offline.

## Demo car

The rule that pretend drives never teach a real car stays. A car marked as a demo holds
generated drives and learns only from them, so the feature can be shown without a car.
Every screen of that car says so. Its results are a software check, not accuracy.
