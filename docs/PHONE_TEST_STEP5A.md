# Step 5a phone test: readings check and graphs

The new screens only read what a trip already saved. No car is needed for tests 1–3:
an existing trip from Step 3 or 4 is enough.

## 0. Install

1. Install `builds/PulseDrive-step5a-release.apk` over the previous version. Trips
   and cars stay.
2. Record one new trip: a trip recorded from now on exports with
   `# app_version: 0.5.0`.

## 1. Readings check (each car)

1. Open **Trips**, then any trip.
2. The card **Readings check** shows:
   - at the top, **Readings look fine** or **N signals need a look**;
   - one line per signal, for example
     `1,184 readings · 97% valid · every 2 s · 3 no data`.
3. A **⚠** before a signal name means at least one of these:
   - a reading no working sensor gives (exactly −40 °C, a one-reading RPM jump);
   - fewer than 80% valid readings;
   - the signal went silent for more than a minute.

## 2. Graphs

1. Tap **Graphs**. The first signal with a ⚠ is already shown.
2. Tap other signal chips; up to 3 charts stack on one time line.
3. Drag the two ends of the slider to zoom. When few enough readings are in view,
   every reading is drawn as a dot.
4. Check the marks:

| Mark | Meaning |
|---|---|
| yellow dot | suspicious reading; a value far off the scale is pinned to the top or bottom edge |
| red tick under the axis | no data or invalid reply |
| grey band | Bluetooth gap |
| green vertical line | AC on |
| grey vertical line | AC off |
| break in the line | no reading for a while |

## 3. Compare with the car (once per car)

1. Open a trip you drove yourself.
2. In the graphs, check:
   - **Coolant:** it should rise smoothly and settle near 85–95 °C.
   - **RPM:** idle should sit flat near the car's idle speed.
   - **Battery voltage:** about 13.5–14.7 V with the engine running.
3. Anything that looks wrong goes to me with a screenshot. Examples: a flat line at
   −40 °C, a voltage of 0, or a signal full of red ticks.

## What to send back

- A screenshot of the Readings check card for one trip per car.
- A screenshot of any graph with yellow dots or many red ticks, plus that trip's
  `_raw.csv`.

## Notes

- **Nothing is changed or deleted.** Marked readings stay in the database and in
  the export. Training leaves them out, and the training report lists how many were
  dropped, per signal.
- **A long trip** (an hour or more) can take a few seconds to open, because the check
  reads every reading.
