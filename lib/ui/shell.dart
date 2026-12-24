import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/vault_service.dart' show VaultKind;
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../state/onboarding_state.dart';
import '../state/partner_state.dart';
import '../state/session.dart';
import '../state/update_state.dart';
import '../state/ui_state.dart';
import '../theme/laine_theme.dart';
import 'ask_button.dart';
import 'calendar_tab.dart';
import 'insights_tab.dart';
import 'logger_sheet.dart';
import 'today_screen.dart';
import 'widgets.dart';
import 'you_tab.dart';

/// The unlocked app: a large page title with the life stage and lock beside it, four tabs kept alive in an IndexedStack,
/// and the 5-slot bottom bar with the raspberry "+" button. Laine floats above it.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  @override
  void initState() {
    super.initState();
    // Never send network calls (update check or pending Partner revoke) from a decoy session.
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(sessionProvider).kind != VaultKind.real) return;
      ref.read(updateProvider.notifier).autoCheck();
      ref.read(partnerOwnerProvider.notifier).retryPendingRevoke();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    // Keeps Partner Mode alive while unlocked in the real vault, so changes sync as they happen.
    if (ref.watch(sessionProvider.select((s) => s.kind)) == VaultKind.real) {
      ref.watch(partnerOwnerProvider.select((s) => s.linked));
    }
    final tab = ref.watch(tabProvider);
    final sample = ref.watch(sessionProvider.select((s) => s.sample));
    ref.listen(sessionProvider.select((s) => s.toastSeq), (_, _) {
      final msg = ref.read(sessionProvider).toast;
      if (msg == null) return;
      showLaineToast(context, msg);
    });

    return PopScope(
      canPop: tab == AppTab.today && !sample,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && tab != AppTab.today) {
          ref.read(tabProvider.notifier).go(AppTab.today);
        } else if (!didPop && sample) {
          ref.read(sessionProvider.notifier).leaveSample();
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            if (sample) const _SampleBar(),
            const _TopBar(),
            Expanded(
              child: IndexedStack(
                index: tab.index,
                children: [
                  TickerMode(enabled: tab == AppTab.today, child: const TodayTab()),
                  TickerMode(enabled: tab == AppTab.calendar, child: const CalendarTab()),
                  TickerMode(enabled: tab == AppTab.insights, child: const InsightsTab()),
                  TickerMode(enabled: tab == AppTab.you, child: const YouTab()),
                ],
              ),
            ),
          ]),
        ),
        // Laine herself, always in reach on every tab.
        floatingActionButton: const AskButton(),
        bottomNavigationBar: const _BottomBar(),
      ),
    );
  }
}

/// Always on screen while looking around, so made-up entries are never mistaken for real ones.
class _SampleBar extends ConsumerWidget {
  const _SampleBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    return Container(
      key: const ValueKey('sample-bar'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(color: c.peachTint, borderRadius: BorderRadius.circular(LaineRadius.control)),
      // Wraps at large text sizes instead of squeezing the words.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Sample data. Nothing is saved.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.peachInk)),
          ),
          TextButton(
            key: const ValueKey('sample-start'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: c.peachInk),
            onPressed: () {
              ref.read(onboardingProvider.notifier).go(OnboardingStep.lifeStage);
              ref.read(sessionProvider.notifier).leaveSample();
            },
            child: const Text('Start mine', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final tab = ref.watch(tabProvider);
    final today = ref.watch(todayProvider);
    final sel = ref.watch(sessionProvider.select((s) => s.selected)) ?? today;
    final mode = ref.watch(sessionProvider.select((s) => s.snapshot?.mode));
    final tag = mode == null ? null : modeTag[mode];
    final title = switch (tab) {
      AppTab.today => sel == today ? 'Today' : (sel == today - 1 ? 'Yesterday' : weekdayShort(sel)),
      AppTab.calendar => 'Calendar',
      AppTab.insights => 'Insights',
      AppTab.you => 'You',
    };
    final date = tab == AppTab.today ? (sel == today ? '${weekdayShort(today)}, ${fmtDay(today)}' : fmtDay(sel)) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(
                  title,
                  key: const ValueKey('top-title'),
                  maxLines: 1,
                  style: TextStyle(fontFamily: LaineType.display, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: c.ink),
                ),
                if (date != null) ...[
                  const SizedBox(width: 10),
                  Text(date, maxLines: 1, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
                ],
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (tag != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.42),
            child: _ModeTag(label: tag),
          ),
        // Nothing to lock in the sample; its bar has the way out.
        if (!ref.watch(sessionProvider.select((s) => s.sample)))
          _BarIcon(icon: Icons.lock_outline, label: 'Hide and lock the app', onTap: () => ref.read(sessionProvider.notifier).lock()),
      ]),
    );
  }
}

