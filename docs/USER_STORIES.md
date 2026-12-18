# PulseDrive: epics, user stories and test cases

Requirements reference for report V1.10 (15 epics, 63 stories, 78 tests). Build status is in `docs/APP_STATUS.md`, not here.

**How exact is this text?**
- E1-E11 and E13-US1: copied from report V1.8. E13-US1 was E4-US8 until V1.9 renamed it.
- Marked **(paraphrased)**: V1.9/V1.10 added these, and that report is not on this computer. They come from the change notes. Check the wording against V1.10 before quoting it in the report or building an acceptance test on it.

Open one epic at a time (search for `## E5`); there is no need to read the whole file.

## E1: Vehicle Connectivity & Live Data Acquisition

As a car owner, I want the app to connect to my car's OBD-II adapter and stream live engine data reliably so that my vehicle's health is monitored continuously without data loss.

### E1-US1: Pair OBD-II adapter

As a car owner, I want to pair my OBD-II adapter over Bluetooth so that the app can read my car's data.

**Acceptance:** Given the adapter is powered, within range and paired once in the phone’s Bluetooth settings, When I select it in the app, Then it connects in under 15 seconds and the connection status is shown.

- **E1-US1-TC1** Pair adapter in range (positive)
  - Inputs: OBD-II adapter powered, within range and paired in the Android Bluetooth settings; app on the adapter list.
  - Steps: (1) Power the adapter and pair it once in the Android Bluetooth settings. (2) Open the adapter list in the app. (3) Select the adapter.
  - Expected: The adapter connects in under 15 seconds, the status shows Connected and live data starts streaming.
- **E1-US1-TC2** Adapter off / out of range (negative)
  - Inputs: Adapter switched off or out of range; user taps Connect.
  - Steps: (1) Switch the adapter off or move it out of range. (2) Tap Connect. (3) Observe the app response.
  - Expected: A clear connection error is shown with a retry option, and the app remains responsive.

### E1-US2: Auto-reconnect

As a car owner, I want the app to reconnect automatically after a dropout so that monitoring continues without manual steps.

**Acceptance:** Given a recording is in progress, When the Bluetooth link drops briefly, Then the app reconnects without a restart and no data is lost beyond the buffer.

- **E1-US2-TC1** Drop connection mid-trip (edge)
  - Inputs: Active recording; Bluetooth link dropped briefly during the trip.
  - Steps: (1) Start a recording. (2) Interrupt the Bluetooth link briefly during the trip. (3) Restore the link and continue driving.
  - Expected: The app reconnects automatically without a restart, recording resumes and no data is lost beyond the buffer.

### E1-US3: Live readings

As a car owner, I want to see live RPM, speed, temperatures, load, fuel trim and voltage so that I know how the engine is behaving in real time.

**Acceptance:** Given the adapter is connected, When I open the live-data screen, Then RPM and speed update at least once per second and the other values at least every five seconds; each value is shown with its unit and age, a value older than five seconds is marked stale, and voltage is read with the adapter's ATRV command or from PID 42 where the car supports it.

- **E1-US3-TC1** Stream live readings (positive)
  - Inputs: Connected adapter; vehicle ignition on; live view open.
  - Steps: (1) Connect the adapter with the ignition on. (2) Open the Live Data screen. (3) Observe the readings for 30 seconds.
  - Expected: RPM and speed update at least once per second and temperatures, load, fuel trim and voltage at least every five seconds; each value is shown with its unit and age, and the measured update rate of each PID is logged.
- **E1-US3-TC2** Request unsupported PID (negative)
  - Inputs: Vehicle that does not support the requested PID.
  - Steps: (1) Select a parameter that the vehicle does not support. (2) Open the Live Data screen. (3) Observe the unsupported parameter.
  - Expected: The unsupported PID is skipped and shown as N/A, the other parameters continue normally and the app does not crash.

### E1-US4: Offline buffering

As a system, I want to buffer readings on the device when offline so that no trip data is lost.

**Acceptance:** Given a recording is in progress, When the phone loses internet connectivity, Then readings are stored locally and synchronised when the connection returns.

- **E1-US4-TC1** Go offline mid-trip (edge)
  - Inputs: Recording in progress; device network disabled mid-trip.
  - Steps: (1) Start a recording. (2) Disable the phone's network mid-trip and keep driving. (3) Re-enable the network.
  - Expected: Readings are stored locally while offline and are synchronised when the connection returns, without gaps or duplicates.

### E1-US5: Connection status

As a car owner, I want to see the connection status and adapter health so that I know whether data is being collected.

**Acceptance:** Given the app is running, When I open the connection panel, Then the connected / disconnected state and signal indicator are shown.

- **E1-US5-TC1** Open connection panel (positive)
  - Inputs: Adapter connected; user opens the connection panel.
  - Steps: (1) Connect the adapter. (2) Open the connection panel. (3) Disconnect the adapter and observe the panel again.
  - Expected: The connected / disconnected state and the signal indicator are shown correctly in both states.

### E1-US6: Parameter selection

As a car owner, I want to choose the parameters and sampling rate to monitor so that I record only what matters to me.

**Acceptance:** Given the adapter is connected, When I change the PID set or sampling rate, Then the new configuration is applied to the live stream.

