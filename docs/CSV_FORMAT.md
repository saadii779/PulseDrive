# Trip CSV format (Step 3)

Each trip exports as two files. Both are named `<car>_<yyyy-MM-dd>_<HHmm>`, using the
phone's local time at the start of the trip.

Recordings are personal data. Keep them in the team's shared drive. Never commit them
to Git: `data/` and `*.csv` are ignored.

## 1. `<name>_raw.csv`: the file the ML side uses

**Metadata.** The file starts with lines of the form `# key: value`, in this order:

`car, make, model, year, transmission, engine_cc, vin, trip_id, started_utc, ended_utc,
tz_offset_min, end_reason, tag, mil_on, dtc_count, stored_codes, pending_codes,
scan_utc, note, adapter, adapter_identity, protocol, ecu, resting_voltage_v,
resting_voltage_utc, lat, lon, location_accuracy_m, distance_km, app_version`

The engine-light fields were added in Step 4. Older files do not have them.

Some of these fields have a fixed set of values:

- **`end_reason`** is one of:
  - `engine_off`;
  - `adapter_lost`: the adapter was unreachable for 3 minutes;
  - `user`: Stop was tapped, or the user disconnected;
  - `interrupted`: the app was killed, so the trip was closed at its last saved
    reading.
- **`tag`** is one of `normal`, `known_fault`, `after_repair` or `test`. Leave `test`
  trips out of training.
- **Engine-light check at the trip start (Step 4)**, read only:
  - **`mil_on`**: `1` (engine light on), `0` (off), or empty (not read);
  - **`dtc_count`**: the count the ECU reports;
  - **`stored_codes` and `pending_codes`**: codes separated by spaces, such as
    `P0133 P0171`; `none` when the car has none; empty when they could not be read;
  - **`scan_utc`**: when the check ran; empty means the trip was **not checked**.

  The training pipeline leaves out trips with the engine light on or with stored
  codes. It also leaves out trips that were not checked, unless `--allow-unchecked` is
  given.
- **`resting_voltage_v`** is the battery voltage read by the adapter (ATRV) with the
  ignition off, before the engine ran in that connection. It is filled in only on the
  first trip of a connection, and is empty when the ignition was already on at
  connect.

**Data table.** After the metadata comes the header row, then one row per reading or
event, in time order:

```
kind,time_utc,time_ms,requested_ms,latency_ms,name,pid,value,unit,quality,ecu_source
```

| Column | Meaning |
|---|---|
| `kind` | `sample` (a reading) or `event` |
| `time_utc`, `time_ms` | when the reply arrived (ISO 8601 UTC, and epoch milliseconds) |
| `requested_ms` | when the request was sent (samples only) |
| `latency_ms` | how long the adapter took to answer |
| `name` | for a sample: the parameter, such as `rpm`, `coolant`, `shortTrim` or `batteryVoltage`. For an event: `ac`, `gap_start`, `gap_end` or `note` |
| `pid` | the mode-01 PID in hex, or `ATRV` for the battery voltage |
| `value` | the decoded value; empty when there was no data |
| `unit` | the unit, in ASCII (`degC`, not `°C`) |
| `quality` | `valid`, `noData` or `invalid` |
| `ecu_source` | which ECU answered, such as `7E8`; `adapter` for ATRV |

**Events.**
- `ac` events carry `on` or `off`. Before the first one, the AC state is **unknown**.
  Do not guess it.
- `gap_start` and `gap_end` mark Bluetooth drops. Do not build windows across a gap.

Each reading is one PID read at one moment. Readings are **not** simultaneous
snapshots: the 5-second windows are built from readings taken one after another.

## 2. `<name>_1s.csv`: for looking at in Excel

- One row per second, from the first reading to the last.
- Columns: `time_utc,t_s,<one column per parameter>,ac`.
- Each cell holds the newest valid reading at that second. Once that reading is 5
  seconds old, the cell is left empty.
- The `ac` column is `unknown`, `on` or `off`.

The ML side should use the raw file. This grid is a convenience view.

## Reading the raw file in Python

```python
import pandas as pd

raw = pd.read_csv("Civic_2026-12-10_1330_raw.csv", comment="#")
samples = raw[raw.kind == "sample"]
wide = samples.pivot_table(index="time_ms", columns="name", values="value")
events = raw[raw.kind == "event"][["time_ms", "name", "value"]]

meta = {}
with open("Civic_2026-12-10_1330_raw.csv", encoding="utf-8") as f:
    for line in f:
        if not line.startswith("#"):
            break
        key, _, value = line[2:].partition(":")
        meta[key.strip()] = value.strip()
```
