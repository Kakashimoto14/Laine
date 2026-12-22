import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/vault_service.dart' show VaultKind;
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../state/partner_state.dart';
import '../state/session.dart';
import '../state/update_state.dart';
import '../state/ui_state.dart';
import '../theme/laine_theme.dart';
import 'calendar_tab.dart';
import 'insights_tab.dart';
import 'logger_sheet.dart';
import 'painters.dart';
import 'sheets.dart';
import 'today_screen.dart';
import 'widgets.dart';
import 'you_tab.dart';

/// The unlocked app: 3-slot top bar, life-stage tag, four tabs kept alive in an IndexedStack,
/// and the Flo-familiar 5-slot bottom bar with the raised Rosewood "+" button.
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
    final mode = ref.watch(sessionProvider.select((s) => s.snapshot?.mode));
    ref.listen(sessionProvider.select((s) => s.toastSeq), (_, _) {
      final msg = ref.read(sessionProvider).toast;
      if (msg == null) return;
      showLaineToast(context, msg);
    });
    final tag = mode == null ? null : modeTag[mode];

    return PopScope(
      canPop: tab == AppTab.today,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && tab != AppTab.today) {
          ref.read(tabProvider.notifier).go(AppTab.today);
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            const _TopBar(),
            if (tag != null) _ModeTag(label: tag),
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
        bottomNavigationBar: const _BottomBar(),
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
    final String title = switch (tab) {
      AppTab.today => sel == today ? 'Today · ${fmtDay(today)}' : '${weekdayShort(sel)} · ${fmtDay(sel)}',
      AppTab.calendar => 'Calendar',
      AppTab.insights => 'Insights',
      AppTab.you => 'You',
    };
    final bigText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return Container(
      decoration: BoxDecoration(color: c.bg, border: Border(bottom: BorderSide(color: c.line))),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(children: [
        SizedBox(
          width: bigText ? 52 : 96,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: 'Open You and settings',
              excludeSemantics: true,
              onTap: () => ref.read(tabProvider.notifier).go(AppTab.you),
              child: LaineFocusable(
                onActivate: () => ref.read(tabProvider.notifier).go(AppTab.you),
                child: PressScale(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      tapFeedback();
                      ref.read(tabProvider.notifier).go(AppTab.you);
                    },
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
                          child: ref.watch(sessionProvider.select((s) => s.disguised))
                              ? Icon(Icons.sticky_note_2_outlined, size: 20, color: c.roseInk)
                              : LaineMark(color: c.rose, size: 24),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            header: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                key: const ValueKey('top-title'),
                textAlign: TextAlign.center,
                maxLines: 1,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 96,
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            _BarIcon(icon: Icons.lock_outline, label: 'Hide and lock the app', onTap: () => ref.read(sessionProvider.notifier).lock()),
            _BarIcon(icon: Icons.more_horiz, label: 'More options', onTap: () => showMoreSheet(context)),
          ]),
        ),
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

/// Centered, non-truncating life-stage pill with a full 48 dp tap target.
class _ModeTag extends StatelessWidget {
  const _ModeTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Center(
        child: Semantics(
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
                    child: Container(
                      key: const ValueKey('mode-tag'),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(color: c.roseTint, borderRadius: BorderRadius.circular(999)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.layers_outlined, size: 15, color: c.roseInk),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.roseInk)),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.expand_more, size: 16, color: c.roseInk),
                      ]),
                    ),
                  ),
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
                          decoration: BoxDecoration(
                            color: c.roseSolid,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.bg, width: 3),
                            boxShadow: [BoxShadow(color: c.shadow, blurRadius: 14, offset: const Offset(0, 4))],
                          ),
                          child: Icon(Icons.add, size: 30, color: c.onRose),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            item(AppTab.insights, Icons.insights_outlined, Icons.insights, 'Insights'),
            item(AppTab.you, Icons.person_outline, Icons.person, 'You'),
          ]),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({super.key, required this.icon, required this.label, required this.active, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final color = active ? c.roseInk : c.mute;
    return Semantics(
      button: true,
      selected: active,
      label: label,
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
                  Icon(icon, size: 23, color: color),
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