- **E1-US6-TC1** Change PIDs/sampling rate (positive)
  - Inputs: Settings screen; user selects a PID set and sampling rate.
  - Steps: (1) Open the parameter settings. (2) Select a PID set and a sampling rate and save. (3) Open the Live Data screen.
  - Expected: The new PID set and sampling rate are applied to the live stream.

## E2: Diagnostics & Trouble-Code Interpretation

As a car owner, I want to read my car's trouble codes and vehicle information explained in plain Urdu or English so that I understand a fault without needing someone to interpret it.

### E2-US1: Read trouble codes

As a car owner, I want to read active diagnostic trouble codes (DTCs) so that I know when the ECU has recorded a fault.

**Acceptance:** Given the adapter is connected, When I open vehicle diagnostics, Then stored and pending codes are listed with their status.

- **E2-US1-TC1** Car with active DTC (positive)
  - Inputs: Vehicle with at least one stored trouble code; quick diagnostics run.
  - Steps: (1) Connect to a vehicle with at least one stored trouble code. (2) Open Vehicle Diagnostics. (3) Run the quick diagnostic scan.
  - Expected: Stored and pending codes are listed with their status.
- **E2-US1-TC2** Car with no DTC (positive)
  - Inputs: Vehicle with no stored codes; quick diagnostics run.
  - Steps: (1) Connect to a vehicle with no stored codes. (2) Open Vehicle Diagnostics. (3) Run the quick diagnostic scan.
  - Expected: A “No faults found” message is shown and no false code is listed.

### E2-US2: Code meaning

As a car owner, I want each code explained in plain Urdu or English so that I understand the fault without technical help.

**Acceptance:** Given a code is listed, When I open the code, Then its description is shown in the selected language.

- **E2-US2-TC1** View a code (positive)
  - Inputs: A listed DTC selected by the user.
  - Steps: (1) Open Vehicle Diagnostics with a listed code. (2) Select the code. (3) Switch the language between Urdu and English.
  - Expected: The plain-language description of the code is shown in the selected language.

### E2-US3: Freeze-frame data

As a car owner, I want to see freeze-frame data for a code so that I know the conditions when the fault occurred.

**Acceptance:** Given a code with freeze-frame data exists, When I open the code details, Then the freeze-frame snapshot is shown when available.

- **E2-US3-TC1** Code with freeze-frame (positive)
  - Inputs: A DTC that has freeze-frame data stored.
  - Steps: (1) Open a code that has freeze-frame data stored. (2) View the code details.
  - Expected: The freeze-frame snapshot (conditions at the time of the fault) is displayed.

### E2-US4: Clear-code protection

As a car owner, I want any request to clear a trouble code to be refused so that a fault is never hidden from me or my mechanic.

**Acceptance:** Given codes are listed, When a request to clear a code is made, Then it is refused with an explanation, no Mode 04 command is sent to the adapter and the attempt is logged.

- **E2-US4-TC1** Attempt to clear a code (safety)
  - Inputs: A stored DTC; user taps Clear.
  - Steps: (1) Select a stored code. (2) Tap Clear. (3) Watch the adapter traffic and the app log.
  - Expected: The request is refused with an explanation, no Mode 04 command reaches the adapter, the code stays stored and the attempt is logged.

### E2-US5: Vehicle information

As a car owner, I want to read my VIN and vehicle information so that the vehicle profile is identified correctly.

**Acceptance:** Given the adapter is connected, When I request vehicle information, Then the VIN is read and decoded.

- **E2-US5-TC1** Read VIN (positive)
  - Inputs: OBD-II vehicle supporting VIN read (Mode 09).
  - Steps: (1) Connect to a vehicle that supports VIN read (Mode 09). (2) Request vehicle information.
  - Expected: The VIN is read and decoded to the vehicle's make and model, and the vehicle profile is updated.

### E2-US6: Readiness monitors

As a car owner, I want to see emission and readiness-monitor status so that I know whether the self-tests are complete.

**Acceptance:** Given the adapter is connected, When I open readiness status, Then each monitor is shown as ready or not ready.

- **E2-US6-TC1** View readiness monitors (positive)
  - Inputs: Connected vehicle; readiness-monitor request issued.
  - Steps: (1) Connect to the vehicle. (2) Open the readiness-monitor status.
  - Expected: Each readiness monitor is shown as ready or not ready.

## E3: Context Capture & Driving-State Recognition

As a system, I want every reading tagged with ambient temperature, AC state and driving state so that engine behaviour is judged against the conditions in which it occurred.

### E3-US1: Ambient temperature tag

As a system, I want ambient temperature tagged from a weather API so that each reading carries its weather context; the trip's coarse location is recorded with the owner's consent for this lookup.

**Acceptance:** Given a reading is recorded with time and location, When the weather API is queried, Then the temperature is stored with the reading, or marked missing if the API is unreachable.

- **E3-US1-TC1** Record a reading (positive)
  - Inputs: Live recording; weather API reachable; known location.
  - Steps: (1) Start a recording with the weather API reachable. (2) Record a reading at a known location.
  - Expected: The ambient temperature from the weather API is stored with the reading.
- **E3-US1-TC2** Weather API unreachable (edge)
  - Inputs: Live recording; weather API unreachable.
  - Steps: (1) Block access to the weather API. (2) Start a recording and record a reading.
  - Expected: The reading is stored, the temperature is marked as missing and the recording continues.

