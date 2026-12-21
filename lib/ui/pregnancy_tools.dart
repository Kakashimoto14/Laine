import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;
import '../engine/dates.dart';
import '../engine/pregnancy_tools.dart';
import '../engine/rules.dart' show Crisis;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'native.dart';
import 'widgets.dart';

/// Contraction timer from week 34 (or when she turns it on) plus the pregnancy weight log.
class PregnancyToolsCard extends ConsumerStatefulWidget {
  const PregnancyToolsCard({super.key, required this.week});
  final int week;

  @override
  ConsumerState<PregnancyToolsCard> createState() => _PregnancyToolsCardState();
}

class _PregnancyToolsCardState extends ConsumerState<PregnancyToolsCard> {
  bool _timerOn = false;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final weights = ref.watch(sessionProvider.select((s) => s.snapshot?.weights ?? const <(int, double)>[]));
    final showTimer = widget.week >= 34 || _timerOn;
    final last = weights.isEmpty ? null : weights.last;
    final change = weights.length > 1 ? weights.last.$2 - weights.first.$2 : null;
    return LaineCard(
      key: const ValueKey('pregnancy-tools'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CardTitle('Pregnancy tools', icon: Icons.handyman_outlined, tone: Tone.mauve),
        Text(
          last == null
              ? 'Weight: not logged yet'
              : 'Weight: ${last.$2.toStringAsFixed(1)} kg on ${fmtDay(last.$1)}'
                  '${change == null ? '' : ' · ${change >= 0 ? '+' : ''}${change.toStringAsFixed(1)} kg so far'}',
          key: const ValueKey('weight-summary'),
          style: TextStyle(fontSize: 15, color: c.ink),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillButton(
            key: const ValueKey('weight-log'),
            label: 'Log weight',
            kind: PillKind.line,
            icon: Icons.monitor_weight_outlined,
            onPressed: () => showWeightSheet(context),
          ),
          if (showTimer)
            PillButton(
              key: const ValueKey('contraction-open'),
              label: 'Contraction timer',
              icon: Icons.timer_outlined,
              onPressed: () => showContractionTimer(context),
            ),
        ]),
        if (widget.week < 34)
          LaineSwitchRow(
            key: const ValueKey('contraction-toggle'),
            label: 'Show contraction timer',
            hint: 'It appears on its own from week 34',
            value: _timerOn,
            onChanged: (v) => setState(() => _timerOn = v),
          ),
      ]),
    );
  }
}

Future<void> showWeightSheet(BuildContext context) => showLaineSheet<void>(
      context,
      title: 'Log weight',
      scroll: false,
      builder: (_) => const _WeightForm(),
    );

class _WeightForm extends ConsumerStatefulWidget {
  const _WeightForm();

  @override
  ConsumerState<_WeightForm> createState() => _WeightFormState();
}

class _WeightFormState extends ConsumerState<_WeightForm> {
  final _kg = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _kg.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = double.tryParse(_kg.text.trim().replaceAll(',', '.'));
    if (v == null || v < 30 || v > 250) {
      setState(() => _error = 'Enter your weight in kg, for example 58.5');
      return;
    }
    await ref.read(sessionProvider.notifier).logWeight(v);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return StickyActions(
      actions: PillButton(key: const ValueKey('weight-save'), label: 'Save', big: true, onPressed: _save),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text("Today's weight in kilograms. It goes into your OB-GYN report.", style: TextStyle(fontSize: 15, color: c.ink)),
      const SizedBox(height: 12),
      TextField(
        enableIMEPersonalizedLearning: false,
        key: const ValueKey('weight-input'),
        controller: _kg,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        cursorOpacityAnimates: false,
        decoration: InputDecoration(suffixText: 'kg', errorText: _error, border: const OutlineInputBorder()),
        onSubmitted: (_) => _save(),
      ),
    ]),
    );
  }
}

Future<void> showContractionTimer(BuildContext context) => showLaineSheet<void>(
      context,
      title: 'Contraction timer',
      full: true,
      builder: (_) => const ContractionTimer(),
    );

/// Start/Stop timing with a once-a-second label update only while a contraction is timed.
class ContractionTimer extends ConsumerStatefulWidget {
  const ContractionTimer({super.key, this.clock});

