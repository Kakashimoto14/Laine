import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../state/onboarding_state.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'companion.dart';
import 'flo_wizard.dart';
import 'painters.dart';
import 'widgets.dart';
import 'yarn_dial.dart';

/// Warm 60-second first run: welcome and privacy promise, then life stage and history.
/// The PIN step (LockScreen setup) comes last and creates the vault.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final o = ref.watch(onboardingProvider);
    final n = ref.read(onboardingProvider.notifier);
    final (body, actions) = switch (o.step) {
      OnboardingStep.welcome => (_welcome(context, c, n), _welcomeActions(ref, n)),
      OnboardingStep.lifeStage => (_lifeStage(context, c, o, n), _lifeStageActions(n)),
      _ => (_history(context, c, o, n), _historyActions(c, o, n)),
    };
    final index = o.step.index + 1;
    return PopScope(
      canPop: o.step == OnboardingStep.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && o.step != OnboardingStep.welcome) n.back();
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          child: Column(children: [
            if (o.step != OnboardingStep.welcome)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                child: Row(children: [
                  IconButton(
                    key: const ValueKey('onboarding-back'),
                    tooltip: 'Back',
                    onPressed: n.back,
                    icon: Icon(Icons.arrow_back, color: c.ink),
                  ),
                  const Spacer(),
                  Text('Step $index of 4', style: TextStyle(fontSize: 13, color: c.mute)),
                ]),
              ),
            Expanded(
              child: ListView(
                key: ValueKey('onboarding-${o.step.name}'),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                children: [body],
              ),
            ),
            // Primary actions stay pinned above the fold on every step.
            ActionBar(child: actions),
          ]),
        ),
      ),
    );
  }

  Widget _welcome(BuildContext context, LaineColors c, OnboardingNotifier n) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            LaineMark(color: c.rose, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Laine',
                  style: TextStyle(fontFamily: LaineType.display, fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)),
            ),
            const LaineCompanion(key: ValueKey('onboarding-companion'), mood: CompanionMood.happy, size: 72, greet: true),
          ]),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text('Know your cycle.\nKeep it private.',
                style: TextStyle(
                    fontFamily: LaineType.display, fontSize: 32, height: 1.12, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: c.ink)),
          ),
          const SizedBox(height: 10),
          Text('Private by design. Stored only on this phone.',
              key: const ValueKey('privacy-promise'),
              style: TextStyle(fontSize: 16, height: 1.4, color: c.mute)),
          const SizedBox(height: 16),
          const _Preview(),
          const SizedBox(height: 20),
          // What a new person most wants to know before typing anything personal.
          for (final (icon, tone, title, text) in const [
            (Icons.lock_outline, Tone.sage, 'Locked with your PIN', 'Your entries are encrypted on this phone.'),
            (Icons.visibility_off_outlined, Tone.mauve, 'No account, ads or tracking', 'Tracking and predictions work offline.'),
            (Icons.tune, Tone.rose, 'You choose what to share', 'Nothing goes to a partner or doctor unless you send it.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: MergeSemantics(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, size: 24, color: c.inkFor(tone)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                      const SizedBox(height: 2),
                      Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: c.mute)),
                    ]),
                  ),
                ]),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('onboarding-partner'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                foregroundColor: c.roseInk,
              ),
              onPressed: () => n.choosePartner(true),
              child: const Text("I'm a partner with an invite code", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      );

  Widget _welcomeActions(WidgetRef ref, OnboardingNotifier n) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PillButton(
          key: const ValueKey('onboarding-track'),
          label: 'Track my cycle',
          big: true,
          onPressed: () => n.go(OnboardingStep.lifeStage),
        ),
        const SizedBox(height: 10),
        PillButton(
          key: const ValueKey('onboarding-sample'),
          label: 'Look around with sample data',
          kind: PillKind.line,
          big: true,
          onPressed: ref.read(sessionProvider.notifier).openSample,
        ),
      ]);

  Widget _lifeStageActions(OnboardingNotifier n) =>
      PillButton(key: const ValueKey('onboarding-next'), label: 'Continue', big: true, onPressed: () => n.go(OnboardingStep.history));

  Widget _historyActions(LaineColors c, OnboardingState o, OnboardingNotifier n) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillButton(
            key: const ValueKey('onboarding-continue'),
            label: o.history == null ? 'Start fresh' : 'Continue',
            big: true,
            kind: o.history == null ? PillKind.line : PillKind.solid,
            onPressed: () => n.go(OnboardingStep.pin),
          ),
          const SizedBox(height: 8),
          Text('Next: create your PIN. Your history is saved only after your vault is created.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
        ],
      );

  Widget _lifeStage(BuildContext context, LaineColors c, OnboardingState o, OnboardingNotifier n) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('What are you tracking?', style: TextStyle(fontFamily: LaineType.display, fontSize: 28, fontWeight: FontWeight.w700, color: c.ink)),
          ),
          const SizedBox(height: 4),
          Text('You can change this any time.', style: TextStyle(fontSize: 15, color: c.mute)),
          const SizedBox(height: 16),
          for (final st in lifeStages) ...[
            Semantics(
              selected: st.mode == o.mode,
              child: LaineCard(
                key: ValueKey('onboarding-stage-${st.mode.name}'),
                ring: st.mode == o.mode,
                onTap: () => n.setMode(st.mode),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(st.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                      Text(st.note, style: TextStyle(fontSize: 14, color: c.mute)),
                    ]),
                  ),
                  if (st.mode == o.mode) Icon(Icons.check_circle, color: c.roseSolid),
                ]),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      );

  Widget _history(BuildContext context, LaineColors c, OnboardingState o, OnboardingNotifier n) {
    final h = o.history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Add your history', style: TextStyle(fontFamily: LaineType.display, fontSize: 28, fontWeight: FontWeight.w700, color: c.ink)),
        ),
        const SizedBox(height: 4),
        Text('Past periods make your first predictions sharper.', style: TextStyle(fontSize: 15, color: c.mute)),
        const SizedBox(height: 16),
        LaineCard(
          key: const ValueKey('onboarding-flo'),
          tone: h == null ? null : Tone.sage,
          onTap: () => showSwitchFromFlo(context, onPlan: n.setHistory),
          child: Row(children: [
            Icon(h == null ? Icons.sync_alt : Icons.check_circle, color: h == null ? c.peachInk : c.sageInk),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(h == null ? 'Switch from Flo' : 'History ready', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                Text(h == null ? '30-second quick-tap or import your Flo file' : h.summary,
                    style: TextStyle(fontSize: 14, color: c.mute)),
              ]),
            ),
            if (h != null)
              RoundIconButton(
                icon: Icons.close,
                label: 'Remove imported history',
                color: c.sageInk,
                onPressed: () => n.setHistory(null),
              ),
          ]),
        ),
      ],
    );
  }
}