### E3-US2: AC state

As a system, I want to record the air-conditioning on / off state from a one-tap toggle, and to infer it when the toggle is not used, so that AC load is separated from engine faults, because OBD-II does not report the AC state.

**Acceptance:** Given a recording is in progress, When the driver taps the AC toggle or the AC is switched on or off, Then the toggled state is stored with each reading; when the toggle is not used, an AC switch is inferred only while the car is stationary, from a simultaneous idle-speed rise, load step and small voltage dip, is marked as inferred and can be confirmed with one tap while the car is stopped; otherwise the state is stored as unknown.

- **E3-US2-TC1** AC on vs off (positive)
  - Inputs: Recording on a test car fitted with the AC-vent temperature sensor; the AC is switched on and off at a stop and while driving.
  - Steps: (1) Start a recording. (2) Switch the AC on and off at a stop and while driving, first tapping the toggle and then without it. (3) Process the trip and compare with the vent-sensor labels.
  - Expected: The toggled state is stored for each period; without the toggle, switches made at a stop are detected and marked as inferred, other periods are stored as unknown rather than guessed, and the agreement with the vent-sensor labels is recorded.

### E3-US3: Driving state

As a system, I want to classify the driving state of each sample so that readings are compared with like conditions.

**Acceptance:** Given samples are recorded, When the classifier runs, Then each five-second window is labelled idle, cruising or accelerating, a segment with repeated stops over the last two minutes is labelled stop-and-go, and the engine warm-up phase, taken from coolant temperature, is labelled separately.

- **E3-US3-TC1** Idle vs highway samples (positive)
  - Inputs: Samples captured at idle and at highway speed.
  - Steps: (1) Record samples at idle and at highway speed. (2) Run the driving-state classifier. (3) Compare with reference labels entered by a passenger with a one-tap event button and checked against GPS speed.
  - Expected: The windows are labelled idle and cruising correctly, in agreement with the reference labels.

### E3-US4: Trip segmentation

As a system, I want to segment a trip by driving conditions so that each segment is analysed in its own context.

**Acceptance:** Given a trip with mixed conditions is recorded, When the trip is processed, Then it is split into context segments.

- **E3-US4-TC1** Mixed trip (positive)
  - Inputs: A trip containing idle, city and highway segments.
  - Steps: (1) Record a trip containing idle, city and highway segments. (2) Process the trip.
  - Expected: The trip is split into context segments that match the driving conditions.

## E4: Per-Vehicle Baseline & Anomaly Detection

As a car owner, I want the system to learn my own car's normal behaviour under each driving condition and flag only persistent deviations so that I receive early warnings with few false alarms.

### E4-US1: Healthy baselining period

As a system, I want a baselining period with no fault evidence and enough coverage for each new vehicle so that a model is learned only from normal data.

**Acceptance:** Given a new vehicle is added, When data is collected, Then alerts stay disabled until the readiness gates are met: trips on at least three days, at least 60 minutes of usable data, idle, city and highway coverage, at least 80% usable windows per trip, and no stored or pending trouble code with the MIL off; the first days fit the model and a later day sets its thresholds; AC-on conditions, rare in winter, are added later as a new baseline version.

- **E4-US1-TC1** New vehicle (positive)
  - Inputs: A newly added vehicle with no baseline yet.
  - Steps: (1) Add a new vehicle. (2) Record the first trips.
  - Expected: Alerts remain disabled and the baselining progress is shown by coverage (days, usable minutes and driving states) until the readiness gates are met.

### E4-US2: Conditional model

As a system, I want to learn a per-vehicle conditional model of normal behaviour so that the expected value depends on the context.

**Acceptance:** Given healthy-period data is available, When training runs, Then expected = f(context) is learned and stored for that vehicle; where the car does not report mass air-flow, airflow is estimated from manifold pressure, intake temperature and RPM, or engine load is modelled instead.

- **E4-US2-TC1** Feed healthy-period data (positive)
  - Inputs: Sufficient healthy-period trips for one vehicle.
  - Steps: (1) Provide sufficient healthy-period trips for one vehicle. (2) Run model training.
  - Expected: A per-vehicle conditional model is trained and stored with its version.

### E4-US3: Persistent residuals

As a system, I want to compute residuals and flag only persistent deviations so that momentary spikes do not raise alarms.

**Acceptance:** Given a baseline exists, When a residual is abnormal, Then a within-trip event is recorded only if it stays abnormal for at least three consecutive five-second windows, and an alert is raised only when a cumulative-sum (CUSUM) test on the per-trip mean residual of each condition group crosses its limit, which is set from the per-trip residuals of the baseline days, leaving one day out at a time; a condition whose tolerance is wider than the smallest target fault is not scored, and a trip counts only with at least five assessable minutes.

- **E4-US3-TC1** Inject coolant-rise fault (positive)
  - Inputs: Simulator-injected coolant-rise fault across several trips.
  - Steps: (1) Replay healthy drives in the simulator. (2) Inject a gradual coolant-rise fault across several trips. (3) Run detection.
  - Expected: The CUSUM of the per-trip coolant residual crosses its limit after several trips and a cooling-degradation alert is raised; the detection lead-time and the injected size are recorded.
