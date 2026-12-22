# Phone test: connection and recording (1.0.0-dev.2)

Needs an Android phone. Parts A and B need no adapter. Write down what you see, not
only pass or fail.

```powershell
cd app
flutter pub get
flutter run --release --dart-define-from-file=supabase.json
```

## A. Simulated car

1. Log in. Home shows "Sample data, not from a car".
2. Connect, add your car, then choose **Simulated car**. Allow the permissions.
3. After about 10 seconds Home says "Recording this drive". The strip on top says
   "Simulated car, not a real one".
4. Live: the numbers move. Tap AC On.
5. Stop recording. Open the trip under Trips: states, graphs, AC time. Export it.

## B. Recording must survive

1. Start the simulated car again. Lock the phone for 5 minutes, then open the trip: the
   graph has no break.
2. Start again. **Swipe the app away** from recent apps. The notification must stay.
   Wait 2 minutes and open the app: the same trip is still running.
3. If the notification disappears, note the phone's make and model.

## C. Real adapter (first time, car parked)

1. Pair the adapter in Bluetooth settings, ignition on, then choose it in the app.
2. Note the protocol and reply time from "Connection details".
3. Start the engine. Compare RPM and coolant with the dashboard.
4. Switch the engine off. The trip ends within about a minute.

Do not drive and hold the phone. For a moving test, a passenger uses the app.
