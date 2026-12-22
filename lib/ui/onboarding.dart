import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../state/onboarding_state.dart';
import '../theme/laine_theme.dart';
import 'companion.dart';
import 'flo_wizard.dart';
import 'widgets.dart';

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
      OnboardingStep.welcome => (_welcome(context, c, n), _welcomeActions(n)),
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
          const SizedBox(height: 24),
          const Center(child: LaineCompanion(key: ValueKey('onboarding-companion'), mood: CompanionMood.happy, size: 124, greet: true)),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text('Welcome to Laine',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: c.ink)),
          ),
          const SizedBox(height: 8),
          Text('Private by design. Stored only on this phone.',
              key: const ValueKey('privacy-promise'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: c.mute)),
          const SizedBox(height: 28),
          // What a new person most wants to know before typing anything personal.
          for (final (icon, tone, title, text) in const [
            (Icons.lock_outline, Tone.sage, 'Locked with your PIN', 'Your entries are encrypted on this phone.'),
            (Icons.visibility_off_outlined, Tone.mauve, 'No account, ads or tracking', 'Tracking and predictions work offline.'),
            (Icons.tune, Tone.rose, 'You choose what to share', 'Nothing goes to a partner or doctor unless you send it.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: MergeSemantics(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: c.tintFor(tone), shape: BoxShape.circle),
                    child: Icon(icon, size: 20, color: c.inkFor(tone)),
                  ),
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
        ],
      );

  Widget _welcomeActions(OnboardingNotifier n) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PillButton(
          key: const ValueKey('onboarding-track'),
          label: 'Track my cycle / health',
          big: true,
          onPressed: () => n.go(OnboardingStep.lifeStage),
        ),
        const SizedBox(height: 10),
        PillButton(
          key: const ValueKey('onboarding-partner'),
          label: "I'm a partner (enter invite code)",
          kind: PillKind.line,
          big: true,
          onPressed: () => n.choosePartner(true),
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
            child: Text('What are you tracking?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.ink)),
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
          child: Text('Add your history', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.ink)),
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
