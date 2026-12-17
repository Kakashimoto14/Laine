/// The logger catalogue (v2.4): every tile the "+" logger shows, and the conversion between a
/// day's stored data and the set of picked tiles. Pure Dart; the UI maps [LogTile.icon] keys
/// to vector icons.
library;

import 'models.dart';

enum LogCategory { flow, sex, mood, sym, dis, body }

enum CatTone { rose, mauve, peach, sage }

class CategoryInfo {
  const CategoryInfo(this.id, this.name, this.title, this.tone);
  final LogCategory id;
  final String name;
  final String title;
  final CatTone tone;
}

const List<CategoryInfo> logCategories = [
  CategoryInfo(LogCategory.flow, 'Flow', 'Menstrual flow', CatTone.rose),
  CategoryInfo(LogCategory.sex, 'Intimacy', 'Sex & intimacy', CatTone.mauve),
  CategoryInfo(LogCategory.mood, 'Mood', 'Mood & mind', CatTone.peach),
  CategoryInfo(LogCategory.sym, 'Symptoms', 'Physical symptoms', CatTone.sage),
  CategoryInfo(LogCategory.dis, 'Discharge', 'Vaginal discharge', CatTone.sage),
  CategoryInfo(LogCategory.body, 'Body & Meds', 'Measurements & meds', CatTone.sage),
];

class LogTile {
  const LogTile(this.id, this.label, this.icon, {this.group, this.mucus, this.hint, this.section});

  /// Stable id: "flow:medium", "sym:Cramps", "prot:protected", "dis:Egg-white" …
  final String id;
  final String label;

  /// Icon key, mapped to a vector icon by the UI.
  final String icon;

  /// Tiles in one group are mutually exclusive (one flow, one protection, …).
  final String? group;
  final String? mucus;
  final String? hint;

  /// Symptom section for the "Show all" list (Body, Mood or Life).
  final String? section;
}

const List<LogTile> flowTiles = [
  LogTile('flow:light', 'Light', 'drop', group: 'flow'),
  LogTile('flow:medium', 'Medium', 'drop2', group: 'flow'),
  LogTile('flow:heavy', 'Heavy', 'drop3', group: 'flow'),
  LogTile('flow:spotting', 'Spotting', 'spot', group: 'flow'),
  LogTile('sym:Clots', 'Clots', 'clot'),
  LogTile('flooding', 'Flooding', 'flood', hint: 'Soaking a pad or tampon in 2 hours or less'),
];

const List<LogTile> sexTiles = [
  LogTile('prot:protected', 'Protected', 'shield', group: 'prot'),
  LogTile('prot:unprotected', 'Unprotected', 'shieldOff', group: 'prot'),
  LogTile('prot:unsure', 'Not sure', 'question', group: 'prot'),
  LogTile('lib:High', 'High desire', 'desireUp', group: 'lib'),
  LogTile('lib:Low', 'Low desire', 'desireDown', group: 'lib'),
  LogTile('com:Connected', 'Connected', 'link'),
  LogTile('com:Relaxed', 'Relaxed', 'leaf'),
  LogTile('com:Tender', 'Tender', 'sparkle'),
  LogTile('sexpain', 'Pain during sex', 'zap'),
  LogTile('sexbleed', 'Bleeding after sex', 'dropDot'),
];

const List<String> contraceptionMethods = [
  'Condom', 'Pill', 'IUD', 'Implant', 'Injectable', 'Withdrawal', 'Emergency contraception', 'None', //
];
const List<String> moreFeelings = ['Anxious', 'Playful', 'Tired'];
const List<String> satisfactionLevels = ['Not great', 'Okay', 'Good', 'Wonderful'];

const List<LogTile> moodTiles = [
  LogTile('sym:Calm', 'Calm', 'calm'),
  LogTile('sym:Happy', 'Happy', 'smile'),
  LogTile('sym:Energetic', 'Energetic', 'bolt'),
  LogTile('sym:Sensitive', 'Sensitive', 'feather'),
  LogTile('sym:Anxious', 'Anxious', 'spiral'),
  LogTile('sym:Irritable', 'Irritable', 'frown'),
  LogTile('sym:Low mood', 'Low mood', 'cloud'),
  LogTile('selfharm', 'Self-harm thoughts', 'buoy', hint: 'We will show people you can talk to right away'),
];

