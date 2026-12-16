/// Ask Laine guided chat: calm, multi-step decision trees for high-anxiety topics, plus
/// free-text answers from the bundled library. 100% offline, no diagnosis, no dosing.
/// Crisis phrases (English and Filipino) always route to crisis help first.
library;

import 'ask.dart';
import 'copy.dart';
import 'models.dart';

enum ChatAction { report, restart, logger }

class ChatOption {
  const ChatOption(this.label, {this.next, this.action});
  final String label;

  /// Node to show next.
  final String? next;

  /// Or an app action.
  final ChatAction? action;
}

class ChatNode {
  const ChatNode(this.id, this.text, {this.options = const [], this.articles = const [], this.crisis = false, this.urgent = false});
  final String id;
  final String text;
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
  const ChatContext({required this.mode, this.cycleDay, this.pregnancyWeek, this.needsData = false, this.bodyText});
  final LifeMode mode;
  final int? cycleDay;
  final int? pregnancyWeek;
  final bool needsData;
  final String? bodyText;
}

const ChatOption _report = ChatOption('Open Doctor Report', action: ChatAction.report);
const ChatOption _another = ChatOption('Ask another topic', action: ChatAction.restart);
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
  ChatOption('Irregular cycles & PCOS', next: 'pcos'),
  ChatOption('First periods', next: 'teen'),
  ChatOption('Pregnancy & postpartum', next: 'preg'),
  ChatOption('Perimenopause', next: 'peri'),
];

const String _ecPhilippines =
    'Emergency contraception works best the sooner it is used, within 3 to 5 days depending on the method. '
    'Dedicated emergency contraceptive pills are not registered in the Philippines, so please contact a doctor, '
    'midwife or family planning clinic today to ask about your options.';