- **E4-US3-TC2** Hot-day high-load normal reading (negative)
  - Inputs: High coolant reading explained by a hot day and high load (no real fault).
  - Steps: (1) Replay a healthy hot-day, high-load, AC-on drive. (2) Run detection.
  - Expected: No alert is raised, because the conditional expectation explains the high reading (false-positive check); if the hot-day conditions were not covered during learning, no score or alert is given and the window is shown as outside baseline coverage.
- **E4-US3-TC3** Unreliable condition withheld (edge)
  - Inputs: A frozen baseline in which one condition group was too noisy on the baseline days to detect the smallest target fault, and a later drive with a fault injected in that condition.
  - Steps: (1) Fit the baseline on drives where one condition group is noisy. (2) Replay the later drive with the injected fault. (3) Run detection.
  - Expected: No score or alert is given for the noisy condition; it is shown as outside baseline coverage and counted in the coverage figure, while the other conditions are scored normally.

### E4-US4: Contamination guard

As a system, I want a contamination guard so that a pre-existing fault is never learned as normal.

**Acceptance:** Given a vehicle has DTCs, incomplete monitors or implausible readings, When the baseline is learned, Then those readings are excluded from the baseline.

- **E4-US4-TC1** Car with pre-existing fault (edge)
  - Inputs: Baseline collection on a vehicle with an active fault/DTC.
  - Steps: (1) Start baseline collection on a vehicle with an active fault or DTC. (2) Run baseline learning.
  - Expected: The contamination guard excludes the affected readings, baseline learning is paused and the owner is informed.

### E4-US5: Multi-parameter models

As a system, I want both single- and multi-parameter models so that faults that affect several signals are detected.

**Acceptance:** Given a fault shows only in the relationship between signals, such as coolant rising at idle but staying normal at speed, When detection runs, Then the multi-parameter detector flags it and names the signals and conditions involved.

- **E4-US5-TC1** Multi-parameter scenario (positive)
  - Inputs: A fault visible only in the relationship between parameters, such as a failing radiator fan (coolant rises at idle and in traffic but stays normal at speed).
  - Steps: (1) Inject a fault that is visible only in the relationship between parameters. (2) Run single- and multi-parameter detection.
  - Expected: The multi-parameter detector flags the fault that the single-parameter detectors miss.

### E4-US6: Re-baseline after repair

As a car owner, I want to re-baseline after a major repair so that the model reflects the repaired vehicle.

**Acceptance:** Given a repair has been completed, When I choose re-baseline, Then the affected model is reset and re-learned.

- **E4-US6-TC1** Re-baseline after repair (positive)
  - Inputs: A repaired vehicle; user confirms the maintenance.
  - Steps: (1) Record a repair for the vehicle. (2) Choose re-baseline and confirm.
  - Expected: The affected model is reset and re-learned from post-repair data.

### E4-US7: Alert sensitivity

As a car owner, I want to adjust alert sensitivity so that the alerts match my tolerance.

**Acceptance:** Given alerts are enabled, When I change the sensitivity, Then the new threshold is applied to future alerts; the evaluation always uses the default sensitivity.

- **E4-US7-TC1** Change sensitivity (positive)
  - Inputs: Settings; user changes the alert sensitivity.
  - Steps: (1) Change the alert sensitivity in settings. (2) Replay the same drive data.
  - Expected: The number of alerts changes in line with the new threshold for future alerts.

## E5: Early Warnings & Explainable Alerts

As a car owner, I want early warnings that name the fault family, show the evidence and suggest a next step in my language so that I can act before a minor fault becomes a costly repair.

### E5-US1: Explained early warning

As a car owner, I want an early warning that names the fault family with evidence and a next step so that I know what is wrong and what to do.

**Acceptance:** Given a fault is detected, When the alert is generated, Then it states the family and, where one matches, the specific pattern (for example, radiator fan suspected), shows the evidence and suggests an action.

- **E5-US1-TC1** Fault detected (positive)
  - Inputs: A persistent deviation detected by the baseline module.
  - Steps: (1) Trigger a persistent deviation through the baseline module. (2) Open the generated alert.
  - Expected: The alert names the fault family, shows the evidence (signal, deviation, trips) and suggests a next step.

### E5-US2: Alert language

As a car owner, I want alerts in Urdu or English so that I can read them easily.

**Acceptance:** Given an alert exists, When I toggle the language, Then the alert is shown in the selected language.

- **E5-US2-TC1** Toggle language (positive)
  - Inputs: An existing alert; user switches the app language.
  - Steps: (1) Open an existing alert. (2) Switch the app language.
  - Expected: The alert text is shown in the selected language, Urdu or English.

### E5-US3: External delivery

As a car owner, I want alerts through WhatsApp or SMS as well as in the app so that I am informed even when the app is closed.

**Acceptance:** Given external delivery is configured, When an alert is raised, Then it is delivered externally.

- **E5-US3-TC1** Configure WhatsApp/SMS (positive)
  - Inputs: A valid WhatsApp/SMS channel configured; an alert is raised.
  - Steps: (1) Configure a valid WhatsApp/SMS channel. (2) Trigger an alert.
  - Expected: The alert is delivered externally to the configured number as well as in the app.

### E5-US4: Offline alert queue

As a car owner, I want alerts queued offline and delivered on reconnection so that no alert is lost.

