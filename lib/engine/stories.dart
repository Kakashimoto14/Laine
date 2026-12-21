/// Daily Insight Stories: 3–4 short decks picked for her phase, recent symptoms and life
/// stage. Pure Dart, written offline; every slide is one idea in plain words.
library;

import 'copy.dart' show Tone, UiPhase;
import 'models.dart';

class StorySlide {
  const StorySlide(this.title, this.body);
  final String title;
  final String body;
}

class StoryDeck {
  const StoryDeck(this.id, this.title, this.tone, this.icon, this.slides, {this.askQuery});
  final String id;

  /// Short label under the story tile.
  final String title;
  final Tone tone;
  final String icon;
  final List<StorySlide> slides;

  /// Seeds "Ask Laine more" on the last slide.
  final String? askQuery;
}

const _phaseDecks = <UiPhase, StoryDeck>{
  UiPhase.period: StoryDeck('phase', 'Your period', Tone.rose, 'drop2', [
    StorySlide('Day by day', 'Flow is usually heaviest on days 1 and 2, then eases. Most periods last 3 to 7 days.'),
    StorySlide('Easing cramps', 'Heat on your lower belly, gentle movement and pain relief taken early all help.'),
    StorySlide('Iron matters', 'Beans, leafy greens, eggs and meat help replace iron. Vitamin C helps you absorb it.'),
    StorySlide('When to get checked', 'Soaking a pad every 1 to 2 hours, or pain that stops your day, is worth a doctor visit.'),
  ], askQuery: 'period cramps'),
  UiPhase.follicular: StoryDeck('phase', 'Energy rising', Tone.sage, 'sun', [
    StorySlide('Estrogen climbs', 'After your period, estrogen rises. Many people feel more energetic and social.'),
    StorySlide('A follicle grows', 'One follicle in an ovary grows larger and gets an egg ready for release.'),
    StorySlide('Good week to try', 'New workouts, big tasks and plans often feel easier now. Use it if it helps.'),
  ], askQuery: 'follicular phase'),
  UiPhase.fertile: StoryDeck('phase', 'Fertile days', Tone.mauve, 'egg', [
    StorySlide('Your fertile window', 'You can get pregnant from about 5 days before ovulation to 1 day after.'),
    StorySlide('Body signs', 'Clear, stretchy discharge like egg whites is a common sign ovulation is near.'),
    StorySlide('Plan either way', 'Use protection if you want to avoid pregnancy. If you are trying, these are the days.'),
  ], askQuery: 'fertile window'),
  UiPhase.luteal: StoryDeck('phase', 'After ovulation', Tone.peach, 'moon', [
    StorySlide('Progesterone rises', 'After ovulation, progesterone rises to prepare the womb lining.'),
    StorySlide('A slower pace', 'You may feel warmer, hungrier or sleepier. That is normal in this phase.'),
    StorySlide('Be kind to yourself', 'Regular meals, sleep and lighter evenings can smooth the week before your period.'),
  ], askQuery: 'luteal phase'),
  UiPhase.premenstrual: StoryDeck('phase', 'Before your period', Tone.peach, 'moon', [
    StorySlide('Why PMS happens', 'Estrogen and progesterone fall before your period. Mood, skin and sleep can react.'),
    StorySlide('What helps', 'Steady meals, less salt and caffeine, movement and sleep can ease PMS.'),
    StorySlide('Your feelings are valid', 'If mood drops hit hard every cycle, it is worth talking to a doctor about PMDD.'),
  ], askQuery: 'PMS'),
};

const _symptomDecks = <String, StoryDeck>{
  'Cramps': StoryDeck('sym', 'Cramp relief', Tone.rose, 'zap', [
    StorySlide('What a cramp is', 'Your womb squeezes to shed its lining. Chemicals called prostaglandins cause the pain.'),
    StorySlide('Heat works', 'A warm compress relaxes the muscle and can work as well as some pain relief.'),
    StorySlide('Take relief early', 'Ibuprofen or mefenamic acid work best at the first sign of pain. Ask a pharmacist.'),
  ], askQuery: 'period cramps'),
  'Headache': StoryDeck('sym', 'Hormone headaches', Tone.mauve, 'head', [
    StorySlide('The estrogen dip', 'Falling estrogen before your period can trigger headaches or migraines.'),
    StorySlide('Small steps', 'Water, regular meals and steady sleep help prevent them.'),
    StorySlide('Get checked', 'A sudden, severe or new kind of headache needs a doctor right away.'),
  ], askQuery: 'headache period'),
  'Bloating': StoryDeck('sym', 'Bloating', Tone.sage, 'bloat', [
    StorySlide('Why you bloat', 'Hormone shifts make your body hold more water before and during your period.'),
    StorySlide('What helps', 'Less salt, more water, walking and fiber all help it pass.'),
    StorySlide('Watch for change', 'Bloating that lasts for weeks, not days, is worth mentioning to a doctor.'),
  ], askQuery: 'bloating'),
  'Acne': StoryDeck('sym', 'Cycle skin', Tone.peach, 'face', [
    StorySlide('The breakout timing', 'Oil glands get busier before your period, so spots often appear then.'),
    StorySlide('Gentle care', 'Wash twice a day, avoid picking, and use non-comedogenic products.'),
    StorySlide('Ask about it', 'Painful or lasting acne can be hormone-related. A doctor can help.'),
  ], askQuery: 'acne period'),
  'Fatigue': StoryDeck('sym', 'Low energy', Tone.sage, 'sleep', [
    StorySlide('Cycle tiredness', 'Energy often dips before and during your period.'),
    StorySlide('Iron check', 'Heavy periods can lower iron and make you tired. A simple blood test can check.'),
    StorySlide('Small wins', 'Daylight, a short walk and a proper breakfast can lift energy.'),
  ], askQuery: 'fatigue'),
};