const Map<String, ChatNode> chatNodes = {
  // ---- Late period -------------------------------------------------------
  'late': ChatNode('late', "Let's think it through together. How late is your period?", options: [
    ChatOption('A few days', next: 'late_few'),
    ChatOption('A week or more', next: 'late_week'),
    ChatOption("I've missed 3 or more", next: 'late_three'),
  ]),
  'late_few': ChatNode('late_few',
      'A few days late is very common. Stress, travel, illness or sleep changes can shift ovulation, which moves your period. Have you had sex since your last period?',
      options: [ChatOption('Yes', next: 'late_test'), ChatOption('No', next: 'late_wait')]),
  'late_week': ChatNode('late_week', 'A week or more is worth checking. Have you had sex since your last period?',
      options: [ChatOption('Yes', next: 'late_test'), ChatOption('No', next: 'late_nosex')]),
  'late_three': ChatNode('late_three',
      'Missing 3 periods in a row is a reason to see a doctor, even if a pregnancy test is negative. Thyroid changes, PCOS, weight change and stress can all cause it, and they are treatable.',
      options: _close, articles: ['irregular']),
  'late_test': ChatNode('late_test',
      'A home pregnancy test is most accurate from the day your period was due, or about 3 weeks after sex. If it is negative and your period still has not come in a week, test again or see a doctor. If it is positive, book a prenatal check-up.',
      options: [ChatOption('Emergency contraception (PH)', next: 'ec'), _report, _another], articles: ['test']),
  'late_wait': ChatNode('late_wait',
      'Without sex, pregnancy is not the reason. Give it a week or two and keep logging. If you go 3 months without a period, or you have pain, see a doctor.',
      options: _close),
  'late_nosex': ChatNode('late_nosex',
      'If there is no chance of pregnancy, stress, weight change, hard exercise or illness are common reasons. If you go 3 months without a period, or this keeps happening, see a doctor.',
      options: _close, articles: ['irregular']),

  // ---- Missed pill -------------------------------------------------------
  'pill': ChatNode('pill', "Let's sort it out calmly. How many active pills were missed?", options: [
    ChatOption('1 pill', next: 'pill_one'),
    ChatOption('2 or more pills', next: 'pill_two'),
    ChatOption('Missed pill + unprotected sex', next: 'pill_sex'),
  ]),
  'pill_one': ChatNode('pill_one',
      'For most combined pills, one missed pill is low risk, but progestin-only pills have a shorter window. Your pack leaflet explains exactly what to do for your pill type, and a pharmacist can check it with you.',
      options: [ChatOption('I also had unprotected sex', next: 'pill_sex'), _report, _another], articles: ['pill']),
  'pill_two': ChatNode('pill_two',
      'Missing 2 or more pills can lower protection. Check your leaflet or ask a pharmacist today about what to do next, and use condoms or avoid sex until they say you are protected again.',
      options: [ChatOption('I also had unprotected sex', next: 'pill_sex'), _report, _another], articles: ['pill']),
  'pill_sex': ChatNode('pill_sex',
      'Missed pills plus unprotected sex in the last 5 days can carry a chance of pregnancy. $_ecPhilippines A pregnancy test is most accurate 3 weeks after sex.',
      options: _close, articles: ['ec']),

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
      'Soaking through a pad or tampon every 1 to 2 hours is heavier than usual and can lower your iron. Please see a doctor soon. Log "Flooding" so it appears in your doctor report.',
      options: [ChatOption('Log flow now', action: ChatAction.logger), _report, _another], articles: ['heavy']),
  'heavy_clots': ChatNode('heavy_clots',
      'Small clots on heavy days are common. Clots bigger than a coin, or many clots with heavy flow, are worth a doctor visit soon. Logging "Clots" adds them to your report.',
      options: [ChatOption('Log flow now', action: ChatAction.logger), _report, _another], articles: ['clots']),
  'heavy_long': ChatNode('heavy_long',
      'Bleeding for more than 7 days is worth checking with a doctor. They can look for treatable causes like fibroids or hormone changes.',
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
      'Pain and bleeding together are worth checking with an OB-GYN soon. Most causes are treatable. Logging them adds them to your doctor report.',
      options: _close, articles: ['dysp', 'postcoital']),
  'sex_once': ChatNode('sex_once',
      'Once can happen with dryness or friction. Lubricant and going slower can help, and it is okay to stop if it hurts. If it happens again, or you have fever or unusual discharge, see a doctor.',
      options: _close),
  'sex_repeat': ChatNode('sex_repeat',
      'When it keeps happening, an OB-GYN can find the cause, and most causes are treatable. Logging "Pain during sex" or "Bleeding after sex" adds it to your doctor report.',
      options: _close, articles: ['dysp']),

  // ---- Mood / PMS vs PMDD ------------------------------------------------
  'mood': ChatNode('mood', "I'm glad you reached out. Which sounds closest?", options: [
    ChatOption('My mood dips before my period', next: 'mood_cycle'),
    ChatOption('I feel low most of the month', next: 'mood_all'),
    ChatOption("I've had thoughts of harming myself", next: 'crisis'),
  ]),
  'mood_cycle': ChatNode('mood_cycle',
      'Mood that drops in the week or two before your period and lifts once bleeding starts is common with PMS. If it is strong enough to affect school, work or relationships, it may be PMDD, which is treatable. Rate your mood daily for 2 cycles; Laine compares before and after your period and adds it to your report.',
      options: [ChatOption("Rate today's mood", action: ChatAction.logger), _report, _another], articles: ['pmdd']),
  'mood_all': ChatNode('mood_all',
      'If you feel low, anxious or hopeless most days for more than two weeks, it may not be your cycle. A doctor or counselor can help, and you deserve support.',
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
  'ec': ChatNode('ec', _ecPhilippines, options: _close, articles: ['ec', 'methods']),
  'pcos': ChatNode('pcos', 'Cycles that vary a lot have many causes. Only a doctor can diagnose PCOS.',
      options: _close, articles: ['irregular', 'pcos']),
  'preg': ChatNode('preg', 'What would you like to know?', options: [
    ChatOption('Warning signs in pregnancy', next: 'preg_warn'),
    ChatOption('Bleeding after birth', next: 'preg_lochia'),
    ChatOption('Mood after birth', next: 'preg_mood'),
  ]),
  'preg_warn': ChatNode('preg_warn', 'Get care quickly if you notice any of these.', options: _close, articles: ['pregwarn', 'kicks']),
  'preg_lochia': ChatNode('preg_lochia', 'Here is what is usual, and when to get help.', options: _close, articles: ['lochia']),
  'preg_mood': ChatNode('preg_mood', 'Your feelings matter as much as your body after birth.',
      options: [ChatOption('Talk to someone now', next: 'crisis'), _another], articles: ['ppmood']),
  'peri': ChatNode('peri', 'Perimenopause brings real, treatable symptoms.', options: _close, articles: ['peri', 'menopause']),
};

/// Context-aware greeting.
String chatGreeting(ChatContext c) {
  const tail = 'Everything here stays on your phone. What would you like help with?';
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
  return chatNodes[id] ?? chatNodes['ec']!;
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

/// Answers free text: crisis help first, then a matching guided topic, then library articles.
ChatReply replyTo(String text, List<LibraryArticle> library, ChatContext c) {
  if (isCrisisQuestion(text)) return ChatReply(node: chatNodes['crisis']!);
  final q = text.toLowerCase();
  final found = ask(text, library).results;
  String? topic;
  for (final e in _topicWords.entries) {
    if (e.value.any((w) => RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(q))) {
      topic = e.key;
      break;
    }
  }
  final options = <ChatOption>[
    if (topic != null) ChatOption('Walk me through it', next: topic),
    _another,
  ];
  if (found.isEmpty) {
    return ChatReply(
      node: ChatNode('none', "That isn't in my library yet. A doctor, midwife or pharmacist is the best next step for this question.",
          options: options),
    );
  }
  return ChatReply(node: ChatNode('found', "Here's what I found on your phone:", options: options), articles: found);
}