/// Every symptom Laine can record, by section (66). With the 6 discharge types: 72.
const Map<String, List<String>> symptomsBySection = {
  'Body': [
    'Cramps', 'Back pain', 'Headache', 'Migraine', 'Breast tenderness', 'Bloating', 'Nausea', 'Diarrhea', //
    'Constipation', 'Acne', 'Fatigue', 'Dizziness', 'Joint pain', 'Pelvic pain', 'Pain when peeing',
    'Pain with bowel movements', 'Leg pain', 'Tender belly', 'Sore muscles', 'Ovulation pain', 'Hot flashes',
    'Night sweats', 'Chills', 'Cravings', 'More appetite', 'Less appetite', 'Trouble sleeping', 'Oversleeping',
    'Hair loss', 'Extra hair growth', 'Weight change', 'Heart racing', 'Vaginal dryness', 'Vaginal itching',
    'Unusual odor', 'Spotting between periods', 'Clots', 'Heavy flow at night', 'Pelvic pressure',
    'Frequent peeing',
  ],
  'Mood': [
    'Calm', 'Happy', 'Energetic', 'Confident', 'Focused', 'Sensitive', 'Irritable', 'Anxious', 'Sad', //
    'Low mood', 'Mood swings', 'Angry', 'Overwhelmed', 'Tearful', 'Brain fog', 'Low motivation', 'Lonely',
    'Restless', 'Numb', 'Hopeless',
  ],
  'Life': ['Stress', 'Travel', 'Illness', 'Alcohol', 'Exercise', 'Poor sleep', 'Took medicine', 'Missed school or work'],
};

/// One plain line per symptom, shown when she adds details. Describes the feeling only.
const Map<String, String> symptomDescriptions = {
  'Cramps': 'Aching or squeezing pain low in the belly',
  'Back pain': 'Ache in the lower back',
  'Headache': 'Pain or pressure in the head',
  'Migraine': 'Severe headache, often with light sensitivity or nausea',
  'Breast tenderness': 'Sore, heavy or swollen breasts',
  'Bloating': 'Full, swollen or gassy belly',
  'Nausea': 'Feeling like you might throw up',
  'Diarrhea': 'Loose or frequent stools',
  'Constipation': 'Hard or infrequent stools',
  'Acne': 'Spots or breakouts',
  'Fatigue': 'Tired even after rest',
  'Dizziness': 'Lightheaded or unsteady',
  'Joint pain': 'Aching joints',
  'Pelvic pain': 'Pain low in the pelvis, outside a normal cramp',
  'Pain when peeing': 'Burning or pain while urinating',
  'Pain with bowel movements': 'Pain when you poo',
  'Leg pain': 'Aching legs, often with cramps',
  'Tender belly': 'Belly sore to touch',
  'Sore muscles': 'Achy muscles',
  'Ovulation pain': 'One-sided twinge mid-cycle',
  'Hot flashes': 'Sudden heat in the face or body',
  'Night sweats': 'Sweating at night that wakes you',
  'Chills': 'Feeling cold or shivery',
  'Cravings': 'Strong urge for certain foods',
  'More appetite': 'Hungrier than usual',
  'Less appetite': 'Less hungry than usual',
  'Trouble sleeping': 'Hard to fall or stay asleep',
  'Oversleeping': 'Sleeping much more than usual',
  'Hair loss': 'More hair shedding or thinning',
  'Extra hair growth': 'New hair on face, chest or belly',
  'Weight change': 'Weight going up or down without trying',
  'Heart racing': 'Fast or pounding heartbeat',
  'Vaginal dryness': 'Dry or uncomfortable vagina',
  'Vaginal itching': 'Itch around the vagina',
  'Unusual odor': 'A new or strong smell',
  'Spotting between periods': 'Light bleeding outside your period',
  'Clots': 'Jelly-like lumps in period blood',
  'Heavy flow at night': 'Changing pads or tampons overnight',
  'Pelvic pressure': 'Heaviness or fullness low in the pelvis',
  'Frequent peeing': 'Needing to pee more often than usual',
  'Calm': 'Settled and at ease',
  'Happy': 'In a good mood',
  'Energetic': 'Full of energy',
  'Confident': 'Sure of yourself',
  'Focused': 'Clear-headed and on task',
  'Sensitive': 'Easily moved or hurt',
  'Irritable': 'Easily annoyed',
  'Anxious': 'Worried or on edge',
  'Sad': 'Down or blue',
  'Low mood': 'Flat or low most of the day',
  'Mood swings': 'Moods changing quickly',
  'Angry': 'Cross or short-tempered',
  'Overwhelmed': 'Too much to handle',
  'Tearful': 'Crying easily',
  'Brain fog': 'Hard to think clearly',
  'Low motivation': 'Hard to get going',
  'Lonely': 'Feeling alone',
  'Restless': 'Hard to sit still',
  'Numb': 'Feeling flat or empty',
  'Hopeless': 'Feeling things will not get better',
  'Stress': 'Under pressure',
  'Travel': 'Away from home or time zones',
  'Illness': 'Sick with a cold or other illness',
  'Alcohol': 'Had alcohol',
  'Exercise': 'Worked out or moved a lot',
  'Poor sleep': 'Slept badly',
  'Took medicine': 'Took any medicine today',
  'Missed school or work': 'Stayed home because of symptoms',
};

