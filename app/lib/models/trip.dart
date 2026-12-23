import 'obd.dart';

/// Why a trip ended. Stored as snake_case text.
enum TripEndReason {
  engineOff('engine_off'),
  adapterLost('adapter_lost'),
  user('user'),
  interrupted('interrupted');

  final String db;
  const TripEndReason(this.db);
  static TripEndReason fromDb(String value) =>
      values.firstWhere((r) => r.db == value);
}

/// How the trip may be used. `test` trips never reach the ML data.
enum TripTag {
  normal('normal'),
  knownFault('known_fault'),
  afterRepair('after_repair'),
  test('test');

  final String db;
  const TripTag(this.db);
  static TripTag fromDb(String value) =>
      values.firstWhere((t) => t.db == value);
}

/// Unknown until someone taps the toggle: a guessed AC label would corrupt the baseline.
enum AcState { unknown, on, off }

enum TripEventType {
  ac('ac'),
  gapStart('gap_start'),
  gapEnd('gap_end'),
  note('note'),

  /// The driving state changed; value = the state's id, time = its window start.
  state('state'),

  /// A passenger's check; value = `shown=<state>;actual=<state>`.
  label('label');

  final String db;
  const TripEventType(this.db);
  static TripEventType fromDb(String value) =>
      values.firstWhere((t) => t.db == value);
}

class TripLocation {
  final double lat;
  final double lon;
  final double? accuracyM;
  const TripLocation({required this.lat, required this.lon, this.accuracyM});
}

/// Everything known when a trip begins.
class TripStart {
  final String vehicleId;
  final String adapterName;
  final String? adapterIdentity;
  final String? protocol;
  final String? ecuSource;
  final List<int> supportedPids;
  final DateTime startedAt;
  final int tzOffsetMin;
  final double? restingVoltageV;
  final DateTime? restingVoltageAt;
  final String appVersion;

  const TripStart({
    required this.vehicleId,
    required this.adapterName,
    required this.supportedPids,
    required this.startedAt,
    required this.tzOffsetMin,
    required this.appVersion,
    this.adapterIdentity,
    this.protocol,
    this.ecuSource,
    this.restingVoltageV,
    this.restingVoltageAt,
  });
}

/// Codes are stored comma-separated; '' means "read, none".
List<String>? _codes(Object? text) => text == null
    ? null
    : [
        for (final code in (text as String).split(','))
          if (code.isNotEmpty) code,
      ];

DateTime? _time(Object? ms) => ms == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true);

class Trip {
  final String id;
  final String vehicleId;
  final String? adapterName;
  final String? adapterIdentity;
  final String? protocol;
  final String? ecuSource;
  final List<int> supportedPids;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int tzOffsetMin;
  final TripEndReason? endReason;
  final double? restingVoltageV;
  final DateTime? restingVoltageAt;
  final TripLocation? location;
  final double? distanceKm;
  final int sampleCount;
  final TripTag tag;
  final String? note;
  final String? appVersion;
  final int acEventCount;

  /// Engine light at the start of the trip; null when it was not read.
  final bool? milOn;
  final int? dtcCount;

  /// Stored and pending trouble codes; null when they could not be read.
  final List<String>? storedCodes;
  final List<String>? pendingCodes;
  final DateTime? scanAt;

  const Trip({
    required this.id,
    required this.vehicleId,
    required this.supportedPids,
    required this.startedAt,
    required this.tzOffsetMin,
    required this.sampleCount,
    required this.tag,
    this.adapterName,
    this.adapterIdentity,
    this.protocol,
    this.ecuSource,
    this.endedAt,
    this.endReason,
    this.restingVoltageV,
    this.restingVoltageAt,
    this.location,
    this.distanceKm,
    this.note,
    this.appVersion,
    this.acEventCount = 0,
    this.milOn,
    this.dtcCount,
    this.storedCodes,
    this.pendingCodes,
    this.scanAt,
  });

  /// The engine-light check ran (some parts may still be unknown).
  bool get scanned => scanAt != null;

  bool get isOpen => endedAt == null;
  Duration? get duration => endedAt?.difference(startedAt);

  /// Under a minute of engine running: kept, but left out of exports by default.
  bool get isShort {
    final length = duration;
    return length != null && length < const Duration(seconds: 60);
  }

  /// Start time on the phone's clock when the trip was recorded.
  DateTime get localStart =>
      startedAt.add(Duration(minutes: tzOffsetMin)).copyWith(isUtc: false);

  factory Trip.fromRow(Map<String, Object?> row) {
    final pids = (row['supported_pids'] as String?) ?? '';
    final lat = row['lat'] as num?;
    final lon = row['lon'] as num?;
    return Trip(
      id: row['id']! as String,
      vehicleId: row['vehicle_id']! as String,
      adapterName: row['adapter_name'] as String?,
      adapterIdentity: row['adapter_identity'] as String?,
      protocol: row['protocol'] as String?,
      ecuSource: row['ecu_source'] as String?,
      supportedPids: [
        for (final part in pids.split(','))
          if (part.isNotEmpty) int.parse(part),
      ],
      startedAt: _time(row['started_at'])!,
      endedAt: _time(row['ended_at']),
      tzOffsetMin: (row['tz_offset_min'] as int?) ?? 0,
      endReason: row['end_reason'] == null
          ? null
          : TripEndReason.fromDb(row['end_reason']! as String),
      restingVoltageV: (row['resting_voltage_v'] as num?)?.toDouble(),
      restingVoltageAt: _time(row['resting_voltage_at']),
      location: lat == null || lon == null
          ? null
          : TripLocation(
              lat: lat.toDouble(),
              lon: lon.toDouble(),
              accuracyM: (row['location_accuracy_m'] as num?)?.toDouble(),
            ),
      distanceKm: (row['distance_km'] as num?)?.toDouble(),
      sampleCount: (row['sample_count'] as int?) ?? 0,
      tag: TripTag.fromDb((row['tag'] as String?) ?? 'normal'),
      note: row['note'] as String?,
      appVersion: row['app_version'] as String?,
      acEventCount: (row['ac_events'] as int?) ?? 0,
      milOn: row['mil_on'] == null ? null : row['mil_on'] == 1,
      dtcCount: row['dtc_count'] as int?,
      storedCodes: _codes(row['stored_codes']),
      pendingCodes: _codes(row['pending_codes']),
      scanAt: _time(row['scan_at']),
    );
  }
}

class TripEvent {
  final DateTime at;
  final TripEventType type;
  final String? value;
  const TripEvent({required this.at, required this.type, this.value});
}

/// One stored reading. `pid` is -1 for the adapter's battery voltage (ATRV).
class StoredSample {
  final int pid;
  final double? value;
  final ObdSampleStatus quality;
  final DateTime requestedAt;
  final DateTime receivedAt;
  final int latencyMs;
  final String? ecuSource;

  const StoredSample({
    required this.pid,
    required this.value,
    required this.quality,
    required this.requestedAt,
    required this.receivedAt,
    required this.latencyMs,
    this.ecuSource,
  });

  bool get isValid => quality == ObdSampleStatus.valid && value != null;
}
