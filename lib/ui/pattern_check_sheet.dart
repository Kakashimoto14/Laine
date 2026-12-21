import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;
import '../engine/pattern_check.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'report_sheet.dart';
import 'widgets.dart';

/// Inputs for the pre-fill, read from the open vault.
PatternInputs patternInputsOf(TodayModel m) => PatternInputs(
      logs: m.snapshot.logs.values.toList(),
      starts: m.snapshot.starts,
      cycleLengths: m.cycleLengths,
      intimacy: m.snapshot.showIntimacy ? m.snapshot.intimacy : const [],
      pmdd: m.pmdd,
    );

/// Guided Symptom Pattern Check: pick a check, answer 5–6 questions (pre-filled from logs),
/// see a non-diagnostic result whose questions go into the OB-GYN report.
Future<void> showPatternCheck(BuildContext context, {PatternKind? kind}) => showLaineSheet<void>(
      context,
      title: 'Check your symptom patterns',
      full: true,
      scroll: false,
      builder: (_) => PatternCheckFlow(initial: kind),
    );

class PatternCheckFlow extends ConsumerStatefulWidget {
  const PatternCheckFlow({super.key, this.initial});
  final PatternKind? initial;

  @override
  ConsumerState<PatternCheckFlow> createState() => _PatternCheckFlowState();
}

class _PatternCheckFlowState extends ConsumerState<PatternCheckFlow> {
  PatternKind? _kind;
  Map<String, bool?> _answers = {};
  Map<String, (bool, String)> _prefill = {};
  PatternResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) _load(widget.initial!);
  }

  void _start(PatternKind k) => setState(() => _load(k));

  // Also called from initState, where setState is not allowed yet.
  void _load(PatternKind k) {
    final m = ref.read(todayModelProvider);
    final saved = m?.snapshot.patternChecks[k];
    final pre = m == null ? <String, (bool, String)>{} : prefillPatternCheck(k, patternInputsOf(m));
    _kind = k;
    _prefill = pre;
    _answers = {
      for (final q in patternCheckFor(k).questions) q.id: saved?.answers[q.id] ?? pre[q.id]?.$1,
    };
    _result = null;
  }

  Map<String, bool> get _resolvedAnswers => {for (final e in _answers.entries) e.key: e.value == true};

  Future<void> _finish() async {
    final k = _kind!;
    final resolved = _resolvedAnswers;
    await ref.read(sessionProvider.notifier).savePatternCheck(k, resolved);
    if (mounted) setState(() => _result = evaluatePatternCheck(k, resolved));
  }

  void _goBack() {
    if (_result != null) {
      setState(() => _result = null);
    } else if (_kind != null) {
      setState(() => _kind = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final k = _kind;
    if (k == null) {
      final saved = ref.watch(sessionProvider.select((s) => s.snapshot?.patternChecks ?? const {}));
      return StickyActions(body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('A few quick questions, pre-filled from your logs. The result lists questions to bring to your OB-GYN.',
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
        const SizedBox(height: 4),
        Text(patternDisclaimer, style: TextStyle(fontSize: 13, color: c.mute)),
        const SizedBox(height: 16),
        for (final d in patternCheckDefs)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: LaineCard(
              key: ValueKey('pattern-kind-${d.kind.name}'),
              tone: Tone.sage,
              onTap: () => _start(d.kind),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                    const SizedBox(height: 4),
                    Text(
                      saved[d.kind] == null
                          ? d.intro
                          : saved[d.kind]!.questions.isEmpty
                              ? 'Checked · nothing added to your report'
                              : 'Checked · ${saved[d.kind]!.questions.length} questions in your report',
                      style: TextStyle(fontSize: 14, color: c.mute),
                    ),
                  ]),
                ),
                Icon(Icons.chevron_right, color: c.mute),
              ]),
            ),
          ),
      ]));
    }
    final def = patternCheckFor(k);
    final r = _result;
    if (r != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goBack();
        },
        child: StickyActions(
          actions: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (r.worthDiscussing) ...[
              PillButton(
                key: const ValueKey('pattern-open-report'),
                label: 'Open OB-GYN report',
                icon: Icons.description_outlined,
                big: true,
                onPressed: () {
                  final nav = Navigator.of(context);
                  final ctx = nav.context;
                  nav.pop();
                  showReportSheet(ctx);
                },
              ),
              const SizedBox(height: 8),
            ],
            PillButton(
              key: const ValueKey('pattern-another'),
              label: 'Check another pattern',
              kind: PillKind.line,
              onPressed: () => setState(() => _kind = null),
            ),
          ]),
          body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
              header: true,
              child: Text(def.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink)),
            ),
            const SizedBox(height: 12),
            LaineCard(
              key: const ValueKey('pattern-result'),
              tone: r.worthDiscussing ? Tone.peach : Tone.sage,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.worthDiscussing ? 'Patterns worth discussing with an OB-GYN' : 'Nothing urgent stands out',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                const SizedBox(height: 6),
                Text(r.summary, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
              ]),
            ),
            if (r.doctorQuestions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text('Questions for your doctor', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
              ),
              const SizedBox(height: 6),
              for (final q in r.doctorQuestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $q', style: TextStyle(fontSize: 14.5, height: 1.4, color: c.ink)),
                ),
            ],
            const SizedBox(height: 8),
            Text('This check is not a diagnosis. Only a doctor can diagnose a condition.', style: TextStyle(fontSize: 13, color: c.mute)),
          ]),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: StickyActions(
        actions: PillButton(key: const ValueKey('pattern-finish'), label: 'See my result', big: true, onPressed: _finish),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PillButton(
                key: const ValueKey('pattern-back'),
                label: '‹ All checks',
                kind: PillKind.line,
                onPressed: _goBack,
              ),
            ),
          ),
          Semantics(
            header: true,
            child: Text(def.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink)),
          ),
          const SizedBox(height: 4),
          Text(patternDisclaimer, style: TextStyle(fontSize: 13, color: c.mute)),
          const SizedBox(height: 12),
          for (final (i, q) in def.questions.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i + 1}. ${q.text}', style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: c.ink)),
                if (_prefill[q.id] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('From your logs: ${_prefill[q.id]!.$2}',
                        key: ValueKey('pattern-prefill-${q.id}'), style: TextStyle(fontSize: 13, color: c.inkFor(Tone.sage))),
                  ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  LaineChip(
                    key: ValueKey('pattern-q-${q.id}-yes'),
                    label: 'Yes',
                    on: _answers[q.id] == true,
                    tone: Tone.peach,
                    onTap: () => setState(() => _answers[q.id] = true),
                  ),
                  LaineChip(
                    key: ValueKey('pattern-q-${q.id}-no'),
                    label: 'No',
                    on: _answers[q.id] == false,
                    tone: Tone.sage,
                    onTap: () => setState(() => _answers[q.id] = false),
                  ),
                ]),
              ]),
            ),
        ]),
      ),
    );
  }
}