const _pregnancyDeck = StoryDeck('stage', 'This week', Tone.sage, 'baby', [
  StorySlide('Growing together', 'Your baby grows every week. Laine shows the size and changes on your Today screen.'),
  StorySlide('Your checkups', 'Prenatal visits track your blood pressure, weight and your baby\'s growth.'),
  StorySlide('Warning signs', 'Bleeding, severe headache, blurred vision or less movement need care right away.'),
  StorySlide('Rest is work too', 'Growing a baby takes energy. Naps and help from others count.'),
], askQuery: 'pregnancy warning signs');

const _postpartumDeck = StoryDeck('stage', 'After birth', Tone.sage, 'leaf', [
  StorySlide('Your body heals', 'Bleeding (lochia) can last up to 6 weeks and slowly gets lighter.'),
  StorySlide('Feelings shift', 'Baby blues are common in the first 2 weeks. Low mood beyond that deserves support.'),
  StorySlide('Periods return', 'Your period may return in 6 to 8 weeks, or later if breastfeeding. You can ovulate first.'),
], askQuery: 'postpartum');

const _lossDeck = StoryDeck('stage', 'Healing', Tone.mauve, 'sparkle', [
  StorySlide('Go gently', 'Grief after a loss is real. There is no timeline for how you should feel.'),
  StorySlide('Your body', 'Bleeding and cramps can last 1 to 2 weeks. Fever, strong pain or heavy bleeding need care.'),
  StorySlide('You are not alone', 'Talking to someone you trust, your doctor or a support group can help.'),
], askQuery: 'miscarriage pregnancy loss');

const _selfCareDeck = StoryDeck('care', 'Sleep & cycle', Tone.mauve, 'sleep', [
  StorySlide('Sleep and hormones', 'Progesterone can make you sleepy, and falling hormones can disturb sleep.'),
  StorySlide('A steady rhythm', 'Going to bed and waking at the same time helps every phase.'),
  StorySlide('Track it', 'Log sleep in Laine to see how it changes across your cycle.'),
], askQuery: 'sleep');

const _logDeck = StoryDeck('log', 'Know your patterns', Tone.rose, 'chart', [
  StorySlide('Logging pays off', 'After 2 to 3 cycles, Laine can show which symptoms follow your cycle.'),
  StorySlide('Make it yours', 'Add your own tags, like coffee or a long run, and see if they line up with symptoms.'),
  StorySlide('Bring it to your doctor', 'Your 1-page OB-GYN report gathers it all for your next visit.'),
], askQuery: 'track symptoms');

/// The decks for today: life stage first, then phase, a recent symptom, and one general deck.
List<StoryDeck> storyDecksFor({required LifeMode mode, UiPhase? phase, Iterable<String> recentSymptoms = const [], bool lossSupport = false}) {
  final out = <StoryDeck>[];
  if (lossSupport) {
    out.add(_lossDeck);
  } else if (mode == LifeMode.pregnant) {
    out.add(_pregnancyDeck);
  } else if (mode == LifeMode.postpartum) {
    out.add(_postpartumDeck);
  }
  final allowPhase = !lossSupport && mode != LifeMode.pregnant && phase != null && !(mode == LifeMode.teen && phase == UiPhase.fertile);
  if (allowPhase) out.add(_phaseDecks[phase]!);
  for (final s in recentSymptoms) {
    // Never show NSAID-referencing Cramps deck during pregnancy.
    if (mode == LifeMode.pregnant && s == 'Cramps') continue;
    final d = _symptomDecks[s];
    if (d != null) {
      out.add(d);
      break;
    }
  }
  out.add(_selfCareDeck);
  if (out.length < 4) out.add(_logDeck);
  return out.take(4).toList();
}
