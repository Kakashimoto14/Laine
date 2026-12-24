import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/ask.dart';
import '../engine/catalog.dart' show LogCategory;
import '../engine/chat.dart';
import '../engine/copy.dart';
import '../engine/models.dart';
import '../engine/personal.dart';
import '../engine/rules.dart' show pregnancyWeek;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'bot/speech.dart';
import 'companion.dart';
import 'library_screen.dart';
import 'logger_sheet.dart';
import 'pattern_check_sheet.dart';
import 'report_sheet.dart';
import 'today_screen.dart' show CrisisCard;
import 'widgets.dart';

/// The library bundled with the app. Loaded from the APK's assets, never from the network.
final askLibraryProvider = FutureProvider<AskLibrary>(
  (ref) async => AskLibrary.fromJson(await rootBundle.loadString(libraryAssetPath)),
);

/// Opens the guided Ask Laine chat. Actions such as "Open Doctor Report" close the chat and
/// open the target from [context].
Future<void> showAskSheet(BuildContext context, {String? query}) {
  void act(ChatAction a, String? nodeId) {
    final container = ProviderScope.containerOf(context, listen: false);
    final today = container.read(todayProvider);
    switch (a) {
      case ChatAction.report:
        showReportSheet(context);
      case ChatAction.logger:
        showLogger(
          context,
          day: today,
          focus: switch (nodeId) {
            'mood_cycle' => LogCategory.mood,
            'heavy_soak' || 'heavy_clots' => LogCategory.flow,
            _ => null,
          },
        );
      case ChatAction.patternCheck:
        showPatternCheck(context);
      case ChatAction.restart:
        break;
    }
  }

  return showLaineRawSheet<void>(
    context,
    full: true,
    builder: (sheetContext) => AskChat(
      query: query,
      onAction: (a, nodeId) {
        Navigator.of(sheetContext).pop();
        act(a, nodeId);
      },
    ),
  );
}

class _Msg {
  _Msg.user(this.text)
      : user = true,
        points = const [],
        options = const [],
        articles = const [],
        crisis = false,
        urgent = false,
        starter = false,
        filipino = false,
        nodeId = null;

  _Msg.bot(this.text,
      {this.points = const [],
      this.options = const [],
      this.articles = const [],
      this.crisis = false,
      this.urgent = false,
      this.starter = false,
      this.filipino = false,
      this.nodeId})
      : user = false;

  /// Show article cards in the Filipino draft (the question was in Filipino or Taglish).
  final bool filipino;

  final bool user;
  final String text;
  final List<String> points;
  final List<ChatOption> options;
  final List<LibraryArticle> articles;
  final bool crisis;
  final bool urgent;

  /// Greeting or "What else…": shows the "More topics" strip under the starter chips.
  final bool starter;
  final String? nodeId;

  int get words => [text, ...points].join(' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

/// Typing speed: ~16 ms per word, never more than 800 ms for a whole reply.
Duration typingDuration(int words) => Duration(milliseconds: (words * 16).clamp(200, 800));

/// Shown under every article: educational, never a diagnosis.
const String articleFooter = 'Educational only · Not a diagnosis';

class AskChat extends ConsumerStatefulWidget {
  const AskChat({super.key, required this.onAction, this.query});
  final void Function(ChatAction action, String? nodeId) onAction;

  /// Asked straight away (e.g. "Ask Laine more" from a story).
  final String? query;

  @override
  ConsumerState<AskChat> createState() => _AskChatState();
}

class _AskChatState extends ConsumerState<AskChat> with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];

