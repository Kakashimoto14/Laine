/// Ask Laine guided chat: calm, multi-step decision trees for high-anxiety topics, plus
/// free-text answers from the bundled library. 100% offline, no diagnosis, no dosing.
/// Crisis phrases (English and Filipino) always route to crisis help first.
library;

import 'ask.dart';
import 'catalog.dart' show isCustomTag, symptomLabel;
import 'copy.dart';
import 'models.dart';
import 'personal.dart';
import 'symptoms.dart' show loggedSymptoms;

enum ChatAction { report, restart, logger, patternCheck }

class ChatOption {
  const ChatOption(this.label, {this.next, this.action, this.article, this.ask});
  final String label;

  /// Or a question to ask in her own voice ("When is my next period?").
  final String? ask;

  /// Or one library article to show (used when Laine asks which topic she means).
  final String? article;

  /// Node to show next.
  final String? next;

  /// Or an app action.
  final ChatAction? action;
}

class ChatNode {
  const ChatNode(this.id, this.text,
      {this.points = const [], this.options = const [], this.articles = const [], this.crisis = false, this.urgent = false});
  final String id;

  /// The bottom line first, in 1–2 sentences.
  final String text;

  /// 2–3 short next steps under it.
  final List<String> points;

  /// Words in the whole reply (answer plus bullets).
  int get words => [text, ...points].join(' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  final List<ChatOption> options;

  /// Library articles shown under the message, by id.
  final List<String> articles;

  /// Show the crisis help card (NCMH and 911) as the top response.
  final bool crisis;

  /// An urgent-care message (shown with a warning tone).
  final bool urgent;
}

/// Context for the greeting and the "today" answer.
class ChatContext {
  const ChatContext({
    required this.mode,
    this.cycleDay,
    this.pregnancyWeek,
    this.needsData = false,
    this.bodyText,
    this.bleedDay,
    this.phase,
    this.late = false,
    this.mine,
  });
  final LifeMode mode;

  /// Her own data, for personal answers. Null means library answers only.
  final MyData? mine;

  /// Consecutive bleeding days today (null when not bleeding).
  final int? bleedDay;
  final UiPhase? phase;

