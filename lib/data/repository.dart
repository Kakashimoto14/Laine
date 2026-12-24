import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../engine/catalog.dart';
import '../engine/models.dart';
import '../engine/pattern_check.dart';
import '../engine/pregnancy_tools.dart';
import '../engine/reminders.dart';
import '../engine/rules.dart';
import 'database.dart';
import 'flo_importer.dart';

/// Everything the Today screen needs, read from the open vault in one pass.
class VaultSnapshot {
  const VaultSnapshot({
    this.mode = LifeMode.cycling,
    this.conditions = const {},
    this.confirmedGaps = const {},
    this.method = HormonalMethod.pill,
    this.packStart,
    this.kicks = const {},
    this.lmpDay,
    this.dusk = false,
    this.teenIntimacy = false,
    this.neutralNotifications = true,
    this.starts = const [],
    this.logs = const {},
    this.intimacy = const [],
    this.pills = const [],
    this.bbt = const [],
    this.lhPositive = const [],
    this.eggWhite = const [],
    this.reminders = const {},
    this.weights = const [],
    this.lossDay,
    this.customTags = const [],
    this.patternChecks = const {},
    this.contractions = const [],
    this.articles = const {},
    this.language = 'en',
    this.periRatings = const {},
    this.prenatalChecks = const {},
    this.packedFor,
  });

  /// Library bookmarks and reading progress, by article id: (bookmarked, progress 0–2).
  final Map<String, (bool, int)> articles;

  /// Persisted reader language ('en' or 'fil'), stored in Profiles.language.
  final String language;

  /// Persisted perimenopause score ratings (item -> 0..4), stored in Measurements.
  final Map<String, int> periRatings;

  /// Persisted prenatal checklist items, stored in Measurements.
  final Set<String> prenatalChecks;

  /// The cycle (by its first day) she has already packed pads for, stored in Measurements.
  /// A new period starts a new cycle, so the item unticks itself.
  final int? packedFor;

  final LifeMode mode;
  final Set<String> conditions;
  final Set<String> confirmedGaps;
  /// Hormonal method, used in [LifeMode.pill].
  final HormonalMethod method;

  /// First day of the pack, patch or ring round, or the day of the last shot.
  final int? packStart;

  /// Baby movements counted, by day.
  final Map<int, int> kicks;
  final int? lmpDay;
  final bool dusk;
  final bool teenIntimacy;
  final bool neutralNotifications;
  final List<int> starts;
  final Map<int, DayLog> logs;
  final List<IntimacyEntry> intimacy;
  final List<PillDay> pills;
  final List<BbtReading> bbt;
  final List<int> lhPositive;
  final List<int> eggWhite;

  /// Reminder settings (defaults fill any kind not stored yet).
  final Map<ReminderKind, ReminderSetting> reminders;

  /// Pregnancy weight log, oldest first: (day, kg).
  final List<(int, double)> weights;

  /// Day a pregnancy ended in loss (compassionate support mode), if any.
  final int? lossDay;

  /// Personal tracking tags (logged as symptom codes `tag:<name>`).
  final List<String> customTags;

  /// Saved Guided Symptom Pattern Check answers and doctor questions, by kind.
  final Map<PatternKind, SavedPatternCheck> patternChecks;
  final List<Contraction> contractions;

  /// Doctor questions from saved pattern checks (for the OB-GYN report).
  List<String> get patternQuestions => [for (final k in PatternKind.values) ...?patternChecks[k]?.questions];

  /// Within 12 weeks of a pregnancy loss: celebratory pregnancy content stays off.
  bool lossSupportOn(int today) => lossDay != null && today - lossDay! <= 84;

  /// After a loss and before her first period since: no cycle-phase or "late" content.
  bool lossRecovery(int today) => lossSupportOn(today) && starts.every((s) => s <= lossDay!);

  ReminderSetting reminder(ReminderKind k) =>
      reminders[k] ?? ReminderSetting(k, minuteOfDay: defaultReminderMinute[k]!);

  bool isBleeding(int day) => logs[day]?.bleeding ?? false;

  /// Intimacy entries on [day] (at most one per day is written by the logger).
  List<IntimacyEntry> intimacyOn(int day) => intimacy.where((x) => x.day == day).toList();

  /// Intimacy is hidden by default in First-periods (teen) mode.
  bool get showIntimacy => mode != LifeMode.teen || teenIntimacy;
}

class SavedPatternCheck {
  const SavedPatternCheck(this.kind, this.answers, this.questions, this.day);
  final PatternKind kind;
  final Map<String, bool> answers;
  final List<String> questions;
  final int day;
}