const List<LogTile> pinnedSymptomTiles = [
  LogTile('sym:Cramps', 'Cramps', 'cramp'),
  LogTile('sym:Headache', 'Headache', 'head'),
  LogTile('sym:Bloating', 'Bloating', 'bloat'),
  LogTile('sym:Fatigue', 'Fatigue', 'battery'),
  LogTile('sym:Back pain', 'Backache', 'spine'),
  LogTile('sym:Acne', 'Acne', 'dots'),
  LogTile('sym:Breast tenderness', 'Tender breasts', 'two'),
  LogTile('sym:Nausea', 'Nausea', 'swirl'),
  LogTile('sym:Hot flashes', 'Hot flashes', 'flash'),
  LogTile('sym:Trouble sleeping', 'Poor sleep', 'sleep'),
  LogTile('sym:Migraine', 'Migraine', 'head'),
  LogTile('sym:Pelvic pain', 'Pelvic pain', 'cramp'),
];

const Map<String, String> _iconOfSymptom = {
  'Breast tenderness': 'two', 'Back pain': 'spine', 'Trouble sleeping': 'sleep', 'Low mood': 'cloud', //
  'Mood swings': 'spiral', 'Sad': 'cloud', 'Tearful': 'drop', 'Cravings': 'flame', 'Joint pain': 'spine',
  'Diarrhea': 'swirl', 'Constipation': 'bloat', 'Dizziness': 'swirl', 'Night sweats': 'thermo', 'Brain fog': 'cloud',
  'Overwhelmed': 'spiral', 'Angry': 'frown', 'Leg pain': 'spine', 'Sore muscles': 'spine', 'Tender belly': 'cramp',
  'Ovulation pain': 'zap', 'Chills': 'thermo', 'More appetite': 'food', 'Less appetite': 'food',
  'Oversleeping': 'sleep', 'Hair loss': 'hair', 'Extra hair growth': 'hair', 'Weight change': 'scale',
  'Heart racing': 'heartbeat', 'Vaginal dryness': 'dry', 'Vaginal itching': 'alert', 'Unusual odor': 'alert',
  'Spotting between periods': 'spot', 'Heavy flow at night': 'drop3', 'Pain when peeing': 'zap',
  'Pain with bowel movements': 'zap', 'Confident': 'smile', 'Focused': 'bolt', 'Low motivation': 'battery',
  'Lonely': 'cloud', 'Restless': 'spiral', 'Numb': 'cloud', 'Hopeless': 'cloud', 'Stress': 'spiral',
  'Travel': 'travel', 'Illness': 'thermo', 'Alcohol': 'glass', 'Exercise': 'run', 'Poor sleep': 'sleep',
  'Took medicine': 'pill', 'Missed school or work': 'calendar',
};