  /// Past the predicted window with no period yet.
  final bool late;
  final int? cycleDay;
  final int? pregnancyWeek;
  final bool needsData;
  final String? bodyText;
}

const ChatOption _report = ChatOption('Open Doctor Report', action: ChatAction.report);
const ChatOption _another = ChatOption('Ask another topic', action: ChatAction.restart);
const ChatOption anotherTopic = _another;
const List<ChatOption> _close = [_report, _another];

/// The quick-start topics shown under the greeting.
const List<ChatOption> quickTopics = [
  ChatOption('My period is late', next: 'late'),
  ChatOption('I missed a birth control pill', next: 'pill'),
  ChatOption("What's happening in my body today?", next: 'body'),
  ChatOption('Pain or bleeding with sex', next: 'sex'),
  ChatOption('PMS vs PMDD', next: 'mood'),
  ChatOption('Heavy bleeding or clots', next: 'heavy'),
  ChatOption('Emergency contraception (PH)', next: 'ec'),
  ChatOption('Irregular cycles & PMOS (PCOS)', next: 'pcos'),
  ChatOption('First periods', next: 'teen'),
  ChatOption('Pregnancy & postpartum', next: 'preg'),
  ChatOption('Perimenopause', next: 'peri'),
];

const String _ecPhilippines =
    'Emergency contraception works best the sooner it is used, within 3 to 5 days depending on the method. '
    'Dedicated emergency contraceptive pills are not registered in the Philippines.';

const List<String> _ecPoints = [
  'Contact a doctor, midwife or family planning clinic today.',
  'Ask whether a copper IUD is an option.',
  'A pregnancy test is most accurate 3 weeks after sex.',
];

/// Shown first when bleeding has run past 7 days.
const ChatOption longBleedTopic = ChatOption('Period lasting over 7 days', next: 'heavy_long');

const Map<String, ChatNode> chatNodes = {
  // ---- Late period -------------------------------------------------------
  'late': ChatNode('late', "Let's think it through together. How late is your period?", options: [
    ChatOption('A few days', next: 'late_few'),
    ChatOption('A week or more', next: 'late_week'),
    ChatOption("I've missed 3 or more", next: 'late_three'),
  ]),
  'late_few': ChatNode('late_few',
      'A few days late is very common, because stress, travel or illness can shift ovulation. Have you had sex since your last period?',
      options: [ChatOption('Yes', next: 'late_test'), ChatOption('No', next: 'late_wait')]),
  'late_week': ChatNode('late_week', 'A week or more is worth checking. Have you had sex since your last period?',
      options: [ChatOption('Yes', next: 'late_test'), ChatOption('No', next: 'late_nosex')]),
  'late_three': ChatNode('late_three',
      'Missing 3 periods in a row is a reason to see a doctor, even with a negative pregnancy test. The usual causes are treatable.',
      points: ['Thyroid changes, PMOS (PCOS), weight change and stress are common causes.', 'Bring your Laine doctor report.', 'Keep logging any bleeding.'],
      options: _close, articles: ['irregular']),
  'late_test': ChatNode('late_test',
      'Take a home pregnancy test: it is most accurate from the day your period was due, or about 3 weeks after sex.',
      points: ['Any time works once your period is due; first-morning urine helps if testing early.', 'Negative but still no period in a week? Test again or see a doctor.', 'Positive? Book a prenatal check-up.'],
      options: [ChatOption('Emergency contraception (PH)', next: 'ec'), _report, _another], articles: ['test']),
  'late_wait': ChatNode('late_wait',
      'Without sex, pregnancy is not the reason. Stress, sleep or travel are more likely, and your period often arrives within a week or two.',
      points: ['Keep logging.', 'See a doctor after 3 months without a period.', 'Get checked sooner if you have pain.'],
      options: _close),
  'late_nosex': ChatNode('late_nosex',
      'If pregnancy is not possible, stress, weight change, hard exercise or illness are the usual reasons for a late period.',
      points: ['Give it a week or two and keep logging.', 'See a doctor after 3 months without a period.', 'See one sooner if this keeps happening.'],
      options: _close, articles: ['irregular']),

  // ---- Missed pill -------------------------------------------------------
  'pill': ChatNode('pill', "Let's sort it out calmly. How many active pills were missed?", options: [
    ChatOption('1 pill', next: 'pill_one'),
    ChatOption('2 or more pills', next: 'pill_two'),
    ChatOption('Missed pill + unprotected sex', next: 'pill_sex'),
  ]),
  'pill_one': ChatNode('pill_one',
      'One missed combined pill is usually low risk: take it as soon as you remember. Progestin-only pills have a shorter window.',
      points: ['Check your pack leaflet for your pill type.', 'A pharmacist can confirm what to do.', 'Keep taking the rest of the pack on time.'],
      options: [ChatOption('I also had unprotected sex', next: 'pill_sex'), _report, _another], articles: ['pill']),
  'pill_two': ChatNode('pill_two',
      'Missing 2 or more pills can lower your protection, so act today.',
      points: ['Check your leaflet or ask a pharmacist what to do next.', 'Use condoms or avoid sex until you are protected again.', 'Had unprotected sex? Ask about emergency options.'],
      options: [ChatOption('I also had unprotected sex', next: 'pill_sex'), _report, _another], articles: ['pill']),
  'pill_sex': ChatNode('pill_sex',
      'After missed pills, unprotected sex in the last 5 days can lead to pregnancy. $_ecPhilippines',
      points: _ecPoints, options: _close, articles: ['ec']),

  // ---- Heavy bleeding / clots --------------------------------------------
  'heavy': ChatNode('heavy', 'Heavy bleeding can feel scary. Which fits best?', options: [
    ChatOption('I feel faint, dizzy or short of breath', next: 'heavy_urgent'),
    ChatOption('Soaking a pad every 1–2 hours', next: 'heavy_soak'),
    ChatOption('Clots bigger than a coin', next: 'heavy_clots'),
    ChatOption('Bleeding longer than 7 days', next: 'heavy_long'),
  ]),
  'heavy_urgent': ChatNode('heavy_urgent',
      'Please get urgent care now: go to the nearest emergency room or call 911. Feeling faint with heavy bleeding needs to be checked right away.',
      options: [_another], urgent: true),
  'heavy_soak': ChatNode('heavy_soak',
      'Soaking a pad or tampon every 1 to 2 hours is heavier than usual and can lower your iron. Please see a doctor soon.',
      points: ['Log "Flooding" so it appears in your doctor report.', 'Eat iron-rich foods like malunggay and monggo.', 'Feel faint or dizzy? Go to an emergency room.'],
      options: [ChatOption('Log flow now', action: ChatAction.logger), _report, _another], articles: ['heavy']),
  'heavy_clots': ChatNode('heavy_clots',
      'Small clots on heavy days are common. Clots bigger than a ₱5 coin, or many clots with heavy flow, are worth a doctor visit soon.',
      points: ['Log "Clots" to add them to your report.', 'Note how big and how often.', 'Very heavy flow with clots needs care sooner.'],
      options: [ChatOption('Log flow now', action: ChatAction.logger), _report, _another], articles: ['clots']),
  'heavy_long': ChatNode('heavy_long',
      'Bleeding for more than 7 days is longer than usual and worth a check-in with a doctor. Most causes, like fibroids or hormone changes, are treatable.',
      points: ['Rest and drink plenty of water.', 'Note how often pads or tampons fill up.', 'Get care today if you soak a pad every hour or feel dizzy.'],
      options: _close, articles: ['fibroids']),

  // ---- Pain or bleeding with sex -----------------------------------------
  'sex': ChatNode('sex', 'Thank you for asking. This is common and often treatable. What happened?', options: [
    ChatOption('Pain during sex', next: 'sex_pain'),
    ChatOption('Bleeding after sex', next: 'sex_bleed'),
    ChatOption('Both', next: 'sex_both'),
  ]),
  'sex_pain': ChatNode('sex_pain',
      'Pain can come from dryness, tension, infections, or conditions like endometriosis. Has it happened more than once?',
      options: [ChatOption('Just once', next: 'sex_once'), ChatOption('It keeps happening', next: 'sex_repeat')]),
  'sex_bleed': ChatNode('sex_bleed',
      'Bleeding after sex can come from dryness, an infection, or changes on the cervix. Has it happened more than once?',
      options: [ChatOption('Just once', next: 'sex_once'), ChatOption('It keeps happening', next: 'sex_repeat')]),
  'sex_both': ChatNode('sex_both',
      'Pain and bleeding together are worth checking with an OB-GYN soon. Most causes are treatable.',
      points: ['Log both so they appear in your doctor report.', 'Stop if anything hurts.', 'Fever or unusual discharge? Get checked sooner.'],
      options: _close, articles: ['dysp', 'postcoital']),
  'sex_once': ChatNode('sex_once',
      'Once can happen with dryness or friction, and it is always okay to stop if it hurts.',
      points: ['Try a water-based lubricant and going slower.', 'See a doctor if it happens again.', 'Get checked for fever or unusual discharge.'],
      options: _close),
  'sex_repeat': ChatNode('sex_repeat',
      'When it keeps happening, an OB-GYN can find the cause, and most causes are treatable.',
      points: ['Log "Pain during sex" or "Bleeding after sex" each time.', 'It is added to your doctor report.', 'You never have to keep going if it hurts.'],
      options: _close, articles: ['dysp']),

  // ---- Mood / PMS vs PMDD ------------------------------------------------
  'mood': ChatNode('mood', "I'm glad you reached out. Which sounds closest?", options: [
    ChatOption('My mood dips before my period', next: 'mood_cycle'),
    ChatOption('I feel low most of the month', next: 'mood_all'),
    ChatOption("I've had thoughts of harming myself", next: 'crisis'),
  ]),
  'mood_cycle': ChatNode('mood_cycle',
      'A mood dip in the 1 to 2 weeks before your period that lifts once bleeding starts is common with PMS. If it affects school, work or relationships, it may be PMDD, which is treatable.',
      points: ['Rate your mood daily for 2 cycles.', 'Laine compares before and after your period.', 'Share the result in your report.'],
      options: [ChatOption("Rate today's mood", action: ChatAction.logger), _report, _another], articles: ['pmdd']),
  'mood_all': ChatNode('mood_all',
      'Feeling low, anxious or hopeless most days for more than two weeks may not be your cycle, and you deserve support.',
      points: ['Tell someone you trust today.', 'A doctor or counselor can help.', 'NCMH crisis line: 1553, free and 24/7.'],
      options: [ChatOption('Talk to someone now', next: 'crisis'), _another], articles: ['lowmood']),
  'crisis': ChatNode('crisis', 'You do not have to go through this alone. Please reach out now. Talking to someone can help.',
      options: [_another], crisis: true),

  // ---- First periods -----------------------------------------------------
  'teen': ChatNode('teen', 'Great question to ask. What would you like to know?', options: [
    ChatOption('When will my first period come?', next: 'teen_first'),
    ChatOption('Is it normal that my cycle changes?', next: 'teen_cycle'),
    ChatOption('Pads, tampons or cups?', next: 'teen_products'),
    ChatOption('Pain that makes me miss school', next: 'teen_pain'),
  ]),
  'teen_first': ChatNode('teen_first', 'Here is what to expect. If anything worries you, talk to a trusted adult or a doctor.',
      options: [_another], articles: ['first']),
  'teen_cycle': ChatNode('teen_cycle', 'Changing cycles are normal at first. Your body is still learning its rhythm.',
      options: [_another], articles: ['teencycle']),
  'teen_products': ChatNode('teen_products', 'All of these work well. Pick what feels comfortable for you.',
      options: [_another], articles: ['products']),
  'teen_pain': ChatNode('teen_pain', 'Pain that keeps you from school is worth telling a trusted adult and a doctor about.',
      options: [_another], articles: ['schoolpain', 'cramps']),

  // ---- Single-answer topics ----------------------------------------------
  'ec': ChatNode('ec', _ecPhilippines, points: _ecPoints, options: _close, articles: ['ec', 'methods']),
  'pcos': ChatNode('pcos', 'Cycles that vary a lot have many causes. Only a doctor can diagnose PMOS (PCOS).',
      options: _close, articles: ['irregular', 'pcos']),
  'preg': ChatNode('preg', 'What would you like to know?', options: [
    ChatOption('Warning signs in pregnancy', next: 'preg_warn'),
    ChatOption('Bleeding after birth', next: 'preg_lochia'),
    ChatOption('Mood after birth', next: 'preg_mood'),
  ]),
  'preg_warn': ChatNode('preg_warn', 'Get care quickly if you notice any of these.', options: _close, articles: ['pregwarn', 'ectopic', 'kicks']),
  'preg_lochia': ChatNode('preg_lochia', 'Here is what is usual, and when to get help.', options: _close, articles: ['lochia']),
  'preg_mood': ChatNode('preg_mood', 'Your feelings matter as much as your body after birth.',
      options: [ChatOption('Talk to someone now', next: 'crisis'), _another], articles: ['ppmood']),
  'peri': ChatNode('peri', 'Perimenopause brings real, treatable symptoms.', options: _close, articles: ['peri', 'menopause']),
};

/// 4–5 starter chips picked for today's state; the rest of [quickTopics] go in "More topics".
List<ChatOption> starterTopics(ChatContext c) {
  ChatOption q(String next) => quickTopics.firstWhere((o) => o.next == next);
  final out = <ChatOption>[];
  void add(ChatOption o) {
    if (!out.any((x) => x.next == o.next)) out.add(o);
  }

  if ((c.bleedDay ?? 0) > prolongedBleedDays) add(longBleedTopic);
  if (c.late) add(q('late'));
  switch (c.mode) {
    case LifeMode.pregnant || LifeMode.postpartum:
      add(q('preg'));
    case LifeMode.teen:
      add(q('teen'));
    case LifeMode.pill:
      add(q('pill'));
    case LifeMode.peri:
      add(q('peri'));
    default:
      break;
  }
  if ((c.bleedDay ?? 0) > 0) add(q('heavy'));
  if (c.phase == UiPhase.premenstrual || c.phase == UiPhase.luteal) add(q('mood'));
  add(q('body'));
  for (final next in ['late', 'mood', 'heavy', 'pill', 'sex']) {
    if (out.length >= 5) break;
    if (c.mode == LifeMode.teen && next == 'sex') continue;
    add(q(next));
  }
  return out.take(5).toList();
}

/// Up to two questions about her own data that Laine can answer right now.
List<ChatOption> personalPrompts(ChatContext c) {
  final d = c.mine;
  if (d == null) return const [];
  String? often;
  for (final (code, days) in loggedSymptoms(d.logs)) {
    if (days >= 3 && !isCustomTag(code)) {
      often = symptomLabel(code).toLowerCase();
      break;
    }
  }
  return [
    if (d.forecasts) const ChatOption('When is my next period?', ask: 'When is my next period?'),
    if (often != null) ChatOption('How often do I get $often?', ask: 'How often do I get $often?'),
  ];
}

/// Every other quick topic, for the compact "More topics" strip.
List<ChatOption> moreTopics(ChatContext c) {
  final shown = starterTopics(c).map((o) => o.next).toSet();
  return [for (final o in quickTopics) if (!shown.contains(o.next)) o];
}

/// Context-aware greeting.
String chatGreeting(ChatContext c) {
  const tail = 'What would you like help with?';
  if (c.mode == LifeMode.pregnant && c.pregnancyWeek != null) return "Hi — you're in week ${c.pregnancyWeek} of pregnancy. $tail";
  if (c.mode == LifeMode.postpartum) return "Hi — you're in your after-birth recovery. $tail";
  if (c.needsData || c.cycleDay == null) return 'Hi — welcome. $tail';
  if (c.mode == LifeMode.pill) return "Hi — you're on day ${c.cycleDay} of your pill pack. $tail";
  if (c.mode == LifeMode.teen) return "Hi! You're on day ${c.cycleDay} of your cycle. $tail";
  return "Hi — you're on Cycle Day ${c.cycleDay}. $tail";
}

/// Resolves a node id; "body" is built from today's context.
ChatNode chatNode(String id, ChatContext c) {
  if (id == 'body') {
    final t = c.bodyText ?? bodyToday(mode: c.mode, needsData: c.needsData);
    return ChatNode('body', t, options: const [ChatOption('Log how I feel', action: ChatAction.logger), _another]);
  }
  return chatNodes[id] ??
      ChatNode(
        'unknown',
        "I'm not sure which topic that was. Pick a topic below or type a question in English or Taglish.",
        options: starterTopics(c),
      );
}

/// Guided topics that free text can open directly (English and Taglish keywords).
const Map<String, List<String>> _topicWords = {
  'pill': ['missed pill', 'forgot my pill', 'forgot pill', 'nakalimutan', 'missed a pill'],
  'late': ['late', 'delay', 'delayed', 'atrasado', 'hindi pa dumarating'],
  'heavy': ['heavy', 'clots', 'clot', 'malakas', 'soaking'],
  'sex': ['pain during sex', 'bleeding after sex', 'makipagtalik', 'sex hurts'],
  'mood': ['pmdd', 'pms', 'mood'],
  'teen': ['first period', 'unang regla'],
};

class ChatReply {
  const ChatReply({required this.node, this.articles = const []});
  final ChatNode node;
  final List<LibraryArticle> articles;
}

/// Short social messages that deserve a social reply, not a library search.
enum SmallTalk { greet, thanks, help, bye }

String _plain(String t) => t.toLowerCase().replaceAll(RegExp(r"[^a-z0-9ñ' ]+"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

const _greetings = {
  'hi', 'hii', 'hiii', 'hello', 'helo', 'hellow', 'hey', 'heyy', 'yo', 'uy', 'hoy', 'good morning', 'good afternoon',
  'good evening', 'morning', 'gm', 'kumusta', 'kamusta', 'musta', 'kumusta ka', 'kamusta ka', 'magandang umaga',
  'magandang hapon', 'magandang gabi', 'hi po', 'hello po', 'helo po', 'hey there',
};
const _thanks = {'thanks', 'thank you', 'thankyou', 'ty', 'thx', 'tnx', 'tysm', 'salamat', 'salamat po', 'maraming salamat', 'thanks laine', 'thank you laine', 'ok thanks', 'ok salamat'};
const _help = {
  'help', 'tulong', 'help me', 'tulungan mo ako', 'what can you do', 'who are you', 'what are you', 'sino ka', 'ano ka',
  'ano kaya mo', 'ano ang kaya mo', 'paano ka gamitin', 'how do you work', 'what do you know',
};
const _bye = {'bye', 'goodbye', 'bye bye', 'babye', 'paalam', 'sige', 'sige po', 'ok bye', 'see you', 'good night', 'goodnight'};

SmallTalk? smallTalkOf(String text) {
  var p = _plain(text);
  for (final tail in [' laine', ' po']) {
    if (p.endsWith(tail) && p.length > tail.length) p = p.substring(0, p.length - tail.length).trim();
  }
  if (p.isEmpty || p.split(' ').length > 5) return null;
  if (_greetings.contains(p)) return SmallTalk.greet;
  if (_thanks.contains(p)) return SmallTalk.thanks;
  if (_help.contains(p)) return SmallTalk.help;
  if (_bye.contains(p)) return SmallTalk.bye;
  return null;
}

/// Words that say "something about my period" without saying what.
const _vagueWords = {
  'period', 'periods', 'regla', 'mens', 'menstruation', 'menses', 'cycle', 'why', 'whys', 'bakit', 'ganon', 'ganun',
  'ganito', 'ganyan', 'normal', 'okay', 'problem', 'weird', 'strange', 'wrong', 'iba', 'kakaiba', 'mine', 'happening',
  'nangyayari', 'something', 'about', 'like', 'this', 'that', 'with', 'the', 'and', 'what', 'ano', 'ang', 'ko', 'kong',
  'akin', 'aking', 'ako', 'my', 'is', 'it', 'me', 'am', 'are', 'ba', 'po', 'na', 'sa', 'ng', 'mo', 'yung', 'yong',
  'ganoon', 'lately', 'ngayon', 'month', 'buwan', 'this month', 'parang', 'diba',
};
const _periodWords = {'period', 'periods', 'regla', 'mens', 'menstruation', 'menses', 'cycle'};

/// True for "why is my period like that?" style questions: about the period, but no detail.
bool isVaguePeriodQuestion(String text) {
  final words = _plain(text).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty || words.length > 10) return false;
  return words.any(_periodWords.contains) && words.every(_vagueWords.contains);
}

ChatNode _smallTalkNode(SmallTalk t, bool fil, ChatContext c) => switch (t) {
      SmallTalk.greet => ChatNode(
          'greet',
          fil
              ? 'Hi! Ako si Laine. Kaya kong ipaliwanag ang regla, sintomas, sex, kontrasepsiyon at pagbubuntis, mula sa library na nasa phone mo. Ano ang gusto mong malaman?'
              : "Hi! I'm Laine. I can explain periods, symptoms, sex, contraception and pregnancy, from a library on your phone. What's on your mind?",
          options: starterTopics(c),
        ),
      SmallTalk.thanks => ChatNode('thanks', fil ? 'Walang anuman. Nandito lang ako.' : "You're welcome. I'm here whenever you need me.",
          options: const [_another]),
      SmallTalk.help => ChatNode(
          'help',
          fil
              ? 'Magtanong sa sarili mong salita, sa English o Taglish, o pumili ng paksa. Sumasagot ako mula sa health library sa phone mo. Hindi ako doktor at hindi ako nagda-diagnose.'
              : "Ask in your own words, in English or Taglish, or pick a topic. I answer from the health library on your phone. I'm not a doctor and I don't diagnose.",
          options: starterTopics(c),
        ),
      SmallTalk.bye => ChatNode('bye', fil ? 'Ingat ka. Nasa phone mo lang ang lahat ng ito.' : 'Take care. Everything here stays on your phone.',
          options: const [_another]),
    };

ChatNode _vaguePeriodNode(bool fil) => ChatNode(
      'clarify-period',
      fil ? 'Ano ang kakaiba sa regla mo? Piliin ang pinakamalapit:' : 'What about your period feels different? Pick the closest:',
      options: [
        ChatOption(fil ? 'Atrasado o hindi dumating' : 'Late or missed', next: 'late'),
        ChatOption(fil ? 'Malakas o matagal' : 'Heavy or long', article: 'heavy'),
        ChatOption(fil ? 'Masakit' : 'Painful', article: 'cramps'),
        ChatOption(fil ? 'Kulay o buo-buong dugo' : 'Color or clots', article: 'color'),
        ChatOption(fil ? 'Iba-iba ang petsa' : 'Comes at different times', article: 'irregular'),
        ChatOption(fil ? 'Spotting sa pagitan' : 'Spotting between periods', article: 'spotting'),
        _another,
      ],
    );

final _urgentBleeding = RegExp(r'\b(bleed\w*|blood|heavy|soak\w*|period|clots?)\b');
final _urgentFaint = RegExp(r"\b(faint\w*|pass(ed|ing) out|short of breath|can'?t breathe|hard to breathe|hinihimatay|himatay\w*|nahimatay|nahihimatay|hirap huminga)\b");

/// Heavy bleeding with fainting or trouble breathing goes straight to "get urgent care now".
bool isUrgentBleeding(String text) {
  final q = normalizeTaglish(text).toLowerCase();
  return _urgentBleeding.hasMatch(q) && _urgentFaint.hasMatch(q);
}

final _more = RegExp(r'^(tell me more|more|more info|anything else|what else|go on|ano pa|iba pa|dagdag pa|sige pa)$');
final _worry = RegExp(r"^(should i (worry|be worried|see a doctor)|when should i (worry|see a doctor|go to (a|the) doctor)|do i need (to see )?a doctor|is (it|that|this) (bad|serious|dangerous|normal|ok|okay)|delikado ba( ito| yan| yun)?|normal ba( ito| yan| yun)?|kailan(gan)? (ko )?(bang )?(magpa)?-?(doktor|doctor|check ?up))$");
final _care = RegExp(r'\b(doctor|clinic|emergency|hospital|midwife|check-up|urgent|care)\b', caseSensitive: false);

/// "Tell me more" and "should I worry?" refer to the last answer, so they are answered from it.
ChatReply? _followUp(String text, List<LibraryArticle> library, List<LibraryArticle> previous, bool fil) {
  if (previous.isEmpty) return null;
  final p = _plain(text);
  final a = previous.first;
  if (_more.hasMatch(p)) {
    final related = relatedArticles(a, library, n: 2);
    if (related.isEmpty) return null;
    return ChatReply(node: ChatNode('more', fil ? 'Kaugnay nito:' : 'Related to that:', options: const [_another]), articles: related);
  }
  if (_worry.hasMatch(p)) {
    final advice = [
      for (final s in {...a.points, ...a.body.split(RegExp(r'(?<=[.!?])\s+'))})
        if (_care.hasMatch(s)) s.trim(),
    ].take(2).toList();
    return ChatReply(
      node: ChatNode(
        'worry',
        fil ? 'Kung bago ito, lumalala o ikinababahala mo, sapat na dahilan iyon para magpatingin.' : "If it's new, getting worse or worrying you, that's reason enough to see a doctor.",
        points: advice,
        options: _close,
      ),
    );
  }
  return null;
}

/// Answers free text: crisis and urgent help first, then small talk, questions about her own
/// data, follow-ups to [previous], a matching guided topic, then library articles.
ChatReply replyTo(String text, List<LibraryArticle> library, ChatContext c, {List<LibraryArticle> previous = const []}) {
  final fil = looksFilipino(text);
  if (isCrisisQuestion(text)) {
    return ChatReply(
      node: fil
          ? const ChatNode(
              'crisis',
              'Hindi mo kailangang harapin ito nang mag-isa. Makipag-usap ngayon sa mapagkakatiwalaang tao o tumawag sa NCMH (1553, libre at 24/7) o 911.',
              options: [_another],
              crisis: true,
            )
          : chatNodes['crisis']!,
    );
  }
  final q = normalizeTaglish(text).toLowerCase();
  if (isUrgentBleeding(text)) return ChatReply(node: chatNodes['heavy_urgent']!);
  if (smallTalkOf(text) case final t?) return ChatReply(node: _smallTalkNode(t, fil || _plain(text).contains(RegExp(r'kumusta|kamusta|musta|salamat|paalam|magandang|tulong|sino ka|sige')), c));
  final mine = c.mine;
  if (mine != null) {
    final a = personalAnswer(text, q, mine, fil: fil);
    if (a != null) {
      final titles = {for (final x in library) x.id: (fil ? x.filipino?.title : null) ?? x.title};
      return ChatReply(
        node: ChatNode(a.id, a.text, points: a.points, options: [
          for (final id in a.articles)
            if (titles[id] != null) ChatOption(titles[id]!, article: id),
          if (a.id == 'my-symptom' || a.id == 'my-cycle') _report,
          _another,
        ]),
      );
    }
  }
  if (_followUp(text, library, previous, fil) case final r?) return r;
  if (isVaguePeriodQuestion(text)) return ChatReply(node: _vaguePeriodNode(fil || _plain(text).contains(RegExp(r'regla|bakit|ganon|ganun|ganito|ko\b'))));
  final res = ask(text, library, mode: c.mode);
  final found = res.results;
  String? topic;
  for (final e in _topicWords.entries) {
    if (e.value.any((w) => RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(q))) {
      topic = e.key;
      break;
    }
  }
  final options = <ChatOption>[
    if (topic != null) ChatOption(fil ? 'Gabayan mo ako' : 'Walk me through it', next: topic),
    _another,
  ];
  if (found.isEmpty) {
    return ChatReply(
      node: ChatNode(
          'none',
          fil
              ? 'Hindi ko ito nahanap sa library ko. Subukan ang ibang salita o pumili ng paksa. Kung may ikinababahala ka, makakatulong ang doktor, midwife o pharmacist.'
              : "I couldn't find that in my library. Try other words, or pick a topic. If something worries you, a doctor, midwife or pharmacist can help.",
          options: [...options.take(options.length - 1), ...starterTopics(c).take(3), _another]),
    );
  }
  // Spelling Laine read differently is said out loud, so a wrong guess is easy to spot.
  final fixes = res.corrected.entries.map((e) => '"${e.value}"').join(', ');
  final reading = fixes.isEmpty ? '' : (fil ? ' (Binasa ko ito bilang $fixes.)' : ' (I read that as $fixes.)');
  if (res.ambiguous) {
    return ChatReply(
      node: ChatNode(
        'clarify',
        (fil ? 'Alin dito ang ibig mong sabihin?' : 'Which of these do you mean?') + reading,
        options: [for (final a in found) ChatOption(a.title, article: a.id), _another],
      ),
    );
  }
  final lead = mine == null ? null : personalLead(found.first.id, mine, fil: fil);
  return ChatReply(
      node: ChatNode('found', (fil ? 'Heto ang nakita ko sa phone mo:' : "Here's what I found on your phone:") + reading,
          points: [?lead],
          options: [
            ...options.take(options.length - 1),
            for (final a in res.others) ChatOption('Or: ${(fil ? a.filipino?.title : null) ?? a.title}', article: a.id),
            _another,
          ]),
      articles: found);
}
