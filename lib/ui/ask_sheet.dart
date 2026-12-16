import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/ask.dart';
import '../engine/catalog.dart' show LogCategory;
import '../engine/chat.dart';
import '../engine/copy.dart';
import '../engine/models.dart';
import '../engine/rules.dart' show pregnancyWeek;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'logger_sheet.dart';
import 'report_sheet.dart';
import 'today_screen.dart' show CrisisCard;
import 'widgets.dart';

/// The library bundled with the app. Loaded from the APK's assets, never from the network.
final askLibraryProvider = FutureProvider<AskLibrary>(
  (ref) async => AskLibrary.fromJson(await rootBundle.loadString(libraryAssetPath)),
);

/// Opens the guided Ask Laine chat. Actions such as "Open Doctor Report" close the chat and
/// open the target from [context].
Future<void> showAskSheet(BuildContext context) {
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
      case ChatAction.restart:
        break;
    }
  }

  return showLaineRawSheet<void>(
    context,
    full: true,
    builder: (sheetContext) => AskChat(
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
        options = const [],
        articles = const [],
        crisis = false,
        urgent = false,
        nodeId = null;

  _Msg.bot(this.text, {this.options = const [], this.articles = const [], this.crisis = false, this.urgent = false, this.nodeId})
      : user = false;

  final bool user;
  final String text;
  final List<ChatOption> options;
  final List<LibraryArticle> articles;
  final bool crisis;
  final bool urgent;
  final String? nodeId;
}

class AskChat extends ConsumerStatefulWidget {
  const AskChat({super.key, required this.onAction});
  final void Function(ChatAction action, String? nodeId) onAction;

  @override
  ConsumerState<AskChat> createState() => _AskChatState();
}

class _AskChatState extends ConsumerState<AskChat> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];

  @override
  void dispose() {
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
      bleedDay = u.bleedDay;
    }
    final week = s.mode == LifeMode.pregnant && s.lmpDay != null ? pregnancyWeek(s.lmpDay!, today) : null;
    return ChatContext(
      mode: s.mode,
      cycleDay: p.live ? p.cycleDay : null,
      pregnancyWeek: week,
      needsData: p.needsData,
      bodyText: bodyToday(mode: s.mode, needsData: p.needsData, phase: phase, bleedDay: bleedDay, week: week),
    );
  }

  List<LibraryArticle> get _library => ref.read(askLibraryProvider).value?.articles ?? const [];

  void _greet() {
    if (_msgs.isNotEmpty) return;
    _msgs.add(_Msg.bot(chatGreeting(_context()), options: quickTopics));
  }

  void _addNode(ChatNode n, {List<LibraryArticle>? found}) {
    final byId = {for (final a in _library) a.id: a};
    _msgs.add(_Msg.bot(
      n.text,
      options: n.options,
      articles: found ?? [for (final id in n.articles) if (byId[id] != null) byId[id]!],
      crisis: n.crisis,
      urgent: n.urgent,
      nodeId: n.id,
    ));
    _toBottom();
  }

  void _choose(ChatOption o, String? fromNode) {
    setState(() {
      _msgs.add(_Msg.user(o.label));
      if (o.next != null) {
        _addNode(chatNode(o.next!, _context()));
      } else if (o.action == ChatAction.restart) {
        _msgs.add(_Msg.bot('What else can I help with?', options: quickTopics));
        _toBottom();
      }
    });
    if (o.action != null && o.action != ChatAction.restart) widget.onAction(o.action!, fromNode);
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    setState(() {
      _msgs.add(_Msg.user(text));
      final r = replyTo(text, _library, _context());
      _addNode(r.node, found: r.node.crisis ? const [] : r.articles);
    });
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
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
    final status = lib.value?.status ?? libraryReviewStatus;
    _greet();
    final lastBot = _msgs.lastIndexWhere((m) => !m.user);

    return Column(children: [
      SheetHeader(
        title: 'Ask Laine',
        leading: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
            child: Icon(Icons.chat_bubble_outline, size: 18, color: c.roseInk),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ask Laine', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c.ink)),
              Text('Offline · ${lib.value?.articles.length ?? 0} articles · Does not diagnose',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.mute)),
            ]),
          ),
        ]),
      ),
      Divider(height: 1, thickness: 1, color: c.line),
      Expanded(
        child: ListView.builder(
          key: const ValueKey('chat-list'),
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          itemCount: _msgs.length,
          itemBuilder: (context, i) => _Bubble(
            msg: _msgs[i],
            active: i == lastBot,
            status: status,
            onOption: (o) => _choose(o, _msgs[i].nodeId),
          ),
        ),
      ),
      Container(
        decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
        padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.viewPaddingOf(context).bottom),
        child: Row(children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: c.line)),
              child: TextField(
                key: const ValueKey('chat-input'),
                controller: _input,
                minLines: 1,
                maxLines: 4,
                cursorOpacityAnimates: false,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: TextStyle(fontSize: 16, color: c.ink),
                decoration: InputDecoration.collapsed(
                  hintText: 'Ask in English or Taglish…',
                  hintStyle: TextStyle(color: c.mute),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Send',
            excludeSemantics: true,
            child: GestureDetector(
              key: const ValueKey('chat-send'),
              onTap: _send,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: c.roseSolid, shape: BoxShape.circle),
                child: Icon(Icons.send_rounded, size: 20, color: c.onRose),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.active, required this.status, required this.onOption});
  final _Msg msg;
  final bool active;
  final String status;
  final ValueChanged<ChatOption> onOption;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    if (msg.user) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: c.roseSolid,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(6),
            ),
          ),
          child: Text(msg.text, style: TextStyle(fontSize: 15, height: 1.4, color: c.onRose)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (msg.crisis) ...[const CrisisCard(), const SizedBox(height: 10)],
        Container(
          margin: const EdgeInsets.only(right: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: msg.urgent ? c.roseTint : c.card,
            border: Border.all(color: msg.urgent ? c.roseSolid : c.line),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20),
            ),
          ),
          child: Text(msg.text, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
        ),
        for (final a in msg.articles)
          Container(
            key: ValueKey('chat-article-${a.id}'),
            margin: const EdgeInsets.only(top: 8, right: 24),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 4),
              Text(a.body, style: TextStyle(fontSize: 14.5, height: 1.45, color: c.ink)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _Tag(text: status, tone: Tone.peach),
                const _Tag(text: 'Does not diagnose', tone: Tone.sage),
              ]),
            ]),
          ),
        if (msg.options.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in msg.options)
              Opacity(
                opacity: active ? 1 : 0.5,
                child: IgnorePointer(
                  ignoring: !active,
                  child: LaineChip(
                    key: ValueKey('chat-option-${o.label}'),
                    label: o.label,
                    on: false,
                    onTap: () => onOption(o),
                  ),
                ),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.tone});
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.inkFor(tone))),
    );
  }
}
