import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../models/vehicle.dart';

/// Everything one trip export needs.
class TripExportData {
  final Trip trip;
  final Vehicle vehicle;
  final List<StoredSample> samples;
  final List<TripEvent> events;
  const TripExportData({
    required this.trip,
    required this.vehicle,
    required this.samples,
    required this.events,
  });
}

/// The two CSV files of a trip (format: docs/CSV_FORMAT.md).
/// - raw: one row per reading or event, for the ML side;
/// - 1 s grid: one row per second and one column per parameter, for Excel.
class TripCsv {
  static const rawHeader = [
    'kind',
    'time_utc',
    'time_ms',
    'requested_ms',
    'latency_ms',
    'name',
    'pid',
    'value',
    'unit',
    'quality',
    'ecu_source',
  ];

  /// A value older than this is left blank in the 1-second grid.
  static const stale = Duration(seconds: 5);

  static final Map<int, ObdParameter> _byPid = {
    for (final p in ObdParameter.values) p.pid: p,
  };

  static String _iso(DateTime t) => t.toUtc().toIso8601String();

  /// Up to 4 decimals, without trailing zeros: 800, 14.1, 3.9063.
  static String _num(num? v) {
    if (v == null) return '';
    if (v == v.roundToDouble()) return v.round().toString();
    var text = v.toStringAsFixed(4);
    text = text.replaceFirst(RegExp(r'0+$'), '');
    return text.endsWith('.') ? text.substring(0, text.length - 1) : text;
  }

  /// ASCII units, so Excel and pandas read them the same way.
  static String _unit(ObdParameter? p) =>
      p == null ? '' : p.unit.replaceAll('°C', 'degC');

  static String _name(int pid) =>
      _byPid[pid]?.name ??
      'pid_${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}';

