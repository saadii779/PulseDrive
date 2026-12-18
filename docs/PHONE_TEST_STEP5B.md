# Step 5b phone test: live driving state

The app now shows what the car is doing (Idling, City, Highway, Accelerating, Hard
acceleration, Braking, Heavy load, Engine off). It uses the same 5-second windows
and the same rules as training, adapted with permission from Arslan's AutoPulseAI.

This test needs a car, the ELM327 adapter, and **two people**: one drives, the other
holds the phone. The driver never touches the phone.

## 0. Install

1. Install `builds/PulseDrive-step5b-release.apk` over the previous version. Trips and
   cars stay.
   - If Android says the app "conflicts with an existing package", the phone has a
     version built on the laptop (a different signature). Export your trips first,
     then uninstall and install this APK.
2. More → About should show **0.6.0**.

## 1. Before driving (engine running, car parked)

1. Connect the adapter. On **Live**, a **Driving state** card appears.
2. For the first 5 seconds it says **Reading…** ("Waiting for the first 5 seconds").
3. Then it shows **Idling**, with speed, acceleration, load and throttle under it.
4. Pull the adapter out for 10 seconds. The card must change to **No data**, never keep
   showing an old state. Plug it back in; it recovers.

## 2. During a drive (passenger)

Once a trip records, the card shows **Correct** and **Wrong** under "For the
passenger: is this right?".

1. Every minute or two, look at the road and at the card:
   - right → tap **Correct**;
   - wrong → tap **Wrong**, then choose what the car is actually doing.
2. A short message confirms each check.
3. Aim for at least **30 checks** over a few trips, spread over:
   - waiting at a signal (Idling);
   - normal town driving (City);
   - a motorway stretch above 80 km/h (Highway);
   - pulling away briskly (Accelerating / Hard acceleration);
   - slowing for a stop (Braking).
4. The buttons are greyed out while the card says Reading…, No data or Not enough data.
5. Only check what you can see. Don't ask the driver to drive harder for a test.

What the states mean (the app judges each 5-second block):

| State | Roughly |
|---|---|
| Idling | under about 1 km/h, engine running |
| City | moving, under 80 km/h, steady |
| Highway | 80 km/h or more, steady (stays until below 75) |
| Accelerating | speed rising about 0.25 m/s² or more |
| Hard acceleration | speed rising 1.5 m/s² or more with load ≥ 60% and throttle ≥ 25% |
| Braking | speed falling 0.55 m/s² or more |
| Heavy load | steady, engine load 80% or more (uphill, AC, loaded car) |

The state can lag by up to 5 seconds. That is expected: it describes the last full
5-second block, exactly as training does.

## 3. After the drive

1. Open **Trips**, then the trip. The new **Driving state** card shows:
   - minutes and share for each state;
   - **Passenger checks**: "N checked, M correct (x%)".
2. Tap **Graphs**. Under the charts, a coloured **Driving state** band shows which state
   each part of the trip was in, with a legend. Zooming the slider zooms the band too.
3. Older trips say "Not recorded (trip from before version 0.6)". That is correct.

## 4. On the laptop

Export the trips and put the `_raw.csv` files in `data/<car>/` as before, then:

```
python -m pulsedrive_ml check --data ..\data\Civic --car Civic
```

Look for the line:

```
Driving state: app matches training on 412 of 412 windows (100%) in 3 trips; passenger checks: 31, correct 27 (87%)
```

- **Phone vs laptop must be 100%.** Both sides run the same windows and rules. Anything
  less is a bug: send me the trip file. The training report (section 8) lists the
  windows that differ.
- **Passenger checks** measure the rules against real driving. Section 8 of the report
  shows the share per state and which states get confused (for example "City shown,
  actually Braking").

## What to send back

- The `check` output line above.
- Screenshots of the Live card during a drive and the trip's Driving state card.
- Any trip where the card stayed on an old state after the adapter dropped, with its
  `_raw.csv`.

## Notes

- **Read-only.** The state is computed from readings the app already takes. Nothing new
  is sent to the car.
- **Battery.** No extra Bluetooth traffic; the calculation is tiny.
- The passenger's checks are saved with the trip and exported in the CSV as `label`
  rows. They never change the trip's readings.