  /// Reveals the newest bot reply once, then stops. Never repeats.
  late final AnimationController _typing = AnimationController(vsync: this, value: 1)
    ..addListener(_onReveal)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _toBottom();
        _settleBot();
        if (mounted) setState(() {});
      }
    });
  int _typingIndex = -1;
  bool _typingSerious = false;
  bool _hasText = false;

  /// Laine's companion: listens while she types, thinks for a beat, then speaks each
  /// reply with its mouth following the syllable cadence as words appear.
  final BotController _bot = BotController(BotState.happy);
  SpeechTrack? _speech;
  Timer? _listenTimer;
  Timer? _thinkTimer;
  bool _greeted = false;
  bool _queryHandled = false;

  void _onReveal() {
    final t = _speech;
    if (t != null && _typing.isAnimating) {
      final dur = (_typing.duration?.inMilliseconds ?? 500) / 1000.0;
      final sample = t.syllableAt(_typing.value, durationSec: dur);
      _bot.speak(sample.open, round: sample.round, wide: sample.wide, serious: _typingSerious);
    }
  }

  /// After speaking: concern for urgent or crisis replies, otherwise calm.
  void _settleBot() {
    _speech = null;
    _typingSerious = false;
    final i = _msgs.lastIndexWhere((m) => !m.user);
    final last = i < 0 ? null : _msgs[i];
    _bot.state = (last?.urgent ?? false) || (last?.crisis ?? false) ? BotState.concerned : BotState.idle;
  }

  void _onTyping(String text) {
    final has = text.trim().isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
    _listenTimer?.cancel();
    if (!has) {
      if (_bot.state == BotState.listening) _bot.state = BotState.idle;
      return;
    }
    _bot.state = BotState.listening;
    // Listening relaxes after a pause in typing, so nothing keeps animating.
    _listenTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _bot.state == BotState.listening) _bot.state = BotState.idle;
    });
  }

  @override
  void dispose() {
    _listenTimer?.cancel();
    _thinkTimer?.cancel();
    _bot.dispose();
    _typing.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  ChatContext _context() {
    final m = ref.read(todayModelProvider);
    final today = ref.read(todayProvider);
    if (m == null) return const ChatContext(mode: LifeMode.cycling, needsData: true);
    final s = m.snapshot;
    final p = m.prediction;
    UiPhase? phase;
    int? bleedDay;
    if (p.live && !p.pill) {
      final u = uiPhase(day: today, starts: s.starts, isBleeding: s.isBleeding, p: p);
      phase = u.phase;
      if (s.isBleeding(today)) bleedDay = u.bleedDay;
    }
    final week = s.mode == LifeMode.pregnant && s.lmpDay != null ? pregnancyWeek(s.lmpDay!, today) : null;
    return ChatContext(
      mode: s.mode,
      cycleDay: p.live ? p.cycleDay : null,
      pregnancyWeek: week,
      needsData: p.needsData,
      bleedDay: bleedDay,
      phase: phase,
      late: p.beyondText != null,
      mine: MyData(
        today: today,
        mode: s.mode,
        prediction: p,
        starts: s.starts,
        logs: s.logs,
        cycleLengths: m.cycleLengths,
        phase: phase,
        pregnancyWeek: week,
        quiet: s.lossRecovery(today),
      ),
      bodyText: bodyToday(mode: s.mode, needsData: p.needsData, phase: phase, bleedDay: bleedDay, week: week, method: p.method),
    );
  }

  List<LibraryArticle> get _library => ref.read(askLibraryProvider).value?.articles ?? const [];

  /// Two questions about her own data first, then the topics that fit today.
  List<ChatOption> _starters(ChatContext ctx) {
    final mine = personalPrompts(ctx);
    return [...mine, ...starterTopics(ctx).take(5 - mine.length)];
  }

  /// The articles in Laine's last reply, so "tell me more" knows what "that" is.
  List<LibraryArticle> get _previous {
    for (final m in _msgs.reversed) {
      if (!m.user) return m.articles;
    }
    return const [];
  }

  void _greet(bool libraryReady) {
    final ctx = _context();
    final q = widget.query?.trim();
    if (!_greeted) {
      _greeted = true;
      _msgs.add(_Msg.bot(chatGreeting(ctx), options: _starters(ctx), starter: true));
      if (q != null && q.isNotEmpty) {
        _msgs.add(_Msg.user(q));
      }
    }
    if (!_queryHandled && q != null && q.isNotEmpty && (libraryReady || isCrisisQuestion(q))) {
      _queryHandled = true;
      final r = replyTo(q, _library, ctx);
      final n = r.node;
      final byId = {for (final a in _library) a.id: a};
      _msgs.add(_Msg.bot(
        n.text,
        points: n.points,
        options: n.options,
        articles: n.crisis ? const [] : (r.articles.isNotEmpty ? r.articles : [for (final id in n.articles) if (byId[id] != null) byId[id]!]),
        crisis: n.crisis,
        urgent: n.urgent,
        filipino: looksFilipino(q),
        nodeId: n.id,
      ));
      if (n.crisis || n.urgent) _bot.state = BotState.concerned;
    }
  }

  /// Adds a bot reply and starts its finite typing reveal (instant for crisis help and
  /// under reduced motion).
  void _addBot(_Msg m) {
    _msgs.add(m);
    _typingIndex = _msgs.length - 1;
    _typingSerious = m.urgent || m.crisis;
    final instant = m.crisis || MediaQuery.disableAnimationsOf(context);
    _speech = instant ? null : SpeechTrack.forReply(m.text, m.points);
    if (instant) {
      _typing.value = 1;
      _bot.state = m.crisis || m.urgent ? BotState.concerned : BotState.idle;
    } else {
      _bot.speak(0.2, serious: _typingSerious);
      _typing
        ..duration = typingDuration(m.words)
        ..forward(from: 0);
    }
    _toBottom();
  }

  void _addNode(ChatNode n, {List<LibraryArticle>? found}) {
    final byId = {for (final a in _library) a.id: a};
    _addBot(_Msg.bot(
      n.text,
      points: n.points,
      options: n.options,
      articles: found ?? [for (final id in n.articles) if (byId[id] != null) byId[id]!],
      crisis: n.crisis,
      urgent: n.urgent,
      filipino: looksFilipino(_msgs.lastWhere((m) => m.user, orElse: () => _Msg.user('')).text),
      nodeId: n.id,
    ));
  }

  void _finishTyping() {
    if (_typing.isAnimating) {
      _typing.value = 1;
      _settleBot();
      if (mounted) setState(() {});
    }
  }

  void _choose(ChatOption o, String? fromNode) {
    HapticFeedback.selectionClick();
    _finishTyping();
    setState(() {
      _msgs.add(_Msg.user(o.label));
      if (o.ask != null) {
        final r = replyTo(o.ask!, _library, _context());
        _addNode(r.node, found: r.articles);
      } else if (o.next != null) {
        _addNode(chatNode(o.next!, _context()));
      } else if (o.article != null) {
        final picked = [for (final a in _library) if (a.id == o.article) a];
        final lastUser = _msgs.lastWhere((m) => m.user, orElse: () => _Msg.user('')).text;
        _addNode(ChatNode('picked', looksFilipino(lastUser) ? 'Heto:' : 'Here it is:', options: const [anotherTopic]), found: picked);
      } else if (o.action == ChatAction.restart) {
        final ctx = _context();
        _addBot(_Msg.bot('What else can I help with?', options: _starters(ctx), starter: true));
      }
    });
    if (o.action != null && o.action != ChatAction.restart) widget.onAction(o.action!, fromNode);
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    _hasText = false;
    _listenTimer?.cancel();
    _thinkTimer?.cancel();
    _finishTyping();
    final r = replyTo(text, _library, _context(), previous: _previous);
    setState(() => _msgs.add(_Msg.user(text)));
    void answer() {
      if (!mounted) return;
      setState(() => _addNode(r.node, found: r.node.crisis ? const [] : r.articles));
    }

    // Crisis help appears at once; otherwise Laine "reads" for a short beat first.
    if (r.node.crisis || MediaQuery.disableAnimationsOf(context)) {
      answer();
    } else {
      _bot.state = BotState.thinking;
      _thinkTimer = Timer(const Duration(milliseconds: 320), answer);
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final lib = ref.watch(askLibraryProvider);
    _greet(lib.hasValue);
    final lastBot = _msgs.lastIndexWhere((m) => !m.user);

    return Column(children: [
      SheetHeader(
        title: 'Ask Laine',
        leading: Row(children: [
          LaineCompanion(key: const ValueKey('chat-companion'), mood: CompanionMood.curious, size: 56, controller: _bot),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                header: true,
                child: Text('Ask Laine', style: TextStyle(fontFamily: LaineType.display, fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)),
              ),
              // A live status line that names what the companion is doing, in words, so the
              // state never depends on animation alone.
              ListenableBuilder(
                listenable: _bot,
                builder: (context, _) => Semantics(
                  liveRegion: true,
                  child: Text(
                    switch (_bot.state) {
                      BotState.listening => 'Listening…',
                      BotState.thinking => 'Looking in the library…',
                      BotState.speaking => 'Answering',
                      BotState.concerned => 'Here with you',
                      _ => 'Private · Stays on this phone',
                    },
                    key: const ValueKey('chat-subtitle'),
                    style: TextStyle(fontSize: 13, color: c.mute),
                  ),
                ),
              ),
            ]),
          ),
          if (lib.hasValue) const SizedBox.shrink(key: ValueKey('chat-ready')),
          IconButton(
            key: const ValueKey('chat-library'),
            tooltip: 'Health library',
            onPressed: () => showLibrary(context),
            icon: Icon(Icons.menu_book_outlined, color: c.roseInk),
          ),
        ]),
      ),
      Divider(height: 1, thickness: 1, color: c.line),
      if (lib.hasError)
        Container(
          width: double.infinity,
          color: c.roseTint,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(
              child: Text('Offline library could not be loaded. Crisis help still works.',
                  style: TextStyle(fontSize: 14, color: c.roseInk)),
            ),
            TextButton(
              onPressed: () => ref.invalidate(askLibraryProvider),
              child: Text('Retry', style: TextStyle(fontWeight: FontWeight.w700, color: c.roseInk)),
            ),
          ]),
        ),
      Expanded(
        child: ListView.builder(
          key: const ValueKey('chat-list'),
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          itemCount: _msgs.length,
          itemBuilder: (context, i) {
            final m = _msgs[i];
            if (m.user) return _UserBubble(text: m.text);
            final isTypingRow = i == _typingIndex && _typing.isAnimating;
            if (isTypingRow) {
              return AnimatedBuilder(
                key: ValueKey('bot-$i'),
                animation: _typing,
                builder: (context, _) {
                  final animating = _typing.isAnimating;
                  return _BotMessage(
                    msg: m,
                    progress: _typing.value,
                    typing: animating,
                    active: i == lastBot && !animating,
                    onTap: animating ? _finishTyping : null,
                    onOption: (o) => _choose(o, m.nodeId),
                  );
                },
              );
            }
            return _BotMessage(
              key: ValueKey('bot-$i'),
              msg: m,
              progress: 1.0,
              typing: false,
              active: i == lastBot,
              onOption: (o) => _choose(o, m.nodeId),
            );
          },
        ),
      ),
      Divider(height: 1, thickness: 1, color: c.line),
      Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + MediaQuery.viewPaddingOf(context).bottom),
        child: Row(children: [
          Expanded(
            child: TextField(
              enableIMEPersonalizedLearning: false,
              key: const ValueKey('chat-input'),
              controller: _input,
              onChanged: _onTyping,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              minLines: 1,
              maxLines: 3,
              style: TextStyle(fontSize: 15, color: c.ink),
              decoration: InputDecoration(
                hintText: 'Type in English or Taglish',
                hintStyle: TextStyle(color: c.mute),
                filled: true,
                fillColor: c.card,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.inputBorder)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.inputBorder)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.roseSolid, width: 1.8)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Opacity(
            opacity: _hasText ? 1 : 0.45,
            child: RoundIconButton(
              key: const ValueKey('chat-send'),
              icon: Icons.send_rounded,
              label: 'Send',
              onPressed: _send,
              color: _hasText ? c.roseSolid : c.mute,
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: c.roseSolid, borderRadius: BorderRadius.circular(18)),
        child: Text(text, style: TextStyle(fontSize: 15, color: c.onRose)),
      ),
    );
  }
}