  static String _pidText(int pid) =>
      pid < 0 ? 'ATRV' : pid.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// RFC 4180: quote a cell holding a comma, quote or line break.
  static String _cell(String value) {
    if (!RegExp(r'[,"\r\n]').hasMatch(value)) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static String _row(List<String> cells) => cells.map(_cell).join(',');

  static String _safe(String text) => text
      .trim()
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');

  /// `<car>_<yyyy-MM-dd>_<HHmm>` on the phone's clock when the trip was recorded.
  static String baseName(TripExportData data) {
    final local = data.trip.startedAt.toUtc().add(
      Duration(minutes: data.trip.tzOffsetMin),
    );
    String two(int v) => v.toString().padLeft(2, '0');
    final car = _safe(data.vehicle.name);
    return '${car.isEmpty ? 'car' : car}_${local.year}-${two(local.month)}-'
        '${two(local.day)}_${two(local.hour)}${two(local.minute)}';
  }

  /// Empty: not read. "none": read, no codes. Otherwise space-separated codes.
  static String _codeText(List<String>? codes) => codes == null
      ? ''
      : codes.isEmpty
      ? 'none'
      : codes.join(' ');

  static String raw(TripExportData data) {
    final trip = data.trip;
    final car = data.vehicle;
    final meta = <String, String>{
      'car': car.name,
      'make': car.make,
      'model': car.model,
      'year': '${car.year}',
      'transmission': car.transmission.name,
      'engine_cc': _num(car.engineCc),
      'vin': car.vin ?? '',
      'trip_id': trip.id,
      'started_utc': _iso(trip.startedAt),
      'ended_utc': trip.endedAt == null ? '' : _iso(trip.endedAt!),
      'tz_offset_min': '${trip.tzOffsetMin}',
      'end_reason': trip.endReason?.db ?? '',
      'tag': trip.tag.db,
      'mil_on': trip.milOn == null ? '' : (trip.milOn! ? '1' : '0'),
      'dtc_count': trip.dtcCount?.toString() ?? '',
      'stored_codes': _codeText(trip.storedCodes),
      'pending_codes': _codeText(trip.pendingCodes),
      'scan_utc': trip.scanAt == null ? '' : _iso(trip.scanAt!),
      'note': trip.note ?? '',
      'adapter': trip.adapterName ?? '',
      'adapter_identity': trip.adapterIdentity ?? '',
      'protocol': trip.protocol ?? '',
      'ecu': trip.ecuSource ?? '',
      'resting_voltage_v': _num(trip.restingVoltageV),
      'resting_voltage_utc': trip.restingVoltageAt == null
          ? ''
          : _iso(trip.restingVoltageAt!),
      'lat': _num(trip.location?.lat),
      'lon': _num(trip.location?.lon),
      'location_accuracy_m': _num(trip.location?.accuracyM),
      'distance_km': _num(trip.distanceKm),
      'app_version': trip.appVersion ?? '',
    };
    final out = StringBuffer();
    for (final entry in meta.entries) {
      final value = entry.value.replaceAll(RegExp(r'[\r\n]+'), ' ');
      out.writeln('# ${entry.key}: $value'.trimRight());
    }
    out.writeln(rawHeader.join(','));

    final rows = <(DateTime, int, List<String>)>[
      for (final s in data.samples)
        (
          s.receivedAt,
          0,
          [
            'sample',
            _iso(s.receivedAt),
            '${s.receivedAt.millisecondsSinceEpoch}',
            '${s.requestedAt.millisecondsSinceEpoch}',
            '${s.latencyMs}',
            _name(s.pid),
            _pidText(s.pid),
            _num(s.value),
            _unit(_byPid[s.pid]),
            s.quality.name,
            s.ecuSource ?? '',
          ],
        ),
      for (final e in data.events)
        (
          e.at,
          1,
          [
            'event',
            _iso(e.at),
            '${e.at.millisecondsSinceEpoch}',
            '',
            '',
            e.type.db,
            '',
            e.value ?? '',
            '',
            '',
            '',
          ],
        ),
    ];
    // Stable by time; a reading and an event at the same moment: reading first.
    final indexed = rows.indexed.toList()
      ..sort((a, b) {
        final byTime = a.$2.$1.compareTo(b.$2.$1);
        if (byTime != 0) return byTime;
        final byKind = a.$2.$2.compareTo(b.$2.$2);
        return byKind != 0 ? byKind : a.$1.compareTo(b.$1);
      });
    for (final (_, row) in indexed) {
      out.writeln(_row(row.$3));
    }
    return out.toString();
  }

  static String grid(TripExportData data) {
    final valid = data.samples.where((s) => s.isValid).toList()
      ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    final params = ObdParameter.values
        .where((p) => valid.any((s) => s.pid == p.pid))
        .toList();
    final out = StringBuffer()
      ..writeln(
        _row(['time_utc', 't_s', for (final p in params) p.name, 'ac']),
      );
    if (data.samples.isEmpty) return out.toString();

    final times = data.samples.map((s) => s.receivedAt).toList()..sort();
    final first = DateTime.fromMillisecondsSinceEpoch(
      times.first.millisecondsSinceEpoch ~/ 1000 * 1000,
      isUtc: true,
    );
    final last = times.last;
    final acEvents =
        data.events.where((e) => e.type == TripEventType.ac).toList()
          ..sort((a, b) => a.at.compareTo(b.at));

    // One cursor per parameter walks forward through its readings.
    final byParam = {
      for (final p in params)
        p: [
          for (final s in valid)
            if (s.pid == p.pid) s,
        ],
    };
    final cursor = {for (final p in params) p: -1};
    var acIndex = -1;

    for (
      var t = first, second = 0;
      !t.isAfter(last);
      t = t.add(const Duration(seconds: 1)), second++
    ) {
      final cells = <String>[_iso(t), '$second'];
      for (final p in params) {
        final list = byParam[p]!;
        var i = cursor[p]!;
        while (i + 1 < list.length && !list[i + 1].receivedAt.isAfter(t)) {
          i++;
        }
        cursor[p] = i;
        final fresh = i >= 0 && t.difference(list[i].receivedAt) < stale;
        cells.add(fresh ? list[i].value!.toStringAsFixed(p.decimals) : '');
      }
      while (acIndex + 1 < acEvents.length &&
          !acEvents[acIndex + 1].at.isAfter(t)) {
        acIndex++;
      }
      cells.add(
        acIndex < 0 ? 'unknown' : (acEvents[acIndex].value ?? 'unknown'),
      );
      out.writeln(_row(cells));
    }
    return out.toString();
  }
}
