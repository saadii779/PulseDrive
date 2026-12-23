import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/driving/driving_state.dart';
import 'package:pulsedrive/services/health/baseline.dart';
import 'package:pulsedrive/services/health/checks.dart';
import 'package:pulsedrive/services/health/condition_model.dart';
import 'package:pulsedrive/services/health/drive_measures.dart';
import 'package:pulsedrive/services/health/drive_window.dart';

/// The phone learns by itself, so it must learn what the laptop pipeline learns.
/// The fixture comes from ml/tests/make_baseline_fixture.py.
void main() {
  final json =
      jsonDecode(
            File('../ml/tests/fixtures/baseline_cases.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  Matcher near(Object? v) =>
      v == null ? isNull : closeTo((v as num).toDouble(), 1e-6);

  test('windows match training, with errors, gaps and AC taps', () {
    final raw = json['raw'] as Map<String, dynamic>;
    DateTime at(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
    final samples = [
      for (final s in raw['samples'] as List)
        StoredSample(
          pid: ObdParameter.values.byName((s as List)[1] as String).pid,
          value: (s[2] as num?)?.toDouble(),
          quality: ObdSampleStatus.values.byName(s[3] as String),
          requestedAt: at(s[0]),
          receivedAt: at(s[0]),
          latencyMs: 0,
        ),
    ];
    final events = [
      for (final e in raw['events'] as List)
        TripEvent(
          at: at((e as List)[0]),
          type: TripEventType.fromDb(e[1] as String),
          value: e[2] as String?,
        ),
    ];
    final windows = buildWindows(samples, events);
    final expected = raw['windows'] as List;
    final names = (raw['columns'] as List).cast<String>();
    expect(windows.length, expected.length);
    for (var i = 0; i < windows.length; i++) {
      final w = windows[i], e = expected[i] as Map<String, dynamic>;
      final why = 'window $i';
      expect(w.start.millisecondsSinceEpoch, e['start'], reason: why);
      for (var j = 0; j < names.length; j++) {
        expect(
          w[Signal.values.byName(names[j])],
          near((e['values'] as List)[j]),
          reason: '$why ${names[j]}',
        );
      }
      expect(w[Signal.maf], isNull);
      expect(w.ac.name, e['ac'], reason: why);
      expect(w.running, e['running'], reason: why);
      expect(w.closedLoop, e['closed'] == null ? isNull : e['closed'] == 1);
      expect(w.sinceStart, near(e['since']), reason: why);
      expect(w.ambient, near(e['ambient']), reason: why);
      expect(w.state.id, e['state'], reason: why);
      final again = DriveWindow.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as List,
      );
      expect(again.toJson(), w.toJson());
    }
  });

  final columns = (json['columns'] as List).cast<String>();
  final all = <TripWindow>[];
  final trips = json['trips'] as List;
  final byTrip = <String, List<DriveWindow>>{};
  for (final t in trips.cast<Map<String, dynamic>>()) {
    for (final row in (t['windows'] as List).cast<List<dynamic>>()) {
      final values = List<double?>.filled(Signal.values.length, null);
      for (var j = 0; j < columns.length; j++) {
        values[Signal.values.byName(columns[j]).index] = (row[j + 1] as num?)
            ?.toDouble();
      }
      final rest = row.sublist(columns.length + 1);
      final window = DriveWindow(
        start: DateTime.fromMillisecondsSinceEpoch(
          (t['start'] as int) + (row[0] as int) * 1000,
          isUtc: true,
        ),
        values: values,
        ac: AcState.values.byName(rest[0] as String),
        closedLoop: rest[1] == null ? null : rest[1] == 1,
        running: rest[2] as bool,
        sinceStart: (rest[3] as num?)?.toDouble(),
        ambient: (rest[4] as num?)?.toDouble(),
        state: DrivingState.fromId(rest[5] as String)!,
      );
      all.add((
        tripId: t['id'] as String,
        day: t['day'] as String,
        window: window,
      ));
      (byTrip[t['id'] as String] ??= []).add(window);
    }
  }

  test('distance and fuel use match training', () {
    for (final t in trips.cast<Map<String, dynamic>>()) {
      expect(windowKm(byTrip[t['id']]!), near(t['km']));
      expect(litresPer100Km(byTrip[t['id']]!), near(t['l_per_100km']));
    }
  });

  for (final check in Check.values.where((c) => c.perWindow)) {
    test('${check.name}: models, choice and scores match training', () {
      final target =
          (json['targets'] as Map<String, dynamic>)[check.name]
              as Map<String, dynamic>;
      final used = [
        for (final w in all)
          if (check.uses(w.window, closedLoopKnown: true)) w,
      ];
      expect(used.length, target['windows']);
      final windows = [for (final w in used) w.window];

      final models = target['models'] as Map<String, dynamic>;
      for (final model in [
        RidgeModel.fit(windows, (w) => check.actual(w)!, check.features),
        CellMedianModel.fit(windows, (w) => check.actual(w)!),
      ]) {
        final expected = models[model.name] as Map<String, dynamic>;
        _same(model.toJson(), expected['json']);
        final predicted = expected['predicted'] as List;
        for (var i = 0; i < predicted.length; i++) {
          expect(model.predict(windows[i * 25]), near(predicted[i]));
        }
      }

      final base = Baseline.learn(check, used)!;
      expect(base.model.name, target['winner']);
      for (final MapEntry(:key, :value) in (target['mae'] as Map).entries) {
        expect(base.mae[key], closeTo((value as num).toDouble(), 6e-5));
      }
      expect(base.sigma, near(target['sigma']));
      expect(base.limitZ, near(target['threshold_k']));
      expect(base.cellCounts, target['cell_counts']);
      final range = target['ambient_range'] as List?;
      expect(base.ambientRange?.$1, near(range?[0]));
      expect(base.ambientRange?.$2, near(range?[1]));
      expect(windows.where((w) => !base.knows(w)).length, target['unsure']);
      final z = target['z'] as List;
      for (var i = 0; i < z.length; i++) {
        expect(base.z(windows[i * 25]), closeTo((z[i] as num).toDouble(), 1e-5));
      }
    });
  }

  test('robust spread and limit match training', () {
    final s = json['stats'] as Map<String, dynamic>;
    final values = [for (final v in s['values'] as List) (v as num).toDouble()];
    expect(robustSigma(values), near(s['robust_sigma']));
    expect(calibrateLimit(values), near(s['calibrate']));
  });
}

void _same(Object? a, Object? b) {
  if (b is Map) {
    expect((a! as Map).keys.toSet(), b.keys.toSet());
    for (final k in b.keys) {
      _same((a as Map)[k], b[k]);
    }
  } else if (b is List) {
    expect((a! as List).length, b.length);
    for (var i = 0; i < b.length; i++) {
      _same((a as List)[i], b[i]);
    }
  } else if (b is num) {
    expect(a, closeTo(b.toDouble(), 1e-6));
  } else {
    expect(a, b);
  }
}