Set<String> _csv(String s) => s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toSet();

/// Reads and writes one vault. All writes are transactions so a crash never leaves
/// cycle starts out of step with logged bleeding.
class LaineRepository {
  LaineRepository(this.db);
  final LaineDatabase db;

  Future<ProfileRow> _profile() async {
    final row = await (db.select(db.profiles)..limit(1)).getSingleOrNull();
    if (row != null) return row;
    await db.into(db.profiles).insert(ProfilesCompanion.insert());
    return (db.select(db.profiles)..limit(1)).getSingle();
  }

  /// Just what cycle-start bookkeeping needs: the saved starts and which days are bleeding.
  /// Writes use this instead of a full [load], which reads every table.
  Future<_CycleView> _cycleView() async {
    final starts = await (db.select(db.cycles)..orderBy([(c) => OrderingTerm.asc(c.startDay)])).get();
    final bleeding = await (db.selectOnly(db.dayLogs)
          ..addColumns([db.dayLogs.day])
          ..where(db.dayLogs.flow.isIn([FlowLevel.light.name, FlowLevel.medium.name, FlowLevel.heavy.name])))
        .map((r) => r.read(db.dayLogs.day)!)
        .get();
    return _CycleView(starts.map((c) => c.startDay).toList(), bleeding.toSet());
  }

