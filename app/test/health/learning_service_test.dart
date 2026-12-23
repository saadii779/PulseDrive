import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/health.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/health/checks.dart';
import 'package:pulsedrive/services/health/demo_car.dart';
import 'package:pulsedrive/services/health/demo_drives.dart';
import 'package:pulsedrive/services/health/learning.dart';

import '../support/fakes.dart';
import '../support/test_services.dart';
import '../support/ui.dart';

/// Saves healthy drives of a car that does not report the outside temperature.
Future<void> record(
  AppServices s,
  int count, {
  bool place = true,
  TripTag tag = TripTag.normal,
}) async {
  final car = s.session.selected!.id;
  for (var i = 0; i < count; i++) {
    final d = demoCarDrive(i, first: DateTime.utc(2026, 12));
    final trip = await s.trips.start(
      TripStart(
        vehicleId: car,
        adapterName: 'V-LINK',
        supportedPids: const [],
        startedAt: d.startedAt,
        tzOffsetMin: 300,
        appVersion: 'test',
      ),
    );
    await s.trips.updateNotes(trip.id, tag: tag);
    await s.trips.setScan(
      trip.id,
      DtcScan(
        milOn: false,
        stored: const [],
        pending: const [],
        at: d.startedAt,
      ),
    );
    if (place) {
      await s.trips.setLocation(
        trip.id,
        const TripLocation(lat: 33.7, lon: 73),
      );
    }
    await s.trips.appendSamples(trip.id, [
      for (final x in d.samples)
        if (x.parameter != ObdParameter.ambient) x,
    ]);
    for (final e in d.events) {
      await s.trips.addEvent(trip.id, e);
    }
    await s.trips.finish(
      trip.id,
      endedAt: d.endedAt,
      reason: TripEndReason.engineOff,
    );
  }
}

void main() {
  test(
    'the demo car learns through the real storage, off the screen thread',
    () async {
      final s = await testServices(isolates: true);
      addTearDown(s.dispose);
      final car = await s.session.addVehicle(demoCarDraft);
      await addDemoDrives(s.trips, car.id, count: 3);
      await s.learning.refresh();
      var learning = s.learning.learning!;
      expect(learning.blocked, isEmpty);
      expect(learning.main(FaultFamily.idle).learnt, isFalse);
      expect(await s.db.query('baselines'), isEmpty);

      await addDemoDrives(s.trips, car.id, count: 9);
      await s.learning.refresh();
      learning = s.learning.learning!;
      expect(learning.drives, 12);
      for (final f in FaultFamily.values) {
        expect(learning.main(f).learnt, isTrue, reason: f.name);
      }
      expect(await s.db.query('baselines'), hasLength(Check.values.length));

      // Its trips stay marked as tests, and go with the car.
      expect(
        (await s.trips.list()).every((t) => t.tag == TripTag.test),
        isTrue,
      );
      await s.session.deleteVehicle(car.id);
      expect(await s.trips.list(), isEmpty);
      expect(await s.db.query('baselines'), isEmpty);
    },
  );

  test('a real drive cannot be recorded under the demo car', () async {
    final s = await testServices();
    addTearDown(s.dispose);
    await s.session.addVehicle(demoCarDraft);
    await expectLater(
      s.session.connect(const ObdDevice(name: 'V-LINK', address: 'AA:BB')),
      throwsStateError,
    );
  });

  test(
    'outside temperature is asked for only after a yes, and once per drive',
    () async {
      final weather = FakeWeather();
      final s = await testServices(weather: weather);
      addTearDown(s.dispose);
      await s.session.addVehicle(civicDraft);
      await record(s, 10);
      await s.learning.refresh();
      expect(weather.asked, 0);
      expect(s.learning.weatherAllowed, isNull);
      expect(s.learning.weatherWaiting, 10);
      expect(s.learning.learning!.checks[Check.coolant]!.noAmbient, isTrue);

      await s.learning.allowWeather(true);
      expect(weather.asked, 10);
      expect(s.learning.weatherWaiting, 0);
      expect(s.learning.learning!.checks[Check.coolant]!.learnt, isTrue);

      await s.learning.refresh();
      expect(weather.asked, 10);
    },
  );

  test(
    'without internet the drives wait, and one failed try is enough',
    () async {
      final weather = FakeWeather()..offline = true;
      final s = await testServices(weather: weather);
      addTearDown(s.dispose);
      await s.session.addVehicle(civicDraft);
      await record(s, 5);
      await s.learning.allowWeather(true);
      expect(weather.asked, 1);
      expect(s.learning.weatherWaiting, 5);
      expect(s.learning.failed, isFalse);
      weather.offline = false;
      await s.learning.refresh();
      expect(s.learning.weatherWaiting, 0);
    },
  );

  test('a drive without a place can never get a temperature', () async {
    final s = await testServices();
    addTearDown(s.dispose);
    await s.session.addVehicle(civicDraft);
    await record(s, 2, place: false);
    await s.learning.allowWeather(true);
    expect(s.learning.weatherLost, 2);
    expect(s.learning.weatherWaiting, 0);
  });

  test('a drive tagged as faulty, or deleted, is taken out again', () async {
    final s = await testServices();
    addTearDown(s.dispose);
    await s.session.addVehicle(civicDraft);
    await record(s, 6);
    await s.learning.allowWeather(true);
    expect(s.learning.learning!.main(FaultFamily.idle).learnt, isTrue);
    final all = await s.trips.list();
    await s.trips.updateNotes(all.first.id, tag: TripTag.knownFault);
    await s.trips.delete(all[1].id);
    await s.learning.refresh();
    final learning = s.learning.learning!;
    expect(learning.blocked, {all.first.id: TeachBlock.knownFault});
    expect(learning.drives, 5);
    expect(learning.main(FaultFamily.idle).learnt, isFalse);
  });

  test('learning again after a repair can be undone', () async {
    final s = await testServices();
    addTearDown(s.dispose);
    await s.session.addVehicle(civicDraft);
    await record(s, 8);
    await s.learning.allowWeather(true);
    await s.learning.learnAgain(FaultFamily.cooling);
    expect(s.learning.learning!.main(FaultFamily.cooling).learnt, isFalse);
    expect(s.learning.learning!.main(FaultFamily.battery).learnt, isTrue);
    await s.learning.undoLearnAgain(FaultFamily.cooling);
    expect(s.learning.learning!.main(FaultFamily.cooling).learnt, isTrue);
  });

  test('each car has its own normal', () async {
    final s = await testServices();
    addTearDown(s.dispose);
    await s.session.addVehicle(civicDraft);
    await record(s, 8);
    await s.learning.allowWeather(true);
    final other = await s.session.addVehicle(civicDraft);
    await s.session.selectVehicle(other.id);
    expect(s.learning.learning, isNull);
    await s.learning.refresh();
    expect(s.learning.learning!.drives, 0);
  });
}