final Set<String> _pinnedOrMood = {
  ...pinnedSymptomTiles.map((t) => t.id.substring(4)),
  ...moodTiles.where((t) => t.id.startsWith('sym:')).map((t) => t.id.substring(4)),
};

/// The symptoms behind "Show all", in catalogue order (pinned, mood tiles and Clots appear elsewhere).
final List<LogTile> allSymptomTiles = [
  for (final e in symptomsBySection.entries)
    for (final s in e.value)
      if (!_pinnedOrMood.contains(s) && s != 'Clots')
        LogTile('sym:$s', s, _iconOfSymptom[s] ?? (e.key == 'Mood' ? 'calm' : e.key == 'Life' ? 'layers' : 'heartbeat'),
            section: e.key),
];

const List<LogTile> dischargeTiles = [
  LogTile('dis:Dry', 'Dry', 'dry', group: 'dis', mucus: 'dry'),
  LogTile('dis:Sticky', 'Sticky', 'sticky', group: 'dis', mucus: 'sticky'),
  LogTile('dis:Creamy', 'Creamy', 'creamy', group: 'dis', mucus: 'creamy'),
  LogTile('dis:Watery', 'Watery', 'drop', group: 'dis', mucus: 'watery'),
  LogTile('dis:Egg-white', 'Egg-white', 'eggwhite', group: 'dis', mucus: 'egg-white', hint: 'A sign ovulation may be close'),
  LogTile('dis:Unusual or itchy', 'Unusual or itchy', 'alert', group: 'dis'),
];

const List<LogTile> bodyTiles = [
  LogTile('lh:positive', 'LH positive', 'stripPlus', group: 'lh'),
  LogTile('lh:negative', 'LH negative', 'stripMinus', group: 'lh'),
  LogTile('pill:taken', 'Pill taken', 'pill', group: 'pill'),
  LogTile('pill:missed', 'Missed pill', 'pillX', group: 'pill'),
];

const List<String> sleepOptions = ['Under 6 h', '6 to 8 h', 'Over 8 h'];

/// Total searchable entries: 66 symptoms + 6 discharge types.
final int symptomCount =
    symptomsBySection.values.fold<int>(0, (a, b) => a + b.length) + dischargeTiles.length;

final List<LogTile> allTiles = [
  ...flowTiles,
  ...sexTiles,
  ...moodTiles,
  ...pinnedSymptomTiles,
  ...allSymptomTiles,
  ...dischargeTiles,
  ...bodyTiles,
];

final Map<String, LogTile> tileById = {for (final t in allTiles) t.id: t};

/// Icon key for a stored symptom name (used by calendar chips and pattern cards).
/// Custom tags are stored as symptom codes `tag:<name>`; this is the name she typed.
bool isCustomTag(String s) => s.startsWith('tag:');
String symptomLabel(String s) => isCustomTag(s) ? s.substring(4) : s;

String iconForSymptom(String s) => isCustomTag(s)
    ? 'tag'
    : _iconOfSymptom[s] ?? tileById['sym:$s']?.icon ?? (symptomsBySection['Mood']!.contains(s) ? 'calm' : 'heartbeat');

bool isSexTile(String id) =>
    id.startsWith('prot:') || id.startsWith('lib:') || id.startsWith('com:') || id.startsWith('sex');

CatTone toneOfTile(String id) {
  if (id.startsWith('flow:') || id == 'flooding' || id == 'sym:Clots') return CatTone.rose;
  if (isSexTile(id)) return CatTone.mauve;
  if (id == 'selfharm' || moodTiles.any((m) => m.id == id)) return CatTone.peach;
  final s = id.startsWith('sym:') ? id.substring(4) : null;
  if (s != null && symptomsBySection['Mood']!.contains(s)) return CatTone.peach;
  return CatTone.sage;
}

