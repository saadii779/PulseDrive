# Step 3 phone test: trip recording

Do this in each of the three cars. Step 2's test (connect and live data) should
already work. If it does not, do that first.

## 0. Install

1. Copy `builds/PulseDrive-step3-release.apk` to the phone (WhatsApp or USB) and
   install it. Android may ask once to allow installs from that app.
2. Open PulseDrive and tap **Add car**:
   - fill in the name, make, model and year;
   - choose **Manual or Automatic**, which matters for the idle module;
   - tap **Save car**.
3. The **Background recording** screen opens. Allow all three items:
   - Notifications;
   - Background battery use;
   - Location for weather.
4. On Xiaomi, Oppo, Vivo, Infinix or Tecno phones, also go to Settings → Apps →
   PulseDrive → Battery → **No restrictions**, and allow **Autostart**.

## Test 1: Ignition off, resting voltage (2 minutes)

1. The car should have been parked for at least 1 hour. Plug in the adapter. Keep the
   **ignition off**.
2. Tap **Connect adapter** and choose the adapter.
3. Expected:
   - Live shows **"Adapter connected · ignition off"** with the battery voltage;
   - after a few seconds it adds **"Resting voltage saved"**.
4. Write down the voltage shown.

## Test 2: A normal drive with the screen locked (10+ minutes)

1. Still connected, start the engine.
   - Within about 3 seconds the **AC ON / AC OFF** panel and "Recording · 00:0x"
     appear.
   - If the adapter resets while cranking, Live shows "Adapter lost ·
     reconnecting…". It should come back within a few seconds.
2. **Before moving**, tap **AC ON** or **AC OFF** to match the car.
3. Lock the screen and drive at least 10 minutes. If you change the AC during the
   drive, a passenger taps the toggle. Do not touch the phone while driving.
4. The notification should say "Recording trip · N min", with the minutes going up.
5. Park and switch the engine off. After about 20 seconds the trip stops by itself.
   About 2 minutes later the app disconnects and the notification disappears.
6. Open **Trips**, then open the trip. Check:
   - the duration and distance look right;
   - Gaps is **None** (or very short, if it reconnected while cranking);
   - resting voltage is shown (from Test 1);
   - Recorded data lists RPM, speed and coolant, each with a rate.

## Test 3: A quick stop at a shop

1. During a drive, switch the engine off and start it again **within 2 minutes**.
2. Expected:
   - Trips shows **two trips**;
   - the second trip has **no** resting voltage;
   - the second trip's AC starts as **"not set"**.

## Test 4: Export

1. In the trip detail, tap **Export CSV** and send it to yourself on WhatsApp.
2. Open the `_1s.csv` file in Excel. It should have one row per second and columns
   such as rpm, speed, coolant and ac.
3. Keep the `_raw.csv` file for the ML side (see `docs/CSV_FORMAT.md`).

## What to send back

- The two CSV files from Test 2, for each car.
- The phone model and its Android version.
- The resting voltage from Test 1.
- Anything that looked wrong, for example:
  - gaps in a trip;
  - a trip that did not start or stop;
  - the notification disappearing;
  - a message on the Recording panel.

## Known limits of Step 3

- **Swiping PulseDrive away** from recent apps stops recording. The next time the app
  opens, that trip is closed and marked "Interrupted".
- **The app must be opened in the car** (option B). It then connects to the saved
  adapter by itself.
- **Nothing is uploaded yet.** Cloud sync is postponed (scope decision, 11 Dec 2026).