**Acceptance:** Given the phone is offline, When an alert is raised, Then it is queued and delivered when the connection returns.

- **E5-US4-TC1** Alert while offline (edge)
  - Inputs: An alert raised while the device is offline.
  - Steps: (1) Disable the phone's network. (2) Trigger an alert. (3) Re-enable the network.
  - Expected: The alert is queued while offline and delivered once on reconnection; no alert is lost.

### E5-US5: Severity and history

As a car owner, I want severity levels and an alert history so that I can prioritise and review alerts.

**Acceptance:** Given several alerts exist, When I open the alert list, Then low / medium / high levels are shown and past alerts are listed.

- **E5-US5-TC1** Multiple alerts (positive)
  - Inputs: Several alerts of different severities over time.
  - Steps: (1) Trigger alerts of different severities over time. (2) Open the alert list.
  - Expected: Low, medium and high severity levels are shown and past alerts are listed in the history.

### E5-US6: Alert preferences

As a car owner, I want to snooze or manage alert preferences so that alerts do not disturb me unnecessarily.

**Acceptance:** Given an alert is active, When I snooze or mute it, Then the setting is respected.

- **E5-US6-TC1** Snooze/mute alert (positive)
  - Inputs: An active alert; user snoozes or mutes it.
  - Steps: (1) Open an active alert. (2) Snooze or mute it. (3) Trigger the same condition again.
  - Expected: The snooze or mute setting is respected and the alert is not repeated during the snooze period.

## E6: Trip Recording, History & Visualization

As a car owner, I want my drives recorded, charted and exportable so that I can review my vehicle's behaviour over time and share the data.

### E6-US1: Record a drive

As a car owner, I want each drive recorded so that I have a history of my vehicle's behaviour.

**Acceptance:** Given the adapter is connected, When I complete a drive, Then the trip is saved with time, distance and parameters.

- **E6-US1-TC1** Complete a drive (positive)
  - Inputs: A recording started and then stopped by the user.
  - Steps: (1) Start a recording. (2) Drive and then stop the recording.
  - Expected: The trip is saved with its time, distance and parameters.

### E6-US2: Trip history

As a car owner, I want a trip-history list so that I can find past drives.

**Acceptance:** Given trips have been recorded, When I open history, Then trips are listed and any trip can be opened.

- **E6-US2-TC1** Open history (positive)
  - Inputs: At least one saved trip in history.
  - Steps: (1) Open Trip History. (2) Select a trip from the list.
  - Expected: Saved trips are listed and the selected trip opens.

### E6-US3: Parameter graphs

As a car owner, I want parameter graphs for each trip so that I can see trends within a drive.

**Acceptance:** Given a trip is open, When I view its graphs, Then per-parameter charts render with zoom and scroll.

- **E6-US3-TC1** Open a trip (positive)
  - Inputs: A saved trip with multi-parameter samples.
  - Steps: (1) Open a saved trip. (2) View its graphs and use zoom and scroll.
  - Expected: Per-parameter charts render and zoom and scroll work.

### E6-US4: Export a trip

As a car owner, I want to export a trip or report as CSV / PDF so that I can share or archive it.

**Acceptance:** Given a trip is open, When I export it, Then the file contains all logged fields.

- **E6-US4-TC1** Export a trip (positive)
  - Inputs: A saved trip; user taps Export.
  - Steps: (1) Open a saved trip. (2) Tap Export and choose CSV, then PDF.
  - Expected: Both files are generated and contain all logged fields.

### E6-US5: Compare trips

As a car owner, I want to compare trips and see trends over time so that I notice gradual changes.

**Acceptance:** Given several trips exist, When I open the trend view, Then a multi-trip trend is shown.

- **E6-US5-TC1** Compare trips (positive)
  - Inputs: Two or more saved trips for the same vehicle.
  - Steps: (1) Ensure two or more trips exist for the vehicle. (2) Open the trend view.
  - Expected: A multi-trip trend over time is displayed.

### E6-US6: Delete a trip

As a car owner, I want to delete a trip so that unwanted data is removed.

**Acceptance:** Given a trip exists, When I delete it and confirm, Then the trip is removed.

- **E6-US6-TC1** Delete a trip (negative)
  - Inputs: A saved trip; user taps Delete and confirms.
  - Steps: (1) Open a saved trip and tap Delete. (2) Cancel once, then repeat and confirm.
  - Expected: The trip is kept when cancelled and removed only after confirmation.

## E7: Preventive Maintenance & Service Log

As a car owner, I want maintenance reminders and a digital service log so that servicing happens on time and the repair history is never lost.

### E7-US1: Maintenance reminders

As a car owner, I want maintenance reminders by mileage or time so that servicing is not missed.

**Acceptance:** Given a service interval is configured, When the mileage or date is reached, Then an oil, tyre or inspection reminder fires.

- **E7-US1-TC1** Mileage reaches interval (positive)
  - Inputs: Vehicle mileage reaches a configured service interval.
  - Steps: (1) Configure a service interval. (2) Let the vehicle mileage reach the interval.
  - Expected: The oil, tyre or inspection reminder fires.

### E7-US2: Service intervals

As a car owner, I want to configure service intervals so that reminders match my vehicle.

**Acceptance:** Given the reminder settings are open, When I edit an interval, Then the new interval is applied.