// ---------------------------------------------------------------------------
// Draft: what the logger edits, and how it maps to stored data
// ---------------------------------------------------------------------------

class LogExtras {
  const LogExtras({
    this.moodWeight,
    this.pain = 0,
    this.missedActivity = false,
    this.bbt,
    this.sleep,
    this.note,
    this.methods = const [],
    this.feelings = const [],
    this.satisfaction,
    this.details = const {},
  });

  /// Severity, time of day and note per symptom code (without the "sym:" prefix).
  final Map<String, SymptomDetail> details;
  final int? moodWeight;
  final int pain;
  final bool missedActivity;
  final double? bbt;
  final String? sleep;
  final String? note;
  final List<String> methods;
  final List<String> feelings;
  final String? satisfaction;

  LogExtras copyWith({
    Object? moodWeight = _keep,
    int? pain,
    bool? missedActivity,
    Object? bbt = _keep,
    Object? sleep = _keep,
    Object? note = _keep,
    List<String>? methods,
    List<String>? feelings,
    Object? satisfaction = _keep,
    Map<String, SymptomDetail>? details,
  }) =>
      LogExtras(
        moodWeight: identical(moodWeight, _keep) ? this.moodWeight : moodWeight as int?,
        pain: pain ?? this.pain,
        missedActivity: missedActivity ?? this.missedActivity,
        bbt: identical(bbt, _keep) ? this.bbt : bbt as double?,
        sleep: identical(sleep, _keep) ? this.sleep : sleep as String?,
        note: identical(note, _keep) ? this.note : note as String?,
        methods: methods ?? this.methods,
        feelings: feelings ?? this.feelings,
        satisfaction: identical(satisfaction, _keep) ? this.satisfaction : satisfaction as String?,
        details: details ?? this.details,
      );
}

const Object _keep = Object();

class LogDraft {
  const LogDraft(this.picked, this.extras);
  final Set<String> picked;
  final LogExtras extras;

  /// Items shown as "N selected". A mood weight of 0 (None) is not a logged item.
  int get count =>
      picked.length +
      ((extras.moodWeight ?? 0) >= 1 ? 1 : 0) +
      (extras.bbt != null ? 1 : 0) +
      (extras.sleep != null ? 1 : 0) +
      ((extras.note ?? '').trim().isNotEmpty ? 1 : 0) +
      (extras.pain > 0 ? 1 : 0) +
      extras.methods.length;

  bool get hasSex => picked.any(isSexTile) || extras.methods.isNotEmpty;

  /// Toggles a tile, keeping groups exclusive. Flooding implies heavy flow.
  LogDraft toggle(LogTile t) {
    final p = {...picked};
    if (p.contains(t.id)) {
      p.remove(t.id);
    } else {
      if (t.group != null) p.removeWhere((k) => tileById[k]?.group == t.group);
      p.add(t.id);
      if (t.id == 'flooding') {
        p.removeWhere((k) => k.startsWith('flow:'));
        p.add('flow:heavy');
      }
    }
    return LogDraft(p, extras);
  }

  LogDraft withExtras(LogExtras e) => LogDraft(picked, e);
}

/// One day's data, read from or written to the vault.
class DayEntry {
  const DayEntry(this.log, this.intimacy);
  final DayLog log;
  final IntimacyEntry? intimacy;
}

