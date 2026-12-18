# Step 5b: live driving state, recorded and checked (design)

Date: 17 Dec 2026. Asked for by Saad, in chat.

## Intent

Saad wants to know **whether the app recognises the car's driving state correctly**
("check krna ka app sai pechan b rahi ya ni"), using Arslan's methods.

The driving state matters because the baseline models group readings by it. Coolant
at idle and coolant on the highway are compared only with their own kind. A wrong
state therefore puts readings into the wrong group and teaches a wrong "normal".

Saad agreed to two parts: record the state of every trip, and let a passenger mark
whether the shown state is right ("hn done training ka lia tk ha"). He chose
approach A: compute the state the same way training does.

## Goals

- **Live screen:** while connected, show the current driving state, how old it is,
  and the numbers behind it (speed, acceleration, load, throttle).
- **Same as training:** the state is computed from the same 5-second window means,
  with the same rules, as `ml/pulsedrive_ml/context.py`. A shared test fixture proves
  that Dart and Python give the same state for the same windows.
- **Record:** during a trip, every change of state is saved as a trip event (`state`)
  and exported in the raw CSV.
- **Passenger check:** while recording, the passenger can tap **Correct** or
  **Wrong**. Wrong asks for the actual state from a short list. Each tap is saved as
  a `label` event with the shown state and the actual one.
- **Trip detail:**
  - the time spent in each state;
  - "N checked, M correct (x%)";
  - a state band under the graphs.
- **Training report:** a "Driving-state check" section shows:
  - agreement with the passenger labels, with the main confusions (shown → actual);
  - parity between the states the app recorded and the states training recomputes.
    This should be about 100%; a difference means a bug.

## Non-goals

- New rules or a learned classifier. The rules stay Arslan's, unchanged.
- Alerts or notices when the state changes (Arslan's app has them; not needed to check
  recognition).
- Labels from the driver while driving. The buttons are for a passenger.

## Anti-goals

- A live label that disagrees with what training uses (approach B's weakness).
- Anything that asks the driver to look at or touch the phone while driving. The
  card says the buttons are for the passenger.

## Approaches

- **A. Training's 5-second window means (chosen by Saad).** The live state equals
  the training state, so a passenger's "Wrong" measures training's error. The label
  updates every 5 s, so it can be up to about 5 s late.
- **B. Arslan's per-reading evaluation, with a 2–5 s dwell.** Quicker on screen, but
  it is a different computation from training, which defeats the check.
- **C. Both.** Two labels; it is unclear which one counts.

## How it works

### Windows (same as `windows.py`)

- Bins are 5 s wide, counted from an anchor:
  - while recording, the anchor is the trip's first sample time (pre-roll included);
  - while connected but not recording, it is the first sample after connecting.
    Those states are not recorded.
- Each signal's value is the mean of its valid readings in the bin. Readings that
  break the 5a sensor-error rules are left out.
- A bin is closed when the first reading of a later bin arrives.
- A bin that overlaps a Bluetooth gap is dropped, as in training.

### State (same as `context.py`)

- **Inputs:** speed, rpm, load and throttle means, plus the previous state. A missing
  load or throttle counts as 0. A missing speed or rpm gives "insufficient".
- **Acceleration:** (speed − previous bin's speed) / 3.6 / 5. It is used only when
  the previous bin is exactly the one before; otherwise it is 0.
- **Hysteresis:** thresholds depend on the previous state (Arslan's rules). The
  previous state resets to "reading" at each trip start.

### Arslan's freshness trick

- **Reading:** until the first bin closes, the card shows "Reading…".
- **No data:** if no reading arrives for 10 s, the card shows "No data" instead of
  an old state.

### Storage

- Two new trip event types, `state` and `label`, stored in the existing events table
  (no migration). The CSV export already writes every event.
- **`state` event:**
  - time = the bin start;
  - value = the state name (`idling`, `cityCruising` and so on);
  - saved only when the state changes.
- **`label` event:**
  - time = the moment of the tap;
  - value = `shown=<state>;actual=<state>`;
  - for Correct, actual equals shown.

### Live screen card

- Shown while connected.
- The Correct and Wrong buttons appear only while recording, under the line
  "For the passenger".
- Wrong opens a sheet with these choices: Idling, City, Highway, Accelerating,
  Braking, Hard acceleration, Heavy load.

### Python

- `state_check.py` reads the `state` and `label` events.
- **Parity:** for each recorded state event, find the recomputed window at the same
  start and compare the two states.
- **Labels:** for each label, compare actual with shown, and with the recomputed
  window containing the tap.
- `check` prints both percentages. The report adds the "Driving-state check" section.

## Decisions I made (correct me)

- **Both Correct and Wrong buttons.** With Wrong only, there is no way to say what
  share was right.
- The state band in the graphs.
- The English labels:

| State | Label |
|---|---|
| idling | Idling |
| cityCruising | City |
| highwayCruising | Highway |
| accelerating | Accelerating |
| aggressiveAcceleration | Hard acceleration |
| decelerating | Braking |
| heavyLoad | Heavy load |
| engineOff | Engine off |
| insufficient | Not enough data |

## Left to the builder

Card layout, colours of the state band, and the exact place of the trip-detail
section.
