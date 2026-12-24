import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'state/onboarding_state.dart';
import 'state/session.dart';
import 'theme/laine_theme.dart';
import 'ui/lock_screen.dart';
import 'ui/onboarding.dart';
import 'ui/painters.dart';
import 'ui/partner_screens.dart';
import 'ui/shell.dart';

class LaineApp extends ConsumerStatefulWidget {
  const LaineApp({super.key});

  @override
  ConsumerState<LaineApp> createState() => _LaineAppState();
}

/// Root navigator: every sheet and sub-screen closes the moment the vault locks, so nothing
/// from the vault stays on screen over the lock screen.
final GlobalKey<NavigatorState> laineNavigatorKey = GlobalKey<NavigatorState>();

class _LaineAppState extends ConsumerState<LaineApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Lock the moment Laine leaves the screen: the database closes and app state is cleared.
    _lifecycle = AppLifecycleListener(
      onHide: () => ref.read(sessionProvider.notifier).onAppHidden(),
      onShow: () => ref.read(sessionProvider.notifier).onAppShown(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => s.phase), (prev, next) {
      if (prev == SessionPhase.unlocked && next != SessionPhase.unlocked) {
        laineNavigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
    });
    final phase = ref.watch(sessionProvider.select((s) => s.phase));
    final dusk = ref.watch(sessionProvider.select((s) => s.dusk));
    return MaterialApp(
      title: ref.watch(sessionProvider.select((s) => s.disguised)) ? 'Notes' : 'Laine',
      debugShowCheckedModeBanner: false,
      theme: LaineTheme.of(dusk: dusk),
      // Theme switches are instant: no color lerp on every frame.
      themeAnimationDuration: Duration.zero,
      navigatorKey: laineNavigatorKey,
      home: _Root(phase: phase),
    );
  }
}

class _Root extends ConsumerWidget {
  const _Root({required this.phase});
  final SessionPhase phase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarding = ref.watch(onboardingProvider);
    final partnerOnly = ref.watch(sessionProvider.select((s) => s.partnerOnly && !s.sample));
    final child = switch (phase) {
      SessionPhase.booting => ColoredBox(
          key: const ValueKey('boot'),
          color: context.laine.bg,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LaineMark(color: context.laine.rose, size: 52),
                const SizedBox(height: 12),
                Text(
                  'Laine',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: context.laine.ink,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      SessionPhase.setup when onboarding.step == OnboardingStep.pin => const LockScreen(key: ValueKey('setup'), setup: true),
      SessionPhase.setup => const OnboardingScreen(key: ValueKey('onboarding')),
      SessionPhase.locked => const LockScreen(key: ValueKey('lock'), setup: false),
      SessionPhase.unlocked when partnerOnly => const PartnerHome(key: ValueKey('partner-home')),
      SessionPhase.unlocked => const HomeShell(key: ValueKey('home')),
    };
    // One 220 ms cross-fade (Opacity only); instant under reduced motion.
    return AnimatedSwitcher(
      duration: context.motion(220),
      transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
      child: child,
    );
  }
}
