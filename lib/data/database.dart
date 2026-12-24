import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'database.g.dart';

/// Every row carries an id, timestamps and a sync version so future E2EE sync can merge
/// changes from two phones (blueprint Section 2.4).
mixin SyncColumns on Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get syncVersion => integer().withDefault(const Constant(0))();
}

/// Life stage, contraception, conditions and preferences. Birth year only, never a full birthday.
@DataClassName('ProfileRow')
class Profiles extends Table with SyncColumns {
  TextColumn get lifeStage => text().withDefault(const Constant('cycling'))();
  IntColumn get birthYear => integer().nullable()();
  TextColumn get contraceptionMethod => text().nullable()();

  /// Comma-separated condition codes, e.g. "pcos,endo".
  TextColumn get conditions => text().withDefault(const Constant(''))();
  TextColumn get language => text().withDefault(const Constant('en'))();

  /// 'dawn' or 'dusk'.
  TextColumn get theme => text().withDefault(const Constant('dawn'))();
  IntColumn get packStartDay => integer().nullable()();
  IntColumn get lmpDay => integer().nullable()();
  BoolColumn get teenIntimacy => boolean().withDefault(const Constant(false))();

  /// Comma-separated gap keys ("from-to") the user confirmed as real long cycles.
  TextColumn get confirmedGaps => text().withDefault(const Constant(''))();
  BoolColumn get disguise => boolean().withDefault(const Constant(false))();
  BoolColumn get neutralNotifications => boolean().withDefault(const Constant(true))();
}

/// One row per logged day.
@DataClassName('DayLogRow')
class DayLogs extends Table with SyncColumns {
  IntColumn get day => integer().unique()();

  /// none, spotting, light, medium, heavy
  TextColumn get flow => text().withDefault(const Constant('none'))();
  BoolColumn get flooding => boolean().withDefault(const Constant(false))();
  IntColumn get pain => integer().withDefault(const Constant(0))();
  BoolColumn get missedActivity => boolean().withDefault(const Constant(false))();

  /// 0–4 mood weight for the PMDD diary (0 None … 4 Very heavy).
  IntColumn get moodWeight => integer().nullable()();
  BoolColumn get selfHarm => boolean().withDefault(const Constant(false))();
  TextColumn get discharge => text().nullable()();
  TextColumn get sleep => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// Symptom codes from the fixed catalogue, so the doctor report and patterns work.
@DataClassName('SymptomEntryRow')
class SymptomEntries extends Table with SyncColumns {
  IntColumn get day => integer()();
  TextColumn get symptomCode => text()();

  /// 1 mild, 2 moderate, 3 severe (v6 starts using it; older rows stay null).
  IntColumn get severity => integer().nullable()();

  /// v6: when it happened ('morning', 'afternoon', 'evening', 'night', 'all day').
  TextColumn get timeOfDay => text().nullable()();

  /// v6: a short private note about this symptom.
  TextColumn get note => text().nullable()();
}

/// Private intimacy entries. Hidden in First-periods mode unless turned on.
@DataClassName('SexEntryRow')
class SexEntries extends Table with SyncColumns {
  IntColumn get day => integer()();

  /// protected, unprotected, unsure
  TextColumn get protection => text().nullable()();

  /// Comma-separated methods, e.g. "Condom,Pill".
  TextColumn get methods => text().withDefault(const Constant(''))();
  TextColumn get libido => text().nullable()();
  TextColumn get comfort => text().withDefault(const Constant(''))();
  TextColumn get satisfaction => text().nullable()();
  BoolColumn get pain => boolean().withDefault(const Constant(false))();
  BoolColumn get bleeding => boolean().withDefault(const Constant(false))();
}

/// BBT, LH test, mucus, pill status, pregnancy test, weight, heart rate. Wearable imports land here.
@DataClassName('MeasurementRow')
class Measurements extends Table with SyncColumns {
  IntColumn get day => integer()();