  Future<VaultSnapshot> load() async {
    final prof = await _profile();
    final dayRows = await db.select(db.dayLogs).get();
    final symptomRows = await db.select(db.symptomEntries).get();
    final measureRows = await db.select(db.measurements).get();
    final sexRows = await db.select(db.sexEntries).get();
    final cycleRows = await (db.select(db.cycles)..orderBy([(c) => OrderingTerm.asc(c.startDay)])).get();
    final reminderRows = await db.select(db.reminders).get();

    final symptoms = <int, List<String>>{};
    final details = <int, Map<String, SymptomDetail>>{};
    for (final s in symptomRows) {
      symptoms.putIfAbsent(s.day, () => []).add(s.symptomCode);
      final d = SymptomDetail(severity: s.severity, timeOfDay: s.timeOfDay, note: s.note);
      if (!d.isEmpty) details.putIfAbsent(s.day, () => {})[s.symptomCode] = d;
    }
    final m = <int, Map<String, MeasurementRow>>{};
    final weights = <(int, double)>[];
    final periRatings = <String, int>{};
    final prenatalChecks = <String>{};
    final kicks = <int, int>{};
    int? lossDay, packedFor;
    for (final r in measureRows) {
      if (r.type == 'weight') {
        if (r.value != null) weights.add((r.day, r.value!));
        continue;
      }
      if (r.type == 'loss') {
        lossDay = r.day;
        continue;
      }
      if (r.type == 'kicks') {
        if (r.value != null) kicks[r.day] = r.value!.round();
        continue;
      }
      if (r.type == 'packed') {
        packedFor = r.day;
        continue;
      }
      if (r.type == 'peri_score') {
        if (r.textValue != null && r.value != null) periRatings[r.textValue!] = r.value!.round().clamp(0, 4);
        continue;
      }
      if (r.type == 'prenatal_check') {
        if (r.textValue != null) prenatalChecks.add(r.textValue!);
        continue;
      }
      m.putIfAbsent(r.day, () => {})[r.type] = r;
    }
    weights.sort((a, b) => a.$1.compareTo(b.$1));
    final tagRows = await (db.select(db.customTags)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final checkRows = await db.select(db.patternChecks).get();
    final contractionRows = await (db.select(db.contractions)..orderBy([(t) => OrderingTerm.asc(t.startMs)])).get();
    final articleRows = await db.select(db.articleStates).get();

    final days = <int>{...dayRows.map((r) => r.day), ...symptoms.keys, ...m.keys};
    final byDay = {for (final r in dayRows) r.day: r};
    final logs = <int, DayLog>{};
    for (final d in days) {
      final r = byDay[d];
      final mm = m[d] ?? const {};
      logs[d] = DayLog(
        day: d,
        flow: flowFromName(r?.flow),
        flooding: r?.flooding ?? false,
        pain: r?.pain ?? 0,
        missedActivity: r?.missedActivity ?? false,
        moodWeight: r?.moodWeight,
        selfHarm: r?.selfHarm ?? false,
        symptoms: symptoms[d] ?? const [],
        details: details[d] ?? const {},
        bbt: mm['bbt']?.value,
        lh: mm['lh']?.textValue,
        mucus: mm['mucus']?.textValue,
        pill: mm['pill']?.textValue,
        discharge: r?.discharge,
        sleep: r?.sleep,
        note: r?.note,
      );
    }

    return VaultSnapshot(
      mode: lifeModeFromName(prof.lifeStage),
      conditions: _csv(prof.conditions),
      confirmedGaps: _csv(prof.confirmedGaps),
      method: hormonalMethodFromName(prof.contraceptionMethod),
      packStart: prof.packStartDay,
      kicks: kicks,
      lmpDay: prof.lmpDay,
      dusk: prof.theme == 'dusk',
      teenIntimacy: prof.teenIntimacy,
      neutralNotifications: prof.neutralNotifications,
      starts: cycleRows.map((c) => c.startDay).toList(),
      logs: logs,
      intimacy: [
        for (final x in sexRows)
          IntimacyEntry(
            day: x.day,
            protection: x.protection,
            pain: x.pain,
            bleeding: x.bleeding,
            libido: x.libido,
            comfort: _csv(x.comfort).toList(),
            methods: _csv(x.methods).toList(),
            satisfaction: x.satisfaction,
          ),
      ],
      pills: [
        for (final l in logs.values)
          if (l.pill != null) PillDay(day: l.day, missed: l.pill == 'missed'),
      ],
      bbt: [
        for (final l in logs.values)
          if (l.bbt != null) BbtReading(l.day, l.bbt!),
      ],
      lhPositive: [
        for (final l in logs.values)
          if (l.lh == 'positive') l.day,
      ],
      eggWhite: [
        for (final l in logs.values)
          if (l.mucus == 'egg-white') l.day,
      ],
      weights: weights,
      lossDay: lossDay,
      customTags: [for (final t in tagRows) t.name],
      patternChecks: {
        for (final r in checkRows)
          for (final k in PatternKind.values)
            if (k.name == r.kind)
              k: SavedPatternCheck(
                k,
                (jsonDecode(r.answers) as Map).map((key, v) => MapEntry(key as String, v == true)),
                [for (final q in jsonDecode(r.questions) as List) q as String],
                r.day,
              ),
      },
      articles: {for (final r in articleRows) r.articleId: (r.bookmarked, r.progress)},
      language: prof.language,
      periRatings: periRatings,
      prenatalChecks: prenatalChecks,
      packedFor: packedFor,
      contractions: [
        for (final r in contractionRows)
          Contraction(DateTime.fromMillisecondsSinceEpoch(r.startMs), r.endMs == null ? null : DateTime.fromMillisecondsSinceEpoch(r.endMs!)),
      ],
      reminders: {
        ...defaultReminders(),
        for (final r in reminderRows)
          for (final k in ReminderKind.values)
            if (k.name == r.kind) k: ReminderSetting(k, enabled: r.enabled, minuteOfDay: r.minuteOfDay),
      },
    );
  }

  /// Sets the flow for [day] and keeps cycle starts in step (same rules as the prototype).
  Future<void> setFlow(int day, FlowLevel flow) => db.transaction(() async {
        final snap = await _cycleView();
        final existing = await (db.select(db.dayLogs)..where((t) => t.day.equals(day))).getSingleOrNull();
        if (existing == null) {
          await db.into(db.dayLogs).insert(DayLogsCompanion.insert(day: day, flow: Value(flow.name)));
        } else {
          await (db.update(db.dayLogs)..where((t) => t.day.equals(day))).write(DayLogsCompanion(
            flow: Value(flow.name),
            updatedAt: Value(DateTime.now()),
            syncVersion: Value(existing.syncVersion + 1),
          ));
        }
        final bleeding = flow == FlowLevel.light || flow == FlowLevel.medium || flow == FlowLevel.heavy;
        bool isBleeding(int d) => d == day ? bleeding : snap.isBleeding(d);
        final next = fixStarts(snap.starts, isBleeding, day, bleeding);
        await _replaceStarts(next);
      });

  /// Saves everything the logger recorded for one day, replacing what was there, and keeps
  /// cycle starts in step with the day's bleeding. One transaction.
  Future<void> saveDay(DayEntry entry) => db.transaction(() async {
        final snap = await _cycleView();
        final l = entry.log;
        final day = l.day;
        final existing = await (db.select(db.dayLogs)..where((t) => t.day.equals(day))).getSingleOrNull();
        final row = DayLogsCompanion(
          flow: Value(l.flow.name),
          flooding: Value(l.flooding),
          pain: Value(l.pain),
          missedActivity: Value(l.missedActivity),
          moodWeight: Value(l.moodWeight),
          selfHarm: Value(l.selfHarm),
          discharge: Value(l.discharge),
          sleep: Value(l.sleep),
          note: Value(l.note),
          updatedAt: Value(DateTime.now()),
        );
        if (existing == null) {
          if (!l.isEmpty) await db.into(db.dayLogs).insert(row.copyWith(day: Value(day)));
        } else if (l.isEmpty) {
          await (db.delete(db.dayLogs)..where((t) => t.day.equals(day))).go();
        } else {
          await (db.update(db.dayLogs)..where((t) => t.day.equals(day)))
              .write(row.copyWith(syncVersion: Value(existing.syncVersion + 1)));
        }

        await (db.delete(db.symptomEntries)..where((t) => t.day.equals(day))).go();
        for (final s in l.symptoms.toSet()) {
          final d = l.details[s];
          await db.into(db.symptomEntries).insert(SymptomEntriesCompanion.insert(
                day: day,
                symptomCode: s,
                severity: Value(d?.severity),
                timeOfDay: Value(d?.timeOfDay),
                note: Value((d?.note ?? '').trim().isEmpty ? null : d!.note!.trim()),
              ));
        }

        await (db.delete(db.measurements)
              ..where((t) => t.day.equals(day) & t.type.isIn(const ['bbt', 'lh', 'mucus', 'pill'])))
            .go();
        Future<void> measure(String type, {double? value, String? text}) => db.into(db.measurements).insert(
              MeasurementsCompanion.insert(day: day, type: type, value: Value(value), textValue: Value(text)),
            );
        if (l.bbt != null) await measure('bbt', value: l.bbt);
        if (l.lh != null) await measure('lh', text: l.lh);
        if (l.mucus != null) await measure('mucus', text: l.mucus);
        if (l.pill != null) await measure('pill', text: l.pill);

        await (db.delete(db.sexEntries)..where((t) => t.day.equals(day))).go();
        final x = entry.intimacy;
        if (x != null) {
          await db.into(db.sexEntries).insert(SexEntriesCompanion.insert(
                day: day,
                protection: Value(x.protection),
                methods: Value(x.methods.join(',')),
                libido: Value(x.libido),
                comfort: Value(x.comfort.join(',')),
                satisfaction: Value(x.satisfaction),
                pain: Value(x.pain),
                bleeding: Value(x.bleeding),
              ));
        }

        bool isBleeding(int d) => d == day ? l.bleeding : snap.isBleeding(d);
        if (l.bleeding != snap.isBleeding(day)) {
          await _replaceStarts(fixStarts(snap.starts, isBleeding, day, l.bleeding));
        }
      });

  /// Calendar "Edit period dates": marks a day as a period day (medium flow) or clears it.
  Future<void> togglePeriodDay(int day) => db.transaction(() async {
        final snap = await _cycleView();
        final on = snap.isBleeding(day);
        final existing = await (db.select(db.dayLogs)..where((t) => t.day.equals(day))).getSingleOrNull();
        if (existing == null) {
          await db.into(db.dayLogs).insert(DayLogsCompanion.insert(day: day, flow: const Value('medium')));
        } else {
          await (db.update(db.dayLogs)..where((t) => t.day.equals(day))).write(DayLogsCompanion(
            flow: Value(on ? 'none' : 'medium'),
            flooding: on ? const Value(false) : const Value.absent(),
            updatedAt: Value(DateTime.now()),
            syncVersion: Value(existing.syncVersion + 1),
          ));
        }
        bool isBleeding(int d) => d == day ? !on : snap.isBleeding(d);
        await _replaceStarts(fixStarts(snap.starts, isBleeding, day, !on));
      });

  Future<void> _updateProfile(ProfilesCompanion Function(ProfileRow p) change) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id)))
        .write(change(p).copyWith(updatedAt: Value(DateTime.now())));
  }

  Future<void> setConditions(Set<String> conditions) =>
      _updateProfile((_) => ProfilesCompanion(conditions: Value(conditions.join(','))));

  Future<void> setTeenIntimacy(bool on) => _updateProfile((_) => ProfilesCompanion(teenIntimacy: Value(on)));

  Future<void> setNeutralNotifications(bool on) =>
      _updateProfile((_) => ProfilesCompanion(neutralNotifications: Value(on)));

  Future<void> setReminder(ReminderSetting s) => db.transaction(() async {
        final existing = await (db.select(db.reminders)..where((t) => t.kind.equals(s.kind.name))).getSingleOrNull();
        if (existing == null) {
          await db.into(db.reminders).insert(RemindersCompanion.insert(
                kind: s.kind.name,
                enabled: Value(s.enabled),
                minuteOfDay: Value(s.minuteOfDay),
              ));
        } else {
          await (db.update(db.reminders)..where((t) => t.kind.equals(s.kind.name))).write(RemindersCompanion(
            enabled: Value(s.enabled),
            minuteOfDay: Value(s.minuteOfDay),
            updatedAt: Value(DateTime.now()),
            syncVersion: Value(existing.syncVersion + 1),
          ));
        }
      });

  // ---- Encrypted backup snapshot ------------------------------------------

  static const int snapshotSchema = 6;

  /// Everything in this vault as plain JSON-ready maps (for the encrypted .laine backup).
  Future<Map<String, Object?>> exportVault() async {
    Future<List<Map<String, dynamic>>> rows<T extends Table, D extends DataClass>(TableInfo<T, D> t) async =>
        (await db.select(t).get()).map((r) => r.toJson()).toList();
    return {
      'schema': snapshotSchema,
      'tables': {
        'profiles': await rows(db.profiles),
        'day_logs': await rows(db.dayLogs),
        'symptom_entries': await rows(db.symptomEntries),
        'sex_entries': await rows(db.sexEntries),
        'measurements': await rows(db.measurements),
        'medications': await rows(db.medications),
        'cycles': await rows(db.cycles),
        'predictions': await rows(db.predictions),
        'reminders': await rows(db.reminders),
        'pattern_checks': await rows(db.patternChecks),
        'contractions': await rows(db.contractions),
        'custom_tags': await rows(db.customTags),
        'article_states': await rows(db.articleStates),
      },
    };
  }

  /// Replaces this vault's contents with [snapshot]. Every row is parsed before anything is
  /// deleted, and the swap is one transaction, so a bad snapshot never changes current data.
  Future<void> importVault(Map<String, Object?> snapshot) async {
    final schema = (snapshot['schema'] as num?)?.toInt() ?? 0;
    if (schema < 1 || schema > snapshotSchema) throw const FormatException('Unsupported backup schema');
    final t = (snapshot['tables'] as Map).cast<String, Object?>();
    List<Map<String, dynamic>> list(String k) =>
        ((t[k] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final profiles = list('profiles').map(ProfileRow.fromJson).toList();
    final dayLogs = list('day_logs').map(DayLogRow.fromJson).toList();
    final symptoms = list('symptom_entries').map(SymptomEntryRow.fromJson).toList();
    final sex = list('sex_entries').map(SexEntryRow.fromJson).toList();
    final measures = list('measurements').map(MeasurementRow.fromJson).toList();
    final meds = list('medications').map(MedicationRow.fromJson).toList();
    final cycles = list('cycles').map(CycleRow.fromJson).toList();
    final preds = list('predictions').map(PredictionRow.fromJson).toList();
    final rems = list('reminders').map(ReminderRow.fromJson).toList();
    final checks = list('pattern_checks').map(PatternCheckRow.fromJson).toList();
    final contractions = list('contractions').map(ContractionRow.fromJson).toList();
    final tags = list('custom_tags').map(CustomTagRow.fromJson).toList();
    final articleStates = list('article_states').map(ArticleStateRow.fromJson).toList();
    if (profiles.isEmpty) throw const FormatException('Backup has no profile');

    await db.transaction(() async {
      for (final table in <TableInfo<Table, DataClass>>[
        db.profiles, db.dayLogs, db.symptomEntries, db.sexEntries, db.measurements, //
        db.medications, db.cycles, db.predictions, db.reminders, db.patternChecks, db.contractions, db.customTags, db.articleStates,
      ]) {
        await db.delete(table).go();
      }
      await db.batch((b) {
        b.insertAll(db.profiles, profiles);
        b.insertAll(db.dayLogs, dayLogs);
        b.insertAll(db.symptomEntries, symptoms);
        b.insertAll(db.sexEntries, sex);
        b.insertAll(db.measurements, measures);
        b.insertAll(db.medications, meds);
        b.insertAll(db.cycles, cycles);
        b.insertAll(db.predictions, preds);
        b.insertAll(db.reminders, rems);
        b.insertAll(db.patternChecks, checks);
        b.insertAll(db.contractions, contractions);
        b.insertAll(db.customTags, tags);
        b.insertAll(db.articleStates, articleStates);
      });
    });
  }

  /// The active cipher reported by SQLite3MultipleCiphers (e.g. "chacha20"), or null if none.
  /// Saves imported history (Flo file or quick-tap) in one transaction; any error rolls it all
  /// back. Laine's own entries always win: Flo only fills empty days, adds missing symptoms,
  /// and adds period starts that are not within a week of one already logged.
  Future<ImportResult> importHistory(HistoryImport plan) => db.transaction(() async {
        final snap = await load();
        final existingDayRows = {for (final r in await db.select(db.dayLogs).get()) r.day};
        var newDays = 0, merged = 0;
        for (final d in plan.days.values) {
          final existing = snap.logs[d.day];
          final note = d.notes.isEmpty ? null : 'From Flo: ${d.notes.join(' · ')}';
          if (!existingDayRows.contains(d.day)) {
            await db.into(db.dayLogs).insert(DayLogsCompanion.insert(
                  day: d.day,
                  flow: Value(d.flow.name),
                  discharge: Value(d.discharge),
                  note: Value(note),
                ));
            existingDayRows.add(d.day);
            if (existing == null) {
              newDays++;
            } else {
              merged++;
            }
          } else {
            await (db.update(db.dayLogs)..where((t) => t.day.equals(d.day))).write(DayLogsCompanion(
              flow: (existing == null || existing.flow == FlowLevel.none) && d.flow != FlowLevel.none ? Value(d.flow.name) : const Value.absent(),
              discharge: existing?.discharge == null && d.discharge != null ? Value(d.discharge) : const Value.absent(),
              note: (existing?.note == null || existing!.note!.trim().isEmpty) && note != null ? Value(note) : const Value.absent(),
              updatedAt: Value(DateTime.now()),
            ));
            merged++;
          }
          final have = existing?.symptoms.toSet() ?? const <String>{};
          for (final s in d.symptoms.difference(have)) {
            await db.into(db.symptomEntries).insert(SymptomEntriesCompanion.insert(day: d.day, symptomCode: s));
          }
          Future<void> measure(String type, {double? value, String? text}) => db.into(db.measurements).insert(
                MeasurementsCompanion.insert(day: d.day, type: type, value: Value(value), textValue: Value(text)),
              );
          if (d.bbt != null && existing?.bbt == null) await measure('bbt', value: d.bbt);
          if (d.lh != null && existing?.lh == null) await measure('lh', text: d.lh);
          if (d.mucus != null && existing?.mucus == null) await measure('mucus', text: d.mucus);
          if (d.hasSex && !snap.intimacy.any((x) => x.day == d.day)) {
            await db.into(db.sexEntries).insert(SexEntriesCompanion.insert(
                  day: d.day,
                  protection: Value(d.protection),
                  libido: Value(d.libido),
                ));
          }
        }
        final starts = [...snap.starts];
        var added = 0, dup = 0;
        var moved = false;
        for (final p in plan.periods) {
          final near = starts.where((s) => (s - p.lo).abs() <= 7).firstOrNull;
          if (near != null) {
            dup++;
            // Flo saw this period start a little earlier, on days Laine had no entry for: move the start back.
            final earlier = p.lo < near &&
                [for (var d = p.lo; d < near; d++) d].every((d) => snap.logs[d] == null && (plan.days[d]?.flow.index ?? 0) >= FlowLevel.light.index);
            if (earlier) {
              starts
                ..remove(near)
                ..add(p.lo);
              moved = true;
            }
          } else {
            starts.add(p.lo);
            added++;
          }
        }
        if (added > 0 || moved) await _replaceStarts(starts..sort());
        return ImportResult(newDays: newDays, mergedDays: merged, newPeriods: added, duplicatePeriods: dup);
      });

  // ---- Pregnancy tools, loss support, tags, pattern checks ----------------------------

  Future<void> logWeight(int day, double kg) => db.transaction(() async {
        await (db.delete(db.measurements)..where((t) => t.day.equals(day) & t.type.equals('weight'))).go();
        await db.into(db.measurements).insert(MeasurementsCompanion.insert(day: day, type: 'weight', value: Value(kg)));
      });

  Future<void> deleteWeight(int day) =>
      (db.delete(db.measurements)..where((t) => t.day.equals(day) & t.type.equals('weight'))).go();

  Future<void> setPeriRating(String item, int value, int day) => db.transaction(() async {
        await (db.delete(db.measurements)..where((t) => t.type.equals('peri_score') & t.textValue.equals(item))).go();
        await db.into(db.measurements).insert(
              MeasurementsCompanion.insert(day: day, type: 'peri_score', textValue: Value(item), value: Value(value.toDouble())),
            );
      });

  Future<void> togglePrenatalCheck(String item, bool done, int day) => db.transaction(() async {
        await (db.delete(db.measurements)..where((t) => t.type.equals('prenatal_check') & t.textValue.equals(item))).go();
        if (done) {
          await db.into(db.measurements).insert(
                MeasurementsCompanion.insert(day: day, type: 'prenatal_check', textValue: Value(item), value: const Value(1)),
              );
        }
      });

  Future<void> setPacked(int cycleStart, bool done) => db.transaction(() async {
        await (db.delete(db.measurements)..where((t) => t.type.equals('packed'))).go();
        if (done) await db.into(db.measurements).insert(MeasurementsCompanion.insert(day: cycleStart, type: 'packed', value: const Value(1)));
      });

  /// Baby movements counted on [day]. Zero removes the entry.
  Future<void> setKicks(int day, int count) => db.transaction(() async {
        await (db.delete(db.measurements)..where((t) => t.type.equals('kicks') & t.day.equals(day))).go();
        if (count > 0) await db.into(db.measurements).insert(MeasurementsCompanion.insert(day: day, type: 'kicks', value: Value(count.toDouble())));
      });

  Future<void> addContraction(DateTime start, DateTime end) => db
      .into(db.contractions)
      .insert(ContractionsCompanion.insert(startMs: start.millisecondsSinceEpoch, endMs: Value(end.millisecondsSinceEpoch)));

  Future<void> clearContractions() => db.delete(db.contractions).go();

  /// Ends a pregnancy. A birth switches to After birth. A loss leaves pregnancy mode at once
  /// (cycle tracking, with predictions restarting from the next period) and records the day
  /// so Laine shows gentle recovery and grief support instead of any baby content.
  Future<void> endPregnancy({required bool loss, required int today}) => db.transaction(() async {
        final p = await _profile();
        await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
          lifeStage: Value(loss ? LifeMode.cycling.name : LifeMode.postpartum.name),
          lmpDay: const Value(null),
          updatedAt: Value(DateTime.now()),
        ));
        if (loss) {
          await (db.delete(db.measurements)..where((t) => t.type.equals('loss'))).go();
          await db.into(db.measurements).insert(MeasurementsCompanion.insert(day: today, type: 'loss'));
        }
        await db.delete(db.contractions).go();
      });

  Future<void> addTag(String name, int day) =>
      db.into(db.customTags).insert(CustomTagsCompanion.insert(name: name, createdDay: day), mode: InsertMode.insertOrIgnore);

  Future<void> deleteTag(String name) => db.transaction(() async {
        await (db.delete(db.customTags)..where((t) => t.name.equals(name))).go();
        await (db.delete(db.symptomEntries)..where((t) => t.symptomCode.equals('tag:$name'))).go();
      });

  /// Keeps only the latest answers per kind.
  Future<void> savePatternCheck(PatternKind kind, Map<String, bool> answers, List<String> questions, int day) =>
      db.transaction(() async {
        await (db.delete(db.patternChecks)..where((t) => t.kind.equals(kind.name))).go();
        await db.into(db.patternChecks).insert(PatternChecksCompanion.insert(
              kind: kind.name,
              answers: jsonEncode(answers),
              questions: jsonEncode(questions),
              day: day,
            ));
      });

  /// Saves a library bookmark or reading progress. Progress only moves forward.
  Future<void> setArticleState(String id, {bool? bookmarked, int? progress, required int day}) => db.transaction(() async {
        final cur = await (db.select(db.articleStates)..where((t) => t.articleId.equals(id))).getSingleOrNull();
        await db.into(db.articleStates).insertOnConflictUpdate(ArticleStatesCompanion.insert(
              articleId: id,
              bookmarked: Value(bookmarked ?? cur?.bookmarked ?? false),
              progress: Value(math.max(progress ?? 0, cur?.progress ?? 0)),
              updatedDay: day,
            ));
      });

  // ---- Partner Mode link (real vault only) --------------------------------------------

  Future<PartnerLinkRow?> partnerLink() => (db.select(db.partnerLinks)..limit(1)).getSingleOrNull();

  Future<void> setPartnerLink(PartnerLinksCompanion row) => db.transaction(() async {
        await db.delete(db.partnerLinks).go();
        await db.into(db.partnerLinks).insert(row);
      });

  Future<void> updatePartnerLink(PartnerLinksCompanion change) => db.update(db.partnerLinks).write(change);

  Future<void> clearPartnerLink() => db.delete(db.partnerLinks).go();

  Future<String?> cipherName() async {
    final rows = await db.customSelect('PRAGMA cipher;').get();
    if (rows.isEmpty) return null;
    final v = rows.first.data.values.first;
    return v?.toString();
  }

  /// "Yes, add it": records a missed period start inside a long gap.
  Future<void> addStart(int day) => db.transaction(() async {
        final snap = await _cycleView();
        await _replaceStarts({...snap.starts, day}.toList()..sort());
      });

  /// "No, it was a long cycle": keeps the gap in the average from now on.
  Future<void> confirmGap(String key) => db.transaction(() async {
        final p = await _profile();
        final gaps = {..._csv(p.confirmedGaps), key};
        await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
          confirmedGaps: Value(gaps.join(',')),
          updatedAt: Value(DateTime.now()),
        ));
      });

  Future<void> setLifeStage(LifeMode mode, {int? lmpDay, int? packStart}) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
      lifeStage: Value(mode.name),
      lmpDay: lmpDay != null ? Value(lmpDay) : const Value.absent(),
      packStartDay: packStart != null ? Value(packStart) : const Value.absent(),
      updatedAt: Value(DateTime.now()),
    ));
  }

  /// The hormonal method and the day its current round (or shot) began. Null clears the day.
  Future<void> setHormonalMethod(HormonalMethod method, int? since) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
      contraceptionMethod: Value(method.name),
      packStartDay: Value(since),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> setDusk(bool dusk) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
      theme: Value(dusk ? 'dusk' : 'dawn'),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> setLanguage(String lang) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
      language: Value(lang == 'fil' ? 'fil' : 'en'),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> _replaceStarts(List<int> starts) async {
    await db.delete(db.cycles).go();
    final sorted = [...starts]..sort();
    for (var i = 0; i < sorted.length; i++) {
      await db.into(db.cycles).insert(CyclesCompanion.insert(
        startDay: sorted[i],
        length: i + 1 < sorted.length ? Value(sorted[i + 1] - sorted[i]) : const Value.absent(),
      ));
    }
  }

  /// Replaces the vault's cycle data with a realistic six-cycle history, for demos and testing.
  /// Your profile settings are kept.
  Future<void> loadSampleHistory(int today) => db.transaction(() async {
        await db.delete(db.dayLogs).go();
        await db.delete(db.symptomEntries).go();
        await db.delete(db.measurements).go();
        await db.delete(db.sexEntries).go();
        await db.delete(db.cycles).go();

        const lengths = [28, 30, 27, 29, 31, 28];
        var start = today - 12 - lengths.fold<int>(0, (a, b) => a + b);
        final starts = <int>[start];
        for (final l in lengths) {
          start += l;
          starts.add(start);
        }
        const flows = [FlowLevel.medium, FlowLevel.heavy, FlowLevel.medium, FlowLevel.light, FlowLevel.spotting];
        // Day offset from the start of a period: what tends to be logged then (code, severity).
        // Regular enough for Insights to find patterns, mild enough not to raise a health flag.
        const usual = <int, List<(String, int?)>>{
          0: [('Cramps', 2), ('Fatigue', 1)],
          1: [('Cramps', 1), ('Back pain', 1)],
          2: [('Fatigue', 1)],
          6: [('Calm', null)],
          8: [('Energetic', null)],
          9: [('Energetic', null), ('Exercise', null)],
          10: [('Happy', null)],
          12: [('Happy', null)],
          15: [('Calm', null)],
          18: [('Calm', null)],
          -5: [('Cravings', null)],
          -3: [('Bloating', 1), ('Cravings', null)],
          -2: [('Bloating', 2), ('Irritable', 1)],
          -1: [('Irritable', 1)],
        };
        for (final s in starts) {
          for (final MapEntry(key: offset, value: symptoms) in usual.entries) {
            final day = s + offset;
            if (day > today) continue;
            await db.into(db.dayLogs).insert(DayLogsCompanion.insert(
              day: day,
              flow: Value(offset >= 0 && offset < flows.length ? flows[offset].name : 'none'),
              pain: Value(offset == 0 ? 4 : (offset == 1 ? 2 : 0)),
              moodWeight: Value(offset < 0 && offset > -4 ? 1 : 0),
            ));
            for (final (code, severity) in symptoms) {
              await db.into(db.symptomEntries).insert(
                    SymptomEntriesCompanion.insert(day: day, symptomCode: code, severity: Value(severity)),
                  );
            }
          }
          for (var i = 3; i < flows.length; i++) {
            await db.into(db.dayLogs).insert(DayLogsCompanion.insert(day: s + i, flow: Value(flows[i].name)));
          }
        }
        await _replaceStarts(starts);
      });
}

/// Cycle starts plus the set of bleeding days, read cheaply for write bookkeeping.
class _CycleView {
  const _CycleView(this.starts, this.bleedingDays);
  final List<int> starts;
  final Set<int> bleedingDays;
  bool isBleeding(int day) => bleedingDays.contains(day);
}
