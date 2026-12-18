# Step 4 phone test: engine-light check, then a first training run

Do Part A in each of the three cars. Step 3's test (recording and export) should already
work; if it does not, do that first.

PulseDrive only **reads** the engine light and trouble codes. It never clears them and
never sends anything that changes the car.

## 0. Install

1. Install `builds/PulseDrive-step4-release.apk` over Step 3. Do **not** uninstall first,
   so the trips you already recorded stay on the phone.
2. Open **Trips**. Your Step 3 trips must still be there. Their Context section shows
   **Engine check: Not checked**, because they were recorded before this check existed.
3. To confirm the new version: a trip recorded from now on exports with
   `# app_version: 0.4.0` near the top of its `_raw.csv`.

## Part A: Engine-light check (each car, 5 minutes)

### Test 1: Check at trip start

1. Connect the adapter. Start the engine. Wait until "Recording · 00:0x" appears.
2. Wait 10 seconds, then tap **Copy car report** on Live and paste it into a note.
   - Expected: a line **"Engine light: off · stored: none"**.
   - With the dashboard engine light on, the line shows **ON** and the codes, for
     example "stored: P0133".
3. Compare with the dashboard. The light on the dashboard and the app must agree.
   - Ignore the few seconds at key-on when every warning lamp lights as a bulb check.

### Test 2: The trip remembers it

1. Drive for at least 2 minutes, park, and wait for the trip to stop.
2. Open the trip. Context shows one of these:
   - **Engine light: off · No stored codes**: normal.
   - **Engine light: ON · P0xxx**: write the codes down. Do not clear them.
   - **Engine light: off · Codes not read**: the adapter answered the light question but
     not the codes question in time. Note the adapter name if you see this often.
   - **Not checked**: the adapter did not answer at all. Report it.

### Test 3: Export

1. Tap **Export CSV** and send the `_raw.csv` to yourself.
2. Open the file in Notepad. Near the top it must have these lines:

```
# mil_on: 0
# dtc_count: 0
# stored_codes: none
# pending_codes: none
# scan_utc: 2026-...
```

## Part B: First training run on a laptop

Do this when you have at least 2 days of trips from one car. 5 or more days is better.

1. Set up Python once, as in `ml/README.md` section 1.
2. Copy that car's `_raw.csv` files into `data\<car>\`, for example `data\Civic\`.
3. From the `ml` folder, run these three commands:

```
python -m pulsedrive_ml check --data ..\data\Civic --car Civic
python -m pulsedrive_ml weather --data ..\data\Civic --car Civic
python -m pulsedrive_ml train --data ..\data\Civic --car Civic
```

4. Open `ml\output\Civic\report.md`. VS Code shows it with the figures (Ctrl+Shift+V).
5. Do **not** run `accept` yet. Send the report first.

For Arslan's Yaris files: put them in `data\Yaris\` as he gave them, and add
`--allow-unchecked` to `check` and `train`. His files have no engine-light scan.

## What to send back

- From Part A, for each car:
  - the pasted car report;
  - a screenshot of one trip's Context section;
  - the `_raw.csv` of that trip.
- Any disagreement between the dashboard light and the app.
- From Part B:
  - the output of `check`;
  - the whole `ml\output\<car>` folder, zipped. Leave out `windows.csv.gz` if it is too
    big for WhatsApp.

## Known limits of Step 4

- The engine light is checked **once, at trip start**. If it comes on mid-trip, tag the
  trip **Known fault** in the app so training leaves it out.
- Training runs on a laptop or Colab, not on the phone. Scoring in the app comes in
  Step 5.
- **Nothing is uploaded.** Cloud sync is postponed (scope decision, 11 Dec 2026).
