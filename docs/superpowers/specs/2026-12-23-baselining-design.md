# Baselining on the phone

Date: 23 Dec 2026. Stories: E4-US1, US2, US4, US6 and E3-US1. Scope set by Saad on 23 Dec 2026:
baselining is FYP-I, anomaly detection is FYP-II. The detection design and engine are on branch
`claude/fault-checks`.

Tested on generated drives only. **Nothing here has been checked on a real car.**

## Goal

Learn what is normal for one car in each driving condition, show the owner how far learning has
come and what was learnt. Never judge a drive, and never let "learnt" read as "healthy".

## Where it learns

| Way | For | Against |
|---|---|---|
| Import model files made on a laptop | One implementation | A CSV export and a Python run for every car |
| Train on a server | Same code as the laptop | Hosting, internet, all raw drives uploaded |
| **On the phone (chosen, agreed by Saad)** | Offline, any car | Two implementations must agree |

`ml/tests/fixtures/baseline_cases.json` holds both to the same windows, models, predictions and
model choice within 1e-6. Random Forest stays a laptop comparison.

## How it works

```
trip closes -> 5 s windows (cached) -> outside temperature -> all drives of the car, in order:
  may it teach? -> collect until ready -> learn version 1 -> widen with new conditions
```

- **The result depends only on the drives, their tags and the repair dates.** A drive that is
  tagged as faulty, deleted, or given its temperature late only needs another run.
- **Which drives teach:** engine light read and off, no stored or pending codes, not tagged as
  a test or known fault, five minutes of running, 80% usable windows.
- **Ready when:** three days, 60 usable minutes, three minutes each of idle, town and highway.
- **Model:** ridge and condition median are compared on left-out days; the better one is kept.
- **New conditions** (summer, first AC use) make a new version after 30 windows on two days.
  Known conditions are never taught again, so slow drift is not learnt as normal.
- **Repair:** one family learns again from that moment, and it can be undone.

| Learnt | Unit | By |
|---|---|---|
| Coolant after 10 min | °C | driving, AC, outside heat |
| Voltage, engine running | V | driving, AC, outside heat |
| Short plus long fuel trim, closed loop | % | driving |
| Warm idle speed | rpm | AC, outside heat |
| Warm-up 50 to 75 °C, battery before start, fuel use | min, V, L/100 km | one value per drive, first ten healthy drives |

**The range shown** holds nine of ten learnt readings in the picked condition, from windows
within 2.5 °C of the picked heat, each moved by what the model says that difference does. Under
30 windows the app says "Not learnt yet".

## Outside temperature

The car's own sensor (PID 46), else Open-Meteo for the rough place (0.1 degree, about 11 km) and
date after the owner agrees, else missing. Without it, coolant, voltage and idle wait.

## Known limits

- A fault that sets no code during the first days is learnt as normal. The same holds for a
  fault that shows only in a condition learnt later. No method that learns from the car itself
  avoids that; before/after-repair data from the workshop is the only check.
- Drives where nobody tapped AC teach "AC not noted", which answers nothing about AC on or off.
- The battery before the first start needs an adapter that is awake. The Vgate sleeps after
  about 30 minutes, so this value may rarely be learnt.
- The readiness numbers are the report's. Whether three days are enough is unknown.

## Demo car

A car marked as a demo holds generated drives, marked as tests, and learns only from them. Real
adapters refuse to record under it. Every screen of it says so.