  /// bbt, lh, mucus, pill, pregnancy_test, weight, heart_rate
  TextColumn get type => text()();
  RealColumn get value => real().nullable()();
  TextColumn get textValue => text().nullable()();

  /// manual, healthkit, health_connect
  TextColumn get source => text().withDefault(const Constant('manual'))();
}

/// Medication schedules that drive reminders.
@DataClassName('MedicationRow')
class Medications extends Table with SyncColumns {
  TextColumn get name => text()();

  /// pill, patch, ring, shot, iron, painkiller
  TextColumn get type => text()();
  TextColumn get schedule => text().withDefault(const Constant(''))();
  TextColumn get takenLog => text().withDefault(const Constant(''))();
}

/// Period starts and computed cycle facts (editable).
@DataClassName('CycleRow')
class Cycles extends Table with SyncColumns {
  IntColumn get startDay => integer().unique()();
  IntColumn get endDay => integer().nullable()();
  IntColumn get length => integer().nullable()();
  IntColumn get ovulationEstimate => integer().nullable()();
  TextColumn get confirmedBy => text().nullable()();
}

/// Stored predictions, kept to measure Laine's own accuracy.
@DataClassName('PredictionRow')
class Predictions extends Table with SyncColumns {
  IntColumn get cycleStartDay => integer()();
  IntColumn get nextStartLow => integer()();
  IntColumn get nextStartHigh => integer()();
  TextColumn get confidence => text()();
  IntColumn get fertileLow => integer().nullable()();
  IntColumn get fertileHigh => integer().nullable()();
  TextColumn get modelVersion => text()();
}

/// Append-only, encrypted operation log prepared for future E2EE sync (HLC-ordered, per field).
@DataClassName('SyncOpRow')
class SyncOps extends Table with SyncColumns {
  TextColumn get targetTable => text()();
  IntColumn get rowRef => integer()();
  TextColumn get field => text()();
  BlobColumn get valueCipher => blob().nullable()();
  TextColumn get hlc => text()();
  TextColumn get deviceId => text()();
}

/// Local reminders (schema v2). Times are minutes after midnight, local time.
@DataClassName('ReminderRow')
class Reminders extends Table with SyncColumns {
  /// 'pill', 'period' or 'checkin'.
  TextColumn get kind => text().unique()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
  IntColumn get minuteOfDay => integer().withDefault(const Constant(1200))();
}

/// Her Partner Mode link (schema v3, real vault only; at most one row). The room key and write
/// token are not stored here: they live in Keystore-backed secure storage. [dirty] queues an
/// update made offline so it is pushed when the connection returns.
@DataClassName('PartnerLinkRow')
class PartnerLinks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get roomId => text()();
  IntColumn get linkedAt => integer()();
  IntColumn get lastSyncAt => integer().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(true))();

  /// JSON of PartnerScopes.
  TextColumn get scopes => text().withDefault(const Constant('{}'))();
  TextColumn get careSignal => text().nullable()();
  IntColumn get careDay => integer().nullable()();
}

/// Guided Symptom Pattern Check answers (schema v4): the latest result per kind.
@DataClassName('PatternCheckRow')
class PatternChecks extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// pcos, endo, pmdd or heavy.
  TextColumn get kind => text().unique()();

  /// JSON {questionId: true/false}.
  TextColumn get answers => text()();

  /// JSON list of doctor questions to add to the report (empty when nothing stands out).
  TextColumn get questions => text()();
  IntColumn get day => integer()();
}

/// Contraction timer entries (schema v4), local time in milliseconds.
@DataClassName('ContractionRow')
class Contractions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer().nullable()();
}

/// Personal tracking tags (schema v4). Logged per day as symptom codes `tag:<name>`.
@DataClassName('CustomTagRow')
class CustomTags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  IntColumn get createdDay => integer()();
}

/// Library bookmarks and reading progress (v5), per article id.
@DataClassName('ArticleStateRow')
class ArticleStates extends Table {
  TextColumn get articleId => text()();
  BoolColumn get bookmarked => boolean().withDefault(const Constant(false))();