/// The product on the first screen: the real dial from Today, on a made-up cycle she can drag
/// through. The days match what the sample shows, so opening it feels like the same place.
class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  static const int _bled = 4, _next = 30;
  static const (int, int) _fertile = (8, 21), _expected = (27, 33);
  int _day = 13;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final left = _next - _day;
    final (tone, big, sub) = _day <= _bled
        ? (Tone.rose, 'Day $_day', 'of the period')
        : _day >= _expected.$1
            ? (Tone.rose, 'Any day', 'the period could start')
            : (_day >= _fertile.$1 && _day <= _fertile.$2 ? Tone.sage : Tone.peach, '$left days', 'until the next period');
    return YarnDial(
      key: const ValueKey('onboarding-preview'),
      maxSize: 240,
      length: _expected.$2,
      day: _day,
      bled: _bled,
      fertile: _fertile,
      expected: _expected,
      level: (_day / _next).clamp(0.08, 0.94).toDouble(),
      tone: tone,
      label: 'Example cycle',
      value: 'Day $_day. $big $sub.',
      onDay: (d) => setState(() => _day = d),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Example · drag me', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.inkFor(tone))),
        Text(big,
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: LaineType.display, fontSize: 32, height: 1.2, fontWeight: FontWeight.w800, color: c.ink)),
        Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.3, color: c.ink)),
      ]),
    );
  }
}
