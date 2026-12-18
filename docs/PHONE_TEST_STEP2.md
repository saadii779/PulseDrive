# Step 2 phone test: adapter connection and live data

Do this once on each of the three test cars. It also answers the FYP-I task
"confirm the protocol on all three cars".

## Install

- Quick way (no computer setup needed): copy `builds/PulseDrive-step2-release.apk`
  to the phone (USB or WhatsApp to yourself), open it, and allow "Install unknown apps"
  for that one time.
- Developer way (after Flutter and Android Studio are installed):
  `cd PulseDrive\app` then `flutter run`.

## Test

1. Plug the adapter into the car's OBD port (under the steering wheel) and turn the
   ignition ON (engine running is best).
2. Phone Settings > Bluetooth: pair the adapter once (name like "OBDII", PIN 1234 or 0000).
   If it never appears in this list, it is a BLE adapter, not Bluetooth Classic; tell Claude.
3. Open PulseDrive > Connect adapter > allow "Nearby devices" > choose the adapter.
4. Wait up to 15 seconds. The Live tab should show the protocol and live tiles
   (RPM, speed, coolant, fuel trims, battery voltage).
5. Tap **Copy car report** and paste it in the team chat with the car's name, model
   and year. Do this for all three cars.

## What to check

| Check | Expected |
|---|---|
| RPM at idle | about 650–900 rpm, and it rises when you press the pedal |
| Coolant after a few minutes | rises towards 85–95 °C |
| Battery voltage | about 12.4–12.8 V with the engine off, 13.8–14.7 V with it running |
| Fuel system | "Closed loop" once the engine is warm |
| Tiles say "Stale" | should not happen while connected; note it if it does |

## Send back

- The car report from each car.
- Any error message exactly as shown, with the phone model and Android version.
- Note: if you switch to another app or lock the screen, the app disconnects.
  This is expected in Step 2; background recording comes in Step 3.
