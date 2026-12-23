# What the app reuses from AutoPulseAI

Source: <https://github.com/Arslan30000/autoPulse-mobile>, branch `UI-changes`, version
1.1.10, read on 22 Dec 2026. Its commits are by Muhammad Arslan, Abdul Mateen and
Masab Tahir. Update this list in the same commit as any new reuse. It covers the new
`app/` only; the root `README.md` covers `ml/`.

## Adapted files

| PulseDrive file (`app/lib/`) | AutoPulseAI file (`lib/`) | What we changed |
|---|---|---|
| `core/theme/app_colors.dart` | `core/theme/app_colors.dart` | Smaller palette |
| `core/theme/app_theme.dart` | `core/theme/app_theme.dart` | Own text sizes and component styles |
| `core/widgets/gauge.dart` | `core/widgets/telemetry_gauge.dart` | Shows the car's normal band; shows dashes when there is no reading |
| `features/auth/auth_widgets.dart` | `screens/auth/login_screen.dart` | Layout and field style only; own brand mark |
| `features/auth/login_screen.dart` | `screens/auth/login_screen.dart` | The Login/Register switch only |

These came back from our own v0.6.0 (`f228558`), where they were first adapted from
AutoPulseAI:

| PulseDrive file | AutoPulseAI part | What we changed |
|---|---|---|
| `app/lib/models/obd.dart` | `lib/models/obd.dart` | More signals, polling tiers, connection states |
| `services/obd/bluetooth_transport.dart`, Kotlin `ElmBluetoothBridge.kt`, `MainActivity.kt` | Bluetooth Classic bridge | Runs without a screen, so recording survives closing the app |
| `services/obd/elm327_client.dart`, `obd_parser.dart`, `obd_controller.dart` | OBD client, parser, controller | Read-only command list, reconnect, ignition-off state |
| `services/driving/driving_state.dart` | Driving-context rules | Judges 5-second windows, as our training does |
| `services/storage/pulse_database.dart`, `trip_repository.dart` | Local database layout | Own tables, upgrades, crash recovery, accounts |

Each file's header says exactly what was taken.

The Inter font files in `app/assets/fonts/` were copied from the same repository. Inter
is a public font under the SIL Open Font License (`OFL.txt`).

## Followed, not copied

The general flow: bottom tabs, and gauges on the Live screen. The colours, the health ring and the motion are ours (22 Dec 2026).

## New in PulseDrive

- Login logic: `services/auth/`, `auth_gate.dart`, the code and reset screens, and the
  tests. AutoPulseAI uses Firebase with Supabase; ours uses Supabase Auth alone.
- Outside temperature, driving state and AC as context, with AC unknown until tapped.
- Health screens for the four fault families, the health ring, the normal-range bar, the
  trip-by-trip drift chart and the trip graphs.
- Trip recorder, 5-second windows, readings check, CSV export, VIN check, the foreground
  recording service, the app-owned engine (`PulseEngine.kt`) and the simulated car.
- Alerts in Urdu.

## From elsewhere

- Car photo `app/assets/car/civic.webp`: "Honda CIVIC SEDAN (FC1)" by
  Tokumeigakarinoaoshima, Wikimedia Commons, CC BY-SA 4.0, background removed.
  Details in `app/assets/car/CREDIT.txt`; credited in About.