- **E7-US2-TC1** Edit service interval (positive)
  - Inputs: Settings; user edits the service interval.
  - Steps: (1) Open the reminder settings. (2) Edit the service interval and save.
  - Expected: The new interval is applied and the next reminder is recalculated.

### E7-US3: Digital service log

As a car owner, I want a digital service log with repair cost so that my repair records are kept in one place.

**Acceptance:** Given a service has been completed, When I add a record with date, cost and notes, Then the record is saved.

- **E7-US3-TC1** Add service record + cost (positive)
  - Inputs: Service-log screen; user enters a repair and its cost.
  - Steps: (1) Open the service log. (2) Enter a repair with date, cost and notes and save.
  - Expected: The service record is saved and visible in the log.

### E7-US4: Service history

As a car owner, I want to view the full maintenance and service history so that I know what has been done to the vehicle.

**Acceptance:** Given service records exist, When I open service history, Then records are listed per vehicle.

- **E7-US4-TC1** View service history (positive)
  - Inputs: A vehicle with one or more service records.
  - Steps: (1) Open service history for a vehicle with records.
  - Expected: The records are listed per vehicle in date order.

## E8: Workshop Portal & Mechanic Collaboration

As a mechanic, I want to see the vehicles under my care with their alerts and service history, and owners to send their diagnostic summary to their workshop so that faults are diagnosed faster and on the basis of evidence.

### E8-US2: Share diagnostic summary

As a car owner, I want to share a diagnostic summary with a mechanic so that the mechanic sees the evidence before I arrive.

**Acceptance:** Given a diagnostic summary exists, When I share it, Then a shareable link or file is generated.

- **E8-US2-TC1** Share diagnostic summary (positive)
  - Inputs: A diagnostic summary ready; user taps Share.
  - Steps: (1) Open a ready diagnostic summary. (2) Tap Share.
  - Expected: A shareable link or file containing the summary is generated.

### E8-US3: Mechanic summary view

As a mechanic, I want to receive a vehicle's health summary and service history so that I can diagnose with evidence.

**Acceptance:** Given a vehicle is linked to my workshop, When I open its summary, Then the dashboard shows its alerts and history.

- **E8-US3-TC1** Mechanic opens summary (positive)
  - Inputs: A shared summary opened on the mechanic view.
  - Steps: (1) Log in as a mechanic. (2) Open the shared vehicle summary.
  - Expected: The dashboard shows the vehicle's health summary, alerts and service history.

### E8-US4: Service-history-aware alerts

As a mechanic, I want alerts that take past repairs into account so that a freshly repaired part does not trigger weak alerts.

**Acceptance:** Given a repair is recorded for a component, When a borderline deviation occurs in that component, Then stronger, persistent evidence is required before an alert, which notes the recent service.

- **E8-US4-TC1** Alert with past repair (edge)
  - Inputs: An alert on a vehicle that has a related past repair.
  - Steps: (1) Record a cooling-system repair for a vehicle. (2) Replay a borderline coolant deviation, then a strong persistent one.
  - Expected: The borderline deviation raises no alert; the strong persistent deviation raises an alert that notes the recent service.

### E8-US5: Mechanic notes and status

As a mechanic, I want to add notes and update the service status so that the vehicle record stays current.

**Acceptance:** Given a vehicle is open in the dashboard, When I add a note or status, Then the record is saved to the vehicle.

- **E8-US5-TC1** Mechanic adds note/status (positive)
  - Inputs: Mechanic view; a note/status entered for a vehicle.
  - Steps: (1) Open a vehicle in the mechanic dashboard. (2) Add a note and update the service status.
  - Expected: The note and status are saved to the vehicle record.

## E9: AI Car Assistant

As a car owner, I want to ask an in-app assistant car-related questions in Urdu or English so that I get answers grounded in my own vehicle's data.

### E9-US1: Ask the assistant

As a car owner, I want to ask the assistant car questions so that I get help without searching elsewhere.

**Acceptance:** Given the assistant is open, When I ask a car-related question, Then an answer is returned that uses the vehicle’s own alerts, codes or trips where they are relevant, and says so when it cannot answer from the available information.

- **E9-US1-TC1** Ask assistant a question (positive)
  - Inputs: AI assistant open; a car question asked with vehicle context.
  - Steps: (1) Open the AI assistant. (2) Ask a car-related question about the selected vehicle.
  - Expected: A context-aware answer that uses the vehicle's data is returned.

### E9-US2: Explain an alert

As a car owner, I want the assistant to explain a specific alert or code simply so that I understand what it means for my car.

**Acceptance:** Given an alert or code exists, When I ask about it, Then the answer references that alert or code.

- **E9-US2-TC1** Ask about an alert (positive)
  - Inputs: An existing alert; user asks the assistant about it.
  - Steps: (1) Open the AI assistant while an alert exists. (2) Ask about that alert.
  - Expected: The answer explains the alert in simple terms and references it.

### E9-US3: Assistant language

As a car owner, I want answers in Urdu or English so that I can read them comfortably.

**Acceptance:** Given a language is selected, When I ask a question, Then the answer is given in the chosen language.

- **E9-US3-TC1** Switch language (positive)
  - Inputs: An assistant conversation; user switches language.
  - Steps: (1) Open an assistant conversation. (2) Switch the language and ask a question.
  - Expected: The answer is given in the chosen language.