/// One bot reply: bottom line, bullets, articles and (only on the newest reply) its choices.
class _BotMessage extends StatelessWidget {
  const _BotMessage({
    super.key,
    required this.msg,
    required this.progress,
    required this.typing,
    required this.active,
    required this.onOption,
    this.onTap,
  });
  final _Msg msg;
  final double progress;
  final bool typing;
  final bool active;
  final ValueChanged<ChatOption> onOption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    if (msg.crisis) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const CrisisCard(),
          if (active) ..._options(context, c),
        ]),
      );
    }
    // Word-by-word reveal over the answer and its bullets.
    final words = [msg.text, ...msg.points].map((t) => t.split(' ')).toList();
    final total = words.fold<int>(0, (a, w) => a + w.length);
    var shown = typing ? (progress * total).ceil() : total;
    String take(List<String> w) {
      final n = shown.clamp(0, w.length);
      shown -= n;
      return w.take(n).join(' ');
    }

    final text = take(words.first);
    final points = [for (final w in words.skip(1)) take(w)];
    // A subtle cursor that blinks only while typing (hidden from TalkBack semantics).
    final cursorOn = typing && ((progress * 1000) ~/ 120).isEven;
    final body = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    WidgetSpan cursorSpan() => WidgetSpan(
          child: ExcludeSemantics(
            child: Text(cursorOn ? ' ▍' : '  ', style: body),
          ),
        );
    final bubble = Semantics(
      liveRegion: active && !typing,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8, right: 32),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: msg.urgent ? c.roseTint : c.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: msg.urgent ? c.roseSolid : c.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(
              TextSpan(text: text, children: [if (typing && points.every((p) => p.isEmpty)) cursorSpan()]),
              key: msg.text == text ? ValueKey('bot-text-${msg.nodeId}') : null,
              style: body.copyWith(fontWeight: msg.points.isEmpty ? FontWeight.w400 : FontWeight.w600),
            ),
            for (final (i, p) in points.indexed)
              if (p.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 8),
                      child: Container(width: 5, height: 5, decoration: BoxDecoration(color: c.roseSolid, shape: BoxShape.circle)),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(text: p, children: [
                          if (typing && i == points.lastIndexWhere((x) => x.isNotEmpty)) cursorSpan(),
                        ]),
                        style: body,
                      ),
                    ),
                  ]),
                ),
          ]),
        ),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.centerLeft, child: bubble),
      if (!typing) ...[
        for (final a in msg.articles) _ArticleCard(article: a, filipino: msg.filipino),
        if (active) ..._options(context, c),
      ],
      const SizedBox(height: 6),
    ]);
  }

  List<Widget> _options(BuildContext context, LaineColors c) => [
        if (msg.options.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in msg.options)
                LaineChip(key: ValueKey('chat-option-${o.label}'), label: o.label, on: false, onTap: () => onOption(o)),
            ]),
          ),
        if (msg.starter)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            // Sized to its label, like the other suggestions (the column stretches).
            child: Align(
              alignment: Alignment.centerLeft,
              child: LaineChip(
                key: const ValueKey('chat-pattern-check'),
                label: 'Check your symptom patterns',
                on: false,
                tone: Tone.sage,
                onTap: () => onOption(const ChatOption('Check your symptom patterns', action: ChatAction.patternCheck)),
              ),
            ),
          ),
        if (msg.starter)
          Builder(builder: (context) {
            final shown = msg.options.map((o) => o.next).toSet();
            final more = [for (final o in quickTopics) if (!shown.contains(o.next)) o];
            if (more.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text('More topics', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.mute)),
              ),
              // The right edge fades so a cut-off chip reads as "scroll for more".
              ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                  stops: [0, 0.86, 1],
                ).createShader(r),
                blendMode: BlendMode.dstIn,
                child: SingleChildScrollView(
                  key: const ValueKey('chat-more-topics'),
                  padding: const EdgeInsets.only(right: 40),
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var i = 0; i < more.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      LaineChip(
                        key: ValueKey('chat-option-${more[i].label}'),
                        label: more[i].label,
                        on: false,
                        onTap: () => onOption(more[i]),
                      ),
                    ],
                  ]),
                ),
              ),
            ]);
          }),
      ];
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article, this.filipino = false});
  final LibraryArticle article;
  final bool filipino;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final a = article;
    final tl = filipino ? a.filipino : null;
    final body = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    return Container(
      key: ValueKey('chat-article-${a.id}'),
      margin: const EdgeInsets.only(bottom: 8, right: 32),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(LaineRadius.tile)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tl?.title ?? a.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
        if (tl != null)
          Padding(
            key: ValueKey('chat-article-tl-${a.id}'),
            padding: const EdgeInsets.only(top: 2),
            child: Text(tl.reviewed ? 'Filipino' : 'Draft translation · not yet clinically reviewed',
                style: TextStyle(fontSize: 13, color: c.mute)),
          ),
        const SizedBox(height: 4),
        if (a.answer != null) ...[
          Text(tl?.answer ?? a.answer!, style: body),
          for (final p in tl?.points ?? a.points)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Container(width: 5, height: 5, decoration: BoxDecoration(color: c.sage, shape: BoxShape.circle)),
                ),
                Expanded(child: Text(p, style: body)),
              ]),
            ),
        ] else
          Text(a.body, style: body),
        const SizedBox(height: 6),
        InkWell(
          key: ValueKey('chat-article-open-${a.id}'),
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            tapFeedback();
            showArticle(context, a, filipino: tl != null);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Icon(Icons.menu_book_outlined, size: 16, color: c.sageInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    a.sources.isEmpty ? 'Read full article' : 'Read full article · ${a.sources.map((s) => s.org).toSet().join(' · ')}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sageInk),
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: c.sageInk),
              ]),
            ),
          ),
        ),
        Text('${a.reviewLine} · $articleFooter', style: TextStyle(fontSize: 13, color: c.mute)),
      ]),
    );
  }
}
