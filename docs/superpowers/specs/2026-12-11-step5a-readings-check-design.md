# Step 5a: readings check and graphs (design)

Date: 11 Dec 2026. Approved by Saad in chat: "sb tk ha shuro kro".

## Intent

Saad wants per-signal graphs in a trip, as in Arslan's AutoPulseAI. The graphs are
for one thing: **checking that the readings are right**. He put it this way: "readings
ma compromise ni chiya, asa base line galat bnay gi". The baseline models learn
"normal" from recorded trips, so a sensor error that slips into training teaches the
model a wrong normal.

## Goals

- For every trip and every signal, the app shows whether the readings look right:
  - count, valid %, "no data" and invalid counts;
  - median interval between readings and the longest gap;
  - how many readings look like sensor errors.
- One verdict for the whole trip: "Readings look fine" or "N signals need a look".
- A graph per signal over the trip, drawn so that nothing is hidden:
  - lines break where readings stopped;
  - the highest and lowest reading of every stretch stays visible;
  - zooming in shows every single reading;
  - "no data" and invalid readings are marked, and suspicious readings have their
    own mark;
  - AC on/off and Bluetooth gaps are marked on the time axis.
- Up to 3 signals can be shown stacked on one shared time axis (for example RPM over
  coolant).
- The same sensor-error rules keep those readings out of the training windows in the
  Python pipeline. The report says how many were dropped. (This is my call: it is the
  direct remedy for the "baseline galat" worry. Without it, the graphs would only
  show the problem.)

## Non-goals

- Editing or deleting readings. Stored readings never change; the check only marks
  them.
- Judging whether the car is healthy. That is Step 5c (fault check and alerts).
- Live graphs on the Live screen.

## Anti-goals

- A graph that looks smooth because it joined across missing data or averaged away
  a spike. That defeats the purpose.
- Flagging real car behaviour as "suspicious". For example, a fuel trim of +30% on a
  leaking engine is real, and hiding it from scoring would hide a fault. Rules mark
  only values a working sensor cannot produce.

## Sensor-error rules (one table, shared)

The rules are stored once in `ml/reading_rules.json`. The app keeps the same table
as Dart constants, and a test fails if the two differ.

| Signal | Marked when |
|---|---|
| coolant, intake, ambient | exactly −40 or 215 °C (the raw 0x00/0xFF an open or shorted sensor reports); or below −40 or above 150 °C |
| rpm | above 10 000; or an isolated spike: a jump of more than 10 000 rpm/s up and back again (a real throttle blip falls back more slowly) |
| speed | above 250 km/h; or an isolated spike above 40 km/h per second |
| batteryVoltage, moduleVoltage | below 6 V or above 18 V (a measurement error, not a weak battery) |
| maf | below 0 or above 300 g/s |
| load, throttle, relative/commanded throttle, fuelLevel | below 0 or above 100 % |
| fuelSystem | any value other than 0, 1, 2, 4, 8 or 16 |

- **Isolated spike:** the step from the previous valid reading and the step to the
  next valid one both exceed the limit, in opposite directions. A real hard
  acceleration does not come straight back.
- Fuel trims and MAP get no rule beyond what the parser already rejects. Out-of-range
  trims are real fault evidence.

## Gaps

- A signal's line breaks when:
  - the time to its next reading exceeds max(6 s, 3 × that signal's median interval).
    Slow-tier signals are read every 10 s, so a fixed 6 s rule would break every one
    of them;
  - a reading is not valid;
  - the recorder logged a Bluetooth gap.
- The longest gap is shown per signal.

## Approaches considered

1. **Custom painter (chosen, my call).**
   - Advantages: no new package; full control over breaks, extremes and marks. The
     drawing logic (segments, reduction, flags) is plain Dart with unit tests.
   - Cost: more code than a chart package.
2. **fl_chart (Arslan's choice).**
   - Advantages: less drawing code, built-in touch tooltips.
   - Costs: a new dependency on Flutter 3.47, and breaks and extremes still need the
     same reduction code. Pan and zoom are limited.
3. **Show the 1-second grid only.**
   - Cost: hides individual readings and gaps. This is the opposite of the goal.

## How it behaves

- **Trip detail:** the "Recorded data" card becomes **"Readings check"**:
  - one row per signal: count, valid %, and a ✓ or ⚠;
  - the verdict at the top;
  - a **Graphs** button.
- **Graphs screen:**
  - chips to pick up to 3 signals; the first signal with a ⚠ is picked by default;
  - stacked charts;
  - a shared two-handle range slider for zoom;
  - under each chart, its quality line.
- **Thinning:** the chart splits the visible time into about 300 buckets. Within each
  bucket and segment it keeps the first, the lowest, the highest and the last
  reading. When the visible window holds no more than 600 readings, every reading is
  drawn as a dot.
- **Loading:** the repository loads one signal at a time
  (`samplesOf(tripId, pid)`), ordered by time. This uses the existing
  (trip_id, received_at) index.

## Python side

- `pulsedrive_ml/plausibility.py` reads `ml/reading_rules.json` and marks the same
  readings.
- `build_windows` drops marked readings before averaging. This applies to training
  and scoring alike, because a sensor error is not car behaviour.
- A sensor stuck at −40 °C is itself a fault. The engine-light check (stored codes
  such as P0117) covers it.
- `check` and the report show the readings dropped, per signal.

## Left to the builder

Colours, exact text, chart height, and the rendering of overlapping marks.
