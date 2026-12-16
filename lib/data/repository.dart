import 'package:drift/drift.dart';

import '../engine/models.dart';
import '../engine/rules.dart';
import 'database.dart';

/// Everything the Today screen needs, read from the open vault in one pass.
class VaultSnapshot {
  const VaultSnapshot({
    this.mode = LifeMode.cycling,
    this.conditions = const {},
    this.confirmedGaps = const {},
    this.packStart,
    this.lmpDay,
    this.dusk = false,
    this.teenIntimacy = false,
    this.starts = const [],
    this.logs = const {},
    this.intimacy = const [],
    this.pills = const [],
    this.bbt = const [],
    this.lhPositive = const [],
    this.eggWhite = const [],
  });

  final LifeMode mode;
  final Set<String> conditions;
  final Set<String> confirmedGaps;
  final int? packStart;
  final int? lmpDay;
  final bool dusk;
  final bool teenIntimacy;
  final List<int> starts;
  final Map<int, DayLog> logs;
  final List<IntimacyEntry> intimacy;
  final List<PillDay> pills;
  final List<BbtReading> bbt;
  final List<int> lhPositive;
  final List<int> eggWhite;

  bool isBleeding(int day) => logs[day]?.bleeding ?? false;

  /// Intimacy is hidden by default in First-periods (teen) mode.
  bool get showIntimacy => mode != LifeMode.teen || teenIntimacy;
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

  Future<VaultSnapshot> load() async {
    final prof = await _profile();
    final dayRows = await db.select(db.dayLogs).get();
    final symptomRows = await db.select(db.symptomEntries).get();
    final measureRows = await db.select(db.measurements).get();
    final sexRows = await db.select(db.sexEntries).get();
    final cycleRows = await (db.select(db.cycles)..orderBy([(c) => OrderingTerm.asc(c.startDay)])).get();

    final symptoms = <int, List<String>>{};
    for (final s in symptomRows) {
      symptoms.putIfAbsent(s.day, () => []).add(s.symptomCode);
    }
    final m = <int, Map<String, MeasurementRow>>{};
    for (final r in measureRows) {
      m.putIfAbsent(r.day, () => {})[r.type] = r;
    }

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
        bbt: mm['bbt']?.value,
        lh: mm['lh']?.textValue,
        mucus: mm['mucus']?.textValue,
        pill: mm['pill']?.textValue,
      );
    }

    return VaultSnapshot(
      mode: lifeModeFromName(prof.lifeStage),
      conditions: _csv(prof.conditions),
      confirmedGaps: _csv(prof.confirmedGaps),
      packStart: prof.packStartDay,
      lmpDay: prof.lmpDay,
      dusk: prof.theme == 'dusk',
      teenIntimacy: prof.teenIntimacy,
      starts: cycleRows.map((c) => c.startDay).toList(),
      logs: logs,
      intimacy: [
        for (final x in sexRows) IntimacyEntry(day: x.day, protection: x.protection, pain: x.pain, bleeding: x.bleeding),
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
    );
  }

  /// Sets the flow for [day] and keeps cycle starts in step (same rules as the prototype).
  Future<void> setFlow(int day, FlowLevel flow) => db.transaction(() async {
        final snap = await load();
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

  /// "Yes, add it": records a missed period start inside a long gap.
  Future<void> addStart(int day) => db.transaction(() async {
        final snap = await load();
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

  Future<void> setDusk(bool dusk) async {
    final p = await _profile();
    await (db.update(db.profiles)..where((t) => t.id.equals(p.id))).write(ProfilesCompanion(
      theme: Value(dusk ? 'dusk' : 'dawn'),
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
        for (final s in starts) {
          for (var i = 0; i < flows.length; i++) {
            await db.into(db.dayLogs).insert(DayLogsCompanion.insert(
              day: s + i,
              flow: Value(flows[i].name),
              pain: Value(i < 2 ? 5 : 1),
            ));
          }
          await db.into(db.symptomEntries).insert(SymptomEntriesCompanion.insert(day: s, symptomCode: 'Cramps'));
          await db.into(db.symptomEntries).insert(SymptomEntriesCompanion.insert(day: s + 1, symptomCode: 'Cramps'));
          await db.into(db.symptomEntries).insert(SymptomEntriesCompanion.insert(day: s - 2, symptomCode: 'Bloating'));
        }
        await _replaceStarts(starts);
      });
}