## E10: Accounts, Cloud Sync & Data Management

As a car owner, I want a secure account that synchronises my vehicles and recordings to the cloud so that my data is available across devices and is never lost.

### E10-US1: Sign up and log in

As a car owner, I want to sign up and log in so that my data is linked to my account.

**Acceptance:** Given I am on the login or register screen, When I submit valid or invalid credentials, Then valid credentials authenticate me and errors are handled clearly.

- **E10-US1-TC1** Sign up & login (positive)
  - Inputs: Valid new-user registration details.
  - Steps: (1) Open the Register screen and enter valid details. (2) Submit and then log in.
  - Expected: The account is created and login opens the role-based home screen.
- **E10-US1-TC2** Login with wrong password (negative)
  - Inputs: An existing account; an incorrect password entered.
  - Steps: (1) Open the Login screen for an existing account. (2) Enter an incorrect password.
  - Expected: Access is denied with a clear error and no session is created.

### E10-US2: Cloud synchronisation

As a car owner, I want my data synchronised to the cloud so that it is available on any device.

**Acceptance:** Given I have recorded data, When I log in on another device, Then my data is synchronised to that device.

- **E10-US2-TC1** New device login (positive)
  - Inputs: An existing account logged in on a second device.
  - Steps: (1) Record data on the first device. (2) Log in with the same account on a second device.
  - Expected: The vehicles and recordings are synchronised to the second device.

### E10-US3: Multiple vehicles

As a car owner, I want to manage multiple vehicles so that each car is monitored separately.

**Acceptance:** Given I am logged in, When I add, edit or remove a vehicle, Then the change is saved and data stays separate per vehicle.

- **E10-US3-TC1** Add a 2nd vehicle (positive)
  - Inputs: An account with one vehicle; user adds another.
  - Steps: (1) Log in to an account with one vehicle. (2) Add a second vehicle.
  - Expected: The vehicle is saved and data stays separate per vehicle.

### E10-US4: Edit profile

As a car owner, I want to edit my profile and vehicle details so that my information stays correct.

**Acceptance:** Given I am logged in, When I edit my profile or vehicle details, Then the changes are saved.

- **E10-US4-TC1** Edit vehicle details (positive)
  - Inputs: An existing vehicle; user edits its details.
  - Steps: (1) Open an existing vehicle profile. (2) Edit its details and save.
  - Expected: The changes are saved and shown on the dashboard.

### E10-US5: Account recovery

As a car owner, I want password reset and account recovery so that I can regain access to my account.

**Acceptance:** Given I have forgotten my password, When I request a reset, Then the reset flow lets me set a new password.

- **E10-US5-TC1** Password reset (positive)
  - Inputs: A registered email; user requests a password reset.
  - Steps: (1) Tap the password-reset option and enter the registered email. (2) Follow the reset link and set a new password. (3) Log in with the new password.
  - Expected: The reset flow sets the new password and login succeeds with it.

## E11: Security, Privacy & Safe Operation

As a <role>, I want <goal> so that <reason>

### E11-US1: Read-only operation

As a car owner, I want the app to only read from my car, never command it so that my vehicle and warranty are safe.

**Acceptance:** Given the app is connected, When any write or clear command is attempted, Then it is blocked and logged, and no command that changes the ECU is ever sent.

- **E11-US1-TC1** App attempts ECU write (safety)
  - Inputs: An operation that would write to the ECU.
  - Steps: (1) Trigger an operation that would write to or clear the ECU. (2) Watch the adapter traffic.
  - Expected: The command is blocked and logged; no write or clear request reaches the adapter or the ECU.

### E11-US2: Data encryption

As a car owner, I want my data encrypted in transit and at rest so that it cannot be intercepted or read.

**Acceptance:** Given data is synchronised, When the network traffic and storage are inspected, Then traffic uses TLS and stored data is encrypted.

- **E11-US2-TC1** Inspect network traffic (security)
  - Inputs: Network capture during sync; stored data inspected.
  - Steps: (1) Capture network traffic during synchronisation. (2) Inspect the stored data on the device and in the cloud.
  - Expected: All traffic uses TLS and stored data is encrypted.

### E11-US3: Consent

As a car owner, I want to give consent for data collection and use so that I control what is collected.

**Acceptance:** Given I open the app for the first time, When data collection is about to start, Then my consent, including consent for trip location, is captured and only minimal data is collected.

- **E11-US3-TC1** First run (positive)
  - Inputs: First app launch before any data collection.
  - Steps: (1) Install the app and launch it for the first time. (2) Observe the flow before any data collection.
  - Expected: Consent is captured before any collection, and only minimal data is collected afterwards.

### E11-US4: Data rights

As a car owner, I want to view, export or delete my data so that I keep control of my information.

**Acceptance:** Given I am logged in, When I request an export or deletion, Then my data is provided or removed.

- **E11-US4-TC1** Request data export/delete (positive)
  - Inputs: User requests export or deletion of their data.
  - Steps: (1) Log in. (2) Request an export of the owner's data, then a deletion.
  - Expected: The data is provided as an export and then removed on deletion.

### E11-US5: Secure sessions

As a car owner, I want secure sessions so that nobody can misuse an unattended session.

**Acceptance:** Given I am logged in, When the session stays idle, Then the token expires and an auto-logout option applies.