LogDraft draftFrom(DayLog? log, IntimacyEntry? intim) {
  final p = <String>{};
  if (log != null) {
    if (log.flow != FlowLevel.none) p.add('flow:${log.flow.name}');
    if (log.flooding) p.add('flooding');
    for (final s in log.symptoms) {
      p.add('sym:$s');
    }
    if (log.selfHarm) p.add('selfharm');
    if (log.discharge != null) p.add('dis:${log.discharge}');
    if (log.lh != null) p.add('lh:${log.lh}');
    if (log.pill != null) p.add('pill:${log.pill == 'missed' ? 'missed' : 'taken'}');
  }
  if (intim != null) {
    if (intim.protection != null) p.add('prot:${intim.protection}');
    if (intim.libido != null) p.add('lib:${intim.libido}');
    for (final c in intim.comfort.where((c) => !moreFeelings.contains(c))) {
      p.add('com:$c');
    }
    if (intim.pain) p.add('sexpain');
    if (intim.bleeding) p.add('sexbleed');
  }
  return LogDraft(
    p,
    LogExtras(
      moodWeight: log?.moodWeight,
      pain: log?.pain ?? 0,
      missedActivity: log?.missedActivity ?? false,
      bbt: log?.bbt,
      sleep: log?.sleep,
      note: log?.note,
      methods: intim?.methods ?? const [],
      feelings: intim?.comfort.where(moreFeelings.contains).toList() ?? const [],
      satisfaction: intim?.satisfaction,
      details: log?.details ?? const {},
    ),
  );
}

DayEntry entryFrom(LogDraft d, int day, {bool allowIntimacy = true}) {
  final p = d.picked;
  final e = d.extras;
  String? pick(String prefix) {
    for (final k in p) {
      if (k.startsWith(prefix)) return k.substring(prefix.length);
    }
    return null;
  }

  final flooding = p.contains('flooding');
  final flowName = flooding ? 'heavy' : pick('flow:');
  final dis = pick('dis:');
  final log = DayLog(
    day: day,
    flow: flowName == null ? FlowLevel.none : flowFromName(flowName),
    flooding: flooding,
    symptoms: [for (final k in p) if (k.startsWith('sym:')) k.substring(4)],
    selfHarm: p.contains('selfharm'),
    discharge: dis,
    mucus: dis == null ? null : tileById['dis:$dis']?.mucus,
    lh: pick('lh:'),
    pill: pick('pill:'),
    moodWeight: e.moodWeight,
    pain: e.pain,
    missedActivity: e.pain > 0 && e.missedActivity,
    bbt: e.bbt,
    sleep: e.sleep,
    note: (e.note ?? '').trim().isEmpty ? null : e.note!.trim(),
    // Details only for symptoms still picked: unticking a symptom deletes its details too.
    details: {
      for (final k in p)
        if (k.startsWith('sym:') && !(e.details[k.substring(4)]?.isEmpty ?? true)) k.substring(4): e.details[k.substring(4)]!,
    },
  );
  IntimacyEntry? intim;
  if (allowIntimacy && d.hasSex) {
    intim = IntimacyEntry(
      day: day,
      protection: pick('prot:'),
      libido: pick('lib:'),
      comfort: [
        for (final k in p)
          if (k.startsWith('com:')) k.substring(4),
        ...e.feelings,
      ],
      methods: e.methods,
      satisfaction: e.satisfaction,
      pain: p.contains('sexpain'),
      bleeding: p.contains('sexbleed'),
    );
  }
  return DayEntry(log, intim);
}

/// "Quick tap · your frequent": the 4 most-logged symptoms and flows in recent history,
/// topped up with common defaults.
List<LogTile> frequentTiles(Iterable<DayLog> logs) {
  final recent = logs.toList()..sort((a, b) => a.day.compareTo(b.day));
  final counts = <String, int>{};
  for (final l in recent.skip(recent.length > 120 ? recent.length - 120 : 0)) {
    for (final s in l.symptoms) {
      counts['sym:$s'] = (counts['sym:$s'] ?? 0) + 1;
    }
    if (l.flow != FlowLevel.none) counts['flow:${l.flow.name}'] = (counts['flow:${l.flow.name}'] ?? 0) + 1;
  }
  final ranked = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final ids = <String>[
    ...ranked.map((e) => e.key).where(tileById.containsKey),
    'flow:medium', 'sym:Cramps', 'sym:Headache', 'sym:Bloating', //
  ];
  final out = <LogTile>[];
  for (final id in ids) {
    if (out.length == 4) break;
    if (out.every((t) => t.id != id)) out.add(tileById[id]!);
  }
  return out;
}