  /// 0 not opened, 1 started, 2 finished.
  IntColumn get progress => integer().withDefault(const Constant(0))();
  IntColumn get updatedDay => integer()();

  @override
  Set<Column> get primaryKey => {articleId};
}

@DriftDatabase(tables: [
  Profiles,
  DayLogs,
  SymptomEntries,
  SexEntries,
  Measurements,
  Medications,
  Cycles,
  Predictions,
  SyncOps,
  Reminders,
  PartnerLinks,
  PatternChecks,
  Contractions,
  CustomTags,
  ArticleStates,
])
class LaineDatabase extends _$LaineDatabase {
  LaineDatabase(super.e);

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
          await into(profiles).insert(ProfilesCompanion.insert());
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(reminders);
          if (from < 3) await m.createTable(partnerLinks);
          if (from < 4) {
            await m.createTable(patternChecks);
            await m.createTable(contractions);
            await m.createTable(customTags);
          }
          if (from < 5) await m.createTable(articleStates);
          if (from < 6) {
            // Non-destructive: existing symptom rows keep their codes and days; new columns are null.
            await m.addColumn(symptomEntries, symptomEntries.timeOfDay);
            await m.addColumn(symptomEntries, symptomEntries.note);
          }
          // v7: indexes only. No table or row changes.
          if (from < 7) await _createIndexes();
        },
      );

  /// Indexes for the per-day lookups and deletes that every save does. `IF NOT EXISTS` keeps
  /// this safe to run on any vault. day_logs.day and cycles.start_day are already unique.
  Future<void> _createIndexes() async {
    for (final sql in const [
      'CREATE INDEX IF NOT EXISTS idx_symptom_entries_day ON symptom_entries (day)',
      'CREATE INDEX IF NOT EXISTS idx_symptom_entries_code ON symptom_entries (symptom_code)',
      'CREATE INDEX IF NOT EXISTS idx_sex_entries_day ON sex_entries (day)',
      'CREATE INDEX IF NOT EXISTS idx_measurements_day_type ON measurements (day, type)',
      'CREATE INDEX IF NOT EXISTS idx_measurements_type ON measurements (type)',
      'CREATE INDEX IF NOT EXISTS idx_day_logs_flow ON day_logs (flow)',
    ]) {
      await customStatement(sql);
    }
  }
}

/// Thrown when the bundled SQLite does not provide SQLite3MultipleCiphers.
class CipherUnavailableError extends StateError {
  CipherUnavailableError()
      : super('SQLite3MultipleCiphers is not available. Laine refuses to open an unencrypted database.');
}

/// A throwaway database in memory, for "Look around with sample data". It never touches the disk
/// or the keystore, and must only ever hold generated sample entries.
LaineDatabase openSampleDatabase() => LaineDatabase(NativeDatabase.memory());

/// Opens [file] as an encrypted database on a background isolate.
///
/// The cipher is verified with `PRAGMA cipher;` before `PRAGMA key` is applied, so a build that
/// accidentally ships plain SQLite can never create or read an unencrypted vault. [keyHex] is a
/// random 256-bit key (64 hex characters) from the platform keystore.
LaineDatabase openEncryptedDatabase(File file, String keyHex) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex)) {
    throw ArgumentError('Database key must be 64 lowercase hex characters.');
  }
  return LaineDatabase(NativeDatabase.createInBackground(
    file,
    setup: (raw) {
      final cipher = raw.select('PRAGMA cipher;');
      if (cipher.isEmpty) throw CipherUnavailableError();
      raw.execute("PRAGMA key = '$keyHex';");
      // Fails immediately on a wrong key instead of on the first app query.
      raw.select('SELECT count(*) FROM sqlite_master;');
      // Overwrite deleted row pages immediately so cleared notes/symptoms do not linger in freelist.
      raw.execute('PRAGMA secure_delete = ON;');
      raw.execute('PRAGMA foreign_keys = ON;');
    },
  ));
}
