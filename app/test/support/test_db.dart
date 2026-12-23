import 'package:pulsedrive/services/storage/pulse_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A fresh in-memory PulseDrive database. The no-isolate factory runs SQLite
/// calls in this isolate, so it also works inside `testWidgets` fake time.
Future<Database> openTestDb() {
  sqfliteFfiInit();
  return PulseDatabase.open(
    path: inMemoryDatabasePath,
    factory: databaseFactoryFfiNoIsolate,
    singleInstance: false,
  );
}