  /// Injected clock for tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<ContractionTimer> createState() => _ContractionTimerState();
}

class _ContractionTimerState extends ConsumerState<ContractionTimer> {
  DateTime? _start;
  Timer? _tick;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    HapticFeedback.mediumImpact();
    final s = _start;
    if (s == null) {
      setState(() => _start = _now());
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
      final end = _now();
      setState(() => _start = null);
      await ref.read(sessionProvider.notifier).addContraction(s, end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final list = ref.watch(sessionProvider.select((s) => s.snapshot?.contractions ?? const <Contraction>[]));
    final stats = contractionStats(list, now: _now());
    final running = _start != null;
    final done = [for (final x in list) if (x.end != null) x]..sort((a, b) => b.start.compareTo(a.start));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
        child: Text(
          running ? formatDuration(_now().difference(_start!)) : 'Ready',
          key: const ValueKey('contraction-clock'),
          style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
      const SizedBox(height: 12),
      PillButton(
        key: const ValueKey('contraction-toggle-button'),
        label: running ? 'Stop' : 'Start contraction',
        big: true,
        onPressed: _toggle,
      ),
      const SizedBox(height: 16),
      LaineCard(
        tone: stats.meets511 ? Tone.rose : Tone.sage,
        ring: stats.meets511,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (stats.count > 0) ...[
            Text(
              '${stats.count} timed · avg ${formatDuration(stats.avgDuration!)} long'
              '${stats.avgInterval == null ? '' : ' · every ${formatDuration(stats.avgInterval!)}'}',
              key: const ValueKey('contraction-stats'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
            ),
            const SizedBox(height: 6),
          ],
          Text(stats.guidance, key: const ValueKey('contraction-guidance'), style: TextStyle(fontSize: 14.5, height: 1.4, color: c.ink)),
        ]),
      ),
      const SizedBox(height: 12),
      for (final (i, x) in done.take(8).indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            '${TimeOfDay.fromDateTime(x.start).format(context)} · ${formatDuration(x.duration!)}'
            '${i + 1 < done.length ? ' · ${formatDuration(x.start.difference(done[i + 1].start))} apart' : ''}',
            style: TextStyle(fontSize: 14, color: c.mute),
          ),
        ),
      if (done.isNotEmpty)
        TextButton(
          key: const ValueKey('contraction-clear'),
          onPressed: () => ref.read(sessionProvider.notifier).clearContractions(),
          child: Text('Clear timings', style: TextStyle(color: c.roseSolid, fontWeight: FontWeight.w600)),
        ),
    ]);
  }
}

/// Shown on Today for 12 weeks after "Pregnancy ended / loss".
class LossSupportCard extends StatelessWidget {
  const LossSupportCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return LaineCard(
      key: const ValueKey('loss-support'),
      tone: Tone.mauve,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle(lossSupportTitle, icon: Icons.favorite_border, tone: Tone.mauve),
        for (final line in lossSupportBody)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(line, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
          ),
        const SizedBox(height: 4),
        Text('If you feel overwhelmed, free support is a call away:',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
        const SizedBox(height: 8),
        for (final line in Crisis.lines) ...[
          Text(line.name, style: TextStyle(fontSize: 14, color: c.ink)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final n in line.numbers)
              PillButton(label: 'Call $n', kind: PillKind.line, semanticsLabel: 'Call $n', onPressed: () => dial(n)),
          ]),
          const SizedBox(height: 10),
        ],
      ]),
    );
  }
}

/// You → Health while pregnant: "Baby was born" or "Pregnancy ended / loss".
Future<void> confirmEndPregnancy(BuildContext context, WidgetRef ref, {required bool loss}) async {
  final c = context.laine;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(loss ? 'Pregnancy ended' : 'Baby was born'),
      content: Text(loss
          ? 'We are so sorry. Laine will leave pregnancy mode, turn off baby updates and reminders, and show gentle recovery support. Your history stays on this phone.'
          : 'Laine will switch to After birth, with recovery tips and postpartum check-ins.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Cancel', style: TextStyle(color: c.mute))),
        TextButton(
          key: const ValueKey('end-pregnancy-confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text('Continue', style: TextStyle(color: c.roseSolid, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  if (ok == true) await ref.read(sessionProvider.notifier).endPregnancy(loss: loss);
}