- **E11-US5-TC1** Idle session (security)
  - Inputs: A logged-in session left idle beyond the timeout.
  - Steps: (1) Log in. (2) Leave the session idle beyond the timeout.
  - Expected: The token expires, the user is logged out automatically and must log in again.

## E12: Cooling-System Monitoring

Goal (paraphrased): Watch coolant temperature against the car's own normal, so a failing radiator fan or a stuck-open thermostat is caught early.

### E12-US1: Radiator fan failure (paraphrased)

Goal: A failing fan is found before the engine overheats in traffic.

- **E12-US1-TC1** Low-speed coolant rise (positive)
  - Inputs: Coolant rises at idle and low speed
  - Expected: Radiator-fan alert once the rise persists
- **E12-US1-TC2** Rise at every speed (edge)
  - Inputs: Coolant rises at every speed, not only low speed
  - Expected: (not recorded in the change notes: check V1.10)
- **E12-US1-TC3** Hot day in traffic, healthy car (negative)
  - Inputs: Hot afternoon, AC on, temperature inside the learned range
  - Expected: No alert: the conditional model expects the higher coolant

### E12-US2: Thermostat stuck open (paraphrased)

Goal: A slow warm-up is caught before it wastes fuel.

- **E12-US2-TC1** Slow warm-up (positive)
  - Inputs: Warm-up much slower than the car's normal
  - Expected: Thermostat stuck-open alert
- **E12-US2-TC2** Cold morning, healthy car (negative)
  - Inputs: Cold morning, healthy car
  - Expected: No alert

## E13: Charging & Battery Monitoring

Goal (paraphrased): Track the morning resting voltage and the voltage drop under AC load, so a weak battery or alternator is found before the car fails to start.

### E13-US1: Battery and charging check

As a car owner, I want the app to track my battery’s resting voltage and the alternator’s output so that a weak battery or a failing alternator is found before the car fails to start.

**Acceptance:** Given the adapter’s voltage reading has been checked once against a multimeter and corrected with the AT CV command, When the app connects before the first start of the day, with the engine off and the car parked for at least four hours, Then the resting voltage is read with the ATRV command and added to that day’s record, while a reading taken sooner after a drive is not used; at idle, the voltage drop when the AC is switched on is compared with the car’s own baseline; and an alert is raised only when the CUSUM of either measure crosses its limit.

- **E13-US1-TC1** Falling resting voltage (positive)
  - Inputs: Morning resting-voltage readings replayed over several days with a gradual decline injected, for example from 12.6 V by 0.05 V a day.
  - Steps: (1) Replay the morning readings with the injected decline. (2) Run the battery check.
  - Expected: A battery-weakness alert is raised when the CUSUM crosses its limit, before the resting voltage falls below 12.2 V; the lead time and the injected rate are recorded.
- **E13-US1-TC2** Reading taken after a drive (negative)
  - Inputs: A voltage reading taken 20 minutes after a drive with the engine off, and a reading taken with the engine running.
  - Steps: (1) Connect the adapter 20 minutes after a drive with the engine off. (2) Start the engine and connect again.
  - Expected: Neither reading is used as a resting voltage; the day’s record stays unchanged and no battery alert is raised.

### E13-US2: Alternator under load (paraphrased)

Goal: A weak alternator is found before the battery drains.

- **E13-US2-TC1** Larger drop with the AC on (positive)
  - Inputs: Voltage drop with the AC on is larger than the car's own baseline drop
  - Expected: Alternator alert
- **E13-US2-TC2** Healthy alternator, AC on (negative)
  - Inputs: AC on at idle, drop within the car's own baseline drop
  - Expected: No alert; CUSUM stays below its limit

## E14: Fuel-Mixture Monitoring

Goal (paraphrased): Compare fuel trims and fuel use with the car's own normal, so a vacuum leak or falling fuel economy is found before it costs money.

### E14-US1: Vacuum leak (paraphrased)

Goal: A leak is found before misfires start.

- **E14-US1-TC1** Idle-only trim offset (positive)
  - Inputs: Trim high at idle, normal at cruise
  - Expected: Vacuum-leak alert
- **E14-US1-TC2** Open-loop windows (negative)
  - Inputs: Windows with the fuel system in open loop
  - Expected: Left out; no trim alert

### E14-US2: Falling fuel economy (paraphrased)

Goal: The owner notices when the car starts using more fuel.

- **E14-US2-TC1** Rising fuel use (positive)
  - Inputs: L/100 km rises over trips
  - Expected: Fuel-economy alert
- **E14-US2-TC2** Short trips (negative)
  - Inputs: Short cold-start trips with high L/100 km
  - Expected: Left out as too short to compare; no fuel-economy alert

## E15: Idle-Stability Monitoring

Goal (paraphrased): Watch the warm idle speed across trips, so carbon on the throttle body is cleaned before the idle turns rough or the engine stalls.

### E15-US1: Throttle-body carbon (paraphrased)

Goal: The throttle body is cleaned before the idle turns rough.

- **E15-US1-TC1** Slow idle drift (positive)
  - Inputs: Warm idle rpm drifts slowly over several trips
  - Expected: Throttle-body alert from CUSUM
- **E15-US1-TC2** One rough idle (negative)
  - Inputs: One rough idle in a single trip
  - Expected: No alert