class _BarIcon extends StatelessWidget {
  const _BarIcon({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: LaineFocusable(
          onActivate: onTap,
          child: PressScale(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                tapFeedback();
                onTap();
              },
              child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 22, color: context.laine.ink)),
            ),
          ),
        ),
      );
}

/// The life stage, as a small tag that opens its setting. Full 48 dp tap target.
class _ModeTag extends StatelessWidget {
  const _ModeTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
          button: true,
          label: '$label. Change life stage',
          excludeSemantics: true,
          onTap: () => openYouSection(context, YouSection.health),
          child: LaineFocusable(
            onActivate: () => openYouSection(context, YouSection.health),
            child: PressScale(
              child: InkWell(
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  tapFeedback();
                  openYouSection(context, YouSection.health);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Container(
                      key: const ValueKey('mode-tag'),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: c.roseTint, borderRadius: BorderRadius.circular(10)),
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.roseInk)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
  }
}

class _BottomBar extends ConsumerWidget {
  const _BottomBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final tab = ref.watch(tabProvider);
    final today = ref.watch(todayProvider);
    Widget item(AppTab t, IconData off, IconData on, String label) => Expanded(
          child: _NavItem(
            key: ValueKey('nav-${t.name}'),
            icon: tab == t ? on : off,
            label: label,
            active: tab == t,
            onTap: () => ref.read(tabProvider.notifier).go(t),
          ),
        );
    void openLog() {
      final sel = ref.read(sessionProvider).selected ?? today;
      showLogger(context, day: sel > today ? today : sel);
    }

    return Container(
      decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
      padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            item(AppTab.today, Icons.wb_sunny_outlined, Icons.wb_sunny_rounded, 'Today'),
            item(AppTab.calendar, Icons.calendar_month_outlined, Icons.calendar_month, 'Calendar'),
            Expanded(
              child: Center(
                heightFactor: 1,
                child: Semantics(
                  button: true,
                  label: 'Log symptoms and intimacy',
                  excludeSemantics: true,
                  onTap: openLog,
                  child: LaineFocusable(
                    borderRadius: BorderRadius.circular(LaineRadius.button),
                    onActivate: openLog,
                    child: PressScale(
                      scale: 0.94,
                      child: GestureDetector(
                        key: const ValueKey('nav-fab'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          tapFeedback();
                          openLog();
                        },
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(color: c.roseSolid, shape: BoxShape.circle),
                          child: Icon(Icons.add, size: 30, color: c.onRose),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            item(AppTab.insights, Icons.insights_outlined, Icons.insights, 'Insights'),
            Expanded(
              child: _NavItem(
                key: const ValueKey('nav-you'),
                icon: tab == AppTab.you ? Icons.person : Icons.person_outline,
                label: 'You',
                // A quiet dot, never a number or a pop-up: an app update waits under You.
                note: ref.watch(updateProvider.select((u) => u.hasUpdate && !u.dismissed)) ? 'App update available' : null,
                active: tab == AppTab.you,
                onTap: () => ref.read(tabProvider.notifier).go(AppTab.you),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({super.key, required this.icon, required this.label, required this.active, required this.onTap, this.note});
  final IconData icon;
  final String label;
  final bool active;

  /// Something waiting on this tab: a dot for the eye, these words for a screen reader.
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final color = active ? c.roseInk : c.mute;
    return Semantics(
      button: true,
      selected: active,
      label: note == null ? label : '$label. $note',
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(14),
        onActivate: onTap,
        child: PressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  AnimatedContainer(
                    duration: context.motion(200),
                    width: 52,
                    height: 28,
                    decoration: BoxDecoration(
                      color: active ? c.roseTint : c.roseTint.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(LaineRadius.control),
                    ),
                    child: Stack(alignment: Alignment.center, children: [
                      Icon(icon, size: 22, color: color),
                      if (note != null)
                        Positioned(
                          top: 3,
                          right: 11,
                          child: Container(
                            key: const ValueKey('nav-dot'),
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: c.roseSolid,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.bg, width: 1.5),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        maxLines: 1,
                        style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: color)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
