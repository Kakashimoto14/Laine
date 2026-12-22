import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/vault_service.dart';
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/partner.dart';
import '../partner/partner_crypto.dart';
import '../state/onboarding_state.dart';
import '../state/partner_state.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'glyphs.dart';
import 'native.dart' as native;
import 'painters.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// Her side: You -> Partner Mode
// ---------------------------------------------------------------------------

class PartnerModeCard extends ConsumerWidget {
  const PartnerModeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final st = ref.watch(partnerOwnerProvider);
    final n = ref.read(partnerOwnerProvider.notifier);
    final mode = ref.watch(todayModelProvider)?.snapshot.mode;
    final now = ref.read(partnerClockProvider)();
    final teen = mode == LifeMode.teen;

    final children = <Widget>[
      const CardTitle('Partner Mode',
          icon: Icons.people_outline, tone: Tone.mauve, sub: 'Share how you are doing, end-to-end encrypted. Free.'),
    ];
    if (teen) {
      children.add(Text('Partner Mode is not available in First periods mode.', style: TextStyle(fontSize: 15, color: c.ink)));
    } else if (!st.linked) {
      children.addAll([
        Text(
          'Your partner sees only what you choose: your phase, mood and comfort signals. Notes, intimacy entries and private logs are never shared. The relay stores only encrypted data. Share the invite code directly: it works once for 10 minutes.',
          style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
        ),
        const SizedBox(height: 12),
        if (st.configured)
          PillButton(
            key: const ValueKey('partner-link'),
            label: st.busy ? 'Creating an invite…' : 'Link your partner',
            icon: Icons.link,
            onPressed: st.busy ? null : n.startPairing,
          )
        else
          Text('Live partner sync is not set up in this build yet. You can still preview exactly what your partner would see.',
              key: const ValueKey('partner-not-configured'), style: TextStyle(fontSize: 14, color: c.mute)),
      ]);
    } else {
      final code = st.code;
      final codeLive = code != null && st.codeExpires != null && st.codeExpires!.isAfter(now);
      children.addAll([
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: st.dirty ? c.peach : c.sage, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Linked · ${syncLabel(st.lastSyncAt, st.dirty, now)}',
                key: const ValueKey('partner-status'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
          ),
        ]),
        if (codeLive) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
            child: SelectableText(
              formatPairingCode(code),
              key: const ValueKey('partner-code'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: c.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text('Valid for 10 minutes · works once', style: TextStyle(fontSize: 14, color: c.mute)),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillButton(
              key: const ValueKey('partner-share'),
              label: 'Share invite',
              icon: Icons.ios_share,
              onPressed: () {
                ref.read(sessionProvider.notifier).pauseAutoLock();
                native.shareText(partnerInviteMessage(code));
              },
            ),
            PillButton(
              key: const ValueKey('partner-copy'),
              label: 'Copy code',
              icon: Icons.copy_outlined,
              kind: PillKind.line,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: formatPairingCode(code)));
                ref.read(sessionProvider.notifier).showToast('Invite code copied');
              },
            ),
          ]),
        ] else ...[
          const SizedBox(height: 8),
          PillButton(
            key: const ValueKey('partner-new-code'),
            label: 'New invite code',
            kind: PillKind.line,
            onPressed: st.busy ? null : n.startPairing,
          ),
        ],
        const SizedBox(height: 12),
        const SectionHeading('What your partner sees'),
        LaineSwitchRow(
          key: const ValueKey('scope-phase'),
          label: 'Current phase & period countdown',
          value: st.scopes.phase,
          onChanged: (v) => n.setScopes(st.scopes.copyWith(phase: v)),
        ),
        LaineSwitchRow(
          key: const ValueKey('scope-mood'),
          label: 'Daily mood & energy',
          value: st.scopes.mood,
          onChanged: (v) => n.setScopes(st.scopes.copyWith(mood: v)),
        ),
        LaineSwitchRow(
          key: const ValueKey('scope-comfort'),
          label: 'Comfort signals (cramps, headache, fatigue)',
          value: st.scopes.comfort,
          onChanged: (v) => n.setScopes(st.scopes.copyWith(comfort: v)),
        ),
        if (mode == LifeMode.pregnant)
          LaineSwitchRow(
            key: const ValueKey('scope-pregnancy'),
            label: 'Pregnancy week & baby size',
            value: st.scopes.pregnancy,
            onChanged: (v) => n.setScopes(st.scopes.copyWith(pregnancy: v)),
          )
        else
          LaineSwitchRow(
            key: const ValueKey('scope-fertile'),
            label: 'Fertile window & ovulation',
            hint: 'Off by default. Turn on if you are trying to conceive together.',
            value: st.scopes.fertile,
            onChanged: (v) => n.setScopes(st.scopes.copyWith(fertile: v)),
          ),
        const SizedBox(height: 6),
        Text('Never shared: private notes, intimacy entries, self-harm logs, test results and anything in a decoy space.',
            style: TextStyle(fontSize: 13, color: c.mute)),
        const SizedBox(height: 12),
        const SectionHeading('Care Signals'),
        const CareSignalStrip(),
        const SizedBox(height: 12),
        PillButton(
          key: const ValueKey('partner-disconnect'),
          label: 'Disconnect & wipe',
          icon: Icons.link_off,
          kind: PillKind.line,
          onPressed: () async {
            final ok = await showLaineSheet<bool>(
              context,
              title: 'Disconnect your partner?',
              builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('This erases the encrypted copy on the relay right away and removes the partner keys from this phone. Your own data stays.',
                    style: TextStyle(fontSize: 15, height: 1.45, color: ctx.laine.ink)),
                const SizedBox(height: 16),
                PillButton(
                  key: const ValueKey('partner-disconnect-confirm'),
                  label: 'Disconnect & wipe',
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
                const SizedBox(height: 8),
                PillButton(
                  label: 'Cancel',
                  kind: PillKind.line,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
              ]),
            );
            if (ok == true) await n.disconnect();
          },
        ),
      ]);
    }
    if (!teen) {
      children.addAll([
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillButton(
            key: const ValueKey('partner-preview'),
            label: 'Preview Partner View',
            icon: Icons.visibility_outlined,
            kind: PillKind.line,
            onPressed: () {
              final payload = n.currentPayload();
              if (payload == null) return;
              ref.read(partnerViewerProvider.notifier).preview(payload);
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PartnerHome(asRoute: true)));
            },
          ),
          PillButton(
            key: const ValueKey('partner-enter-code'),
            label: "Enter partner's invite code",
            kind: PillKind.line,
            onPressed: () {
              ref.read(partnerViewerProvider.notifier).endPreview();
              ref.read(partnerViewerProvider.notifier).load();
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PartnerHome(asRoute: true)));
            },
          ),
        ]),
      ]);
    }
    if (st.message != null) {
      children.addAll([
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(st.message!, key: const ValueKey('partner-message'), style: TextStyle(fontSize: 14, color: c.roseInk)),
        ),
      ]);
    }
    return LaineCard(
      key: const ValueKey('partner-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

String partnerInviteMessage(String code) =>
    'I’d like to share how I’m doing with you on Laine. Install Laine, choose “I’m a partner” and enter this invite code within 10 minutes: '
    '${formatPairingCode(code)}. It’s private and end-to-end encrypted.';

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(
          header: true,
          child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.laine.mute)),
        ),
      );
}

/// 1-tap Care Signals (Today and Partner Mode). Tapping the active one clears it.
class CareSignalStrip extends ConsumerWidget {
  const CareSignalStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(partnerOwnerProvider);
    final today = ref.watch(todayProvider);
    final active = st.careFor(today);
    return SingleChildScrollView(
      key: const ValueKey('care-strip'),
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final (i, s) in CareSignal.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          LaineChip(
            key: ValueKey('care-${s.name}'),
            label: s.label,
            on: active == s,
            onTap: () => ref.read(partnerOwnerProvider.notifier).setCare(s),
          ),
        ],
      ]),
    );
  }
}

/// Today card shown only when a partner is linked: Care Signals one tap away.
class PartnerTodayCard extends ConsumerWidget {
  const PartnerTodayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(partnerOwnerProvider);
    final kind = ref.watch(sessionProvider.select((s) => s.kind));
    if (!st.linked || kind != VaultKind.real) return const SizedBox.shrink();
    final c = context.laine;
    final now = ref.read(partnerClockProvider)();
    return LaineCard(
      key: const ValueKey('partner-today-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.people_outline, size: 18, color: c.mauveInk),
          const SizedBox(width: 8),
          Expanded(child: Text('Let your partner know', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink))),
          Text(syncLabel(st.lastSyncAt, st.dirty, now), style: TextStyle(fontSize: 13, color: c.mute)),
        ]),
        const SizedBox(height: 8),
        const CareSignalStrip(),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Partner side: "Laine for Partners"
// ---------------------------------------------------------------------------

class PartnerHome extends ConsumerStatefulWidget {
  const PartnerHome({super.key, this.asRoute = false});

  /// Pushed from her You tab (preview or code entry) rather than shown as the whole app.
  final bool asRoute;

  @override
  ConsumerState<PartnerHome> createState() => _PartnerHomeState();
}

class _PartnerHomeState extends ConsumerState<PartnerHome> {
  late final AppLifecycleListener _life;
  final _code = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => ref.read(partnerViewerProvider.notifier).refresh());
    Future.microtask(() {
      if (mounted) ref.read(partnerViewerProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    final err = await ref.read(partnerViewerProvider.notifier).claim(_code.text);
    if (mounted) setState(() => _error = err);
  }

  Future<void> _pasteCode() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim();
    if (!mounted) return;
    if (raw == null || raw.isEmpty) {
      setState(() => _error = 'Nothing on the clipboard to paste.');
      return;
    }
    final cleaned = raw.replaceAll(RegExp(r'[^0-9A-Za-z\-_ ]'), '').toUpperCase();
    _code.text = cleaned.length > 40 ? cleaned.substring(0, 40) : cleaned;
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final st = ref.watch(partnerViewerProvider);
    final linked = st.linked && (st.view != null || st.ended || st.preview);
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.ink,
        elevation: 0,
        automaticallyImplyLeading: widget.asRoute,
        title: Text(st.preview ? 'Partner View · Preview' : 'Laine for Partners',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink)),
      ),
      body: linked ? PartnerDashboard(state: st) : _enterCode(c, st),
    );
  }

  Widget _enterCode(LaineColors c, PartnerViewerState st) {
    final partnerOnly = ref.watch(sessionProvider.select((s) => s.partnerOnly)) || ref.watch(onboardingProvider).partnerOnly;
    return ListView(
      key: const ValueKey('partner-enter'),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Center(child: LaineMark(color: c.rose, size: 48)),
        const SizedBox(height: 12),
        Text("Enter your partner's invite code", textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.ink)),
        const SizedBox(height: 6),
        Text('Ask her to open You → Partner Mode → Link your partner. Paste or type the code — it works once, for 10 minutes.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: c.mute)),
        const SizedBox(height: 20),
        TextField(
          enableIMEPersonalizedLearning: false,
          key: const ValueKey('partner-code-input'),
          controller: _code,
          keyboardType: TextInputType.visiblePassword,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          textAlign: TextAlign.center,
          minLines: 1,
          maxLines: 2,
          maxLength: 40,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z\-_ ]'))],
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: c.ink),
          decoration: InputDecoration(
            hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX',
            hintStyle: TextStyle(fontSize: 14, color: c.mute, letterSpacing: 0.8),
            counterText: '',
            filled: true,
            fillColor: c.card,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c.inputBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c.roseSolid, width: 1.5)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c.inputBorder)),
          ),
          onSubmitted: (_) => _claim(),
        ),
        const SizedBox(height: 10),
        Center(
          child: PillButton(
            key: const ValueKey('partner-paste-code'),
            label: 'Paste code',
            icon: Icons.content_paste_outlined,
            kind: PillKind.line,
            onPressed: st.busy ? null : _pasteCode,
          ),
        ),
        const SizedBox(height: 14),
        PillButton(
          key: const ValueKey('partner-claim'),
          label: st.busy ? 'Connecting securely…' : 'Connect',
          big: true,
          onPressed: st.busy ? null : _claim,
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(_error!, key: const ValueKey('partner-claim-error'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: c.roseInk)),
          ),
        ],
        const SizedBox(height: 24),
        Text('End-to-end encrypted. No account, no ads, no tracking.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
        if (!widget.asRoute && partnerOnly) ...[
          const SizedBox(height: 12),
          TextButton(
            key: const ValueKey('partner-switch-back'),
            onPressed: () async {
              ref.read(onboardingProvider.notifier).choosePartner(false);
              await ref.read(sessionProvider.notifier).exitPartnerOnly();
            },
            child: Text('Track my own cycle instead', style: TextStyle(color: c.roseInk, fontWeight: FontWeight.w600)),
          ),
        ],
      ],
    );
  }
}

class PartnerDashboard extends ConsumerWidget {
  const PartnerDashboard({super.key, required this.state});
  final PartnerViewerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final v = state.view;
    final today = ref.watch(todayProvider);
    final n = ref.read(partnerViewerProvider.notifier);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final children = <Widget>[];
    if (state.ended || v == null) {
      children.add(LaineCard(
        key: const ValueKey('partner-ended'),
        child: Text("No updates right now. Either she turned off sharing, or she hasn't opened Laine in 30 days. Nothing of hers is stored on the relay.",
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
      ));
    } else {
      final hero = partnerHero(v, today);
      final ideas = partnerSupportIdeas(v, today);
      final checked = state.checkDay == today ? state.checked : const <int>{};
      children.addAll([
        _PartnerHero(view: v, hero: hero, today: today),
        if (v.care != null && v.day == today)
          LaineCard(
            key: const ValueKey('partner-care-banner'),
            tone: Tone.rose,
            ring: true,
            child: Row(children: [
              Glyph(GlyphKind.rings, size: 24, color: c.roseInk),
              const SizedBox(width: 10),
              Expanded(
                child: Text('She shared: ${v.care!.label}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
              ),
            ]),
          ),
        LaineCard(
          key: const ValueKey('partner-why'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('Why she might feel this way today', icon: Icons.eco_outlined, tone: Tone.sage),
            Text(partnerWhy(v, today), style: TextStyle(fontSize: 15, height: 1.5, color: c.ink)),
          ]),
        ),
        LaineCard(
          key: const ValueKey('partner-support'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('How to support her today', icon: Icons.handshake_outlined, tone: Tone.peach),
            for (final (i, idea) in ideas.indexed)
              _CheckRow(
                key: ValueKey('partner-support-$i'),
                text: idea,
                on: checked.contains(i),
                onTap: () {
                  HapticFeedback.selectionClick();
                  n.toggleCheck(i, today);
                },
              ),
          ]),
        ),
        LaineCard(
          key: const ValueKey('partner-coming'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('Coming up next', icon: Icons.event_outlined),
            for (final line in partnerComingUp(v, today))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 10),
                    child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c.rose, shape: BoxShape.circle)),
                  ),
                  Expanded(child: Text(line, style: TextStyle(fontSize: 15, color: c.ink))),
                ]),
              ),
            if (v.next != null && !v.pregnant)
              LaineSwitchRow(
                key: const ValueKey('partner-remind'),
                label: 'Notify me 2 days before her period window starts',
                hint: 'Shows only "Reminder · Check your notes" on the lock screen',
                value: state.remind,
                onChanged: n.setRemind,
              ),
          ]),
        ),
        const SectionHeading('Understand her cycle'),
        SizedBox(
          height: 196 * textScale.clamp(1.0, 2.2),
          child: ListView.separated(
            key: const ValueKey('partner-guides'),
            scrollDirection: Axis.horizontal,
            itemCount: partnerGuides.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final g = partnerGuides[i];
              return SizedBox(
                width: textScale >= 1.5 ? 290 : 260,
                child: LaineCard(
                  key: ValueKey('partner-guide-$i'),
                  onTap: () => showLaineSheet<void>(
                    context,
                    title: g.title,
                    builder: (ctx) => Text(g.body, key: const ValueKey('partner-guide-reader'), style: TextStyle(fontSize: 16, height: 1.55, color: ctx.laine.ink)),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                    const SizedBox(height: 6),
                    Expanded(
                      // Show only whole lines that fit, ending in "…", so no line is cut in half
                      // above "Read more" at any text size.
                      child: LayoutBuilder(builder: (context, box) {
                        final line = MediaQuery.textScalerOf(context).scale(14) * 1.4;
                        final lines = (box.maxHeight / line).floor();
                        return Text(g.body,
                            maxLines: lines < 1 ? 1 : lines,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, height: 1.4, color: c.ink));
                      }),
                    ),
                    const SizedBox(height: 4),
                    Text('Read more ›', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.roseInk)),
                  ]),
                ),
              );
            },
          ),
        ),
      ]);
    }
    children.addAll([
      if (state.error != null)
        Semantics(
          liveRegion: true,
          child: Text(state.error!, key: const ValueKey('partner-sync-error'), style: TextStyle(fontSize: 14, color: c.roseInk)),
        ),
      if (state.syncedAt != null && !state.preview)
        Text('Last update ${fmtDay(dayOf(state.syncedAt!))} · End-to-end encrypted',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
      if (state.preview)
        Text('Preview from this phone · nothing was sent', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
      if (!state.preview)
        PillButton(
          key: const ValueKey('partner-view-disconnect'),
          label: 'Switch back / Disconnect partner view',
          kind: PillKind.line,
          onPressed: () async {
            final ok = await showLaineSheet<bool>(
              context,
              title: 'Disconnect partner view?',
              builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  'This clears the saved partner link and cached updates from this phone. To reconnect later, you will need a new invite code.',
                  style: TextStyle(fontSize: 15, height: 1.45, color: ctx.laine.ink),
                ),
                const SizedBox(height: 16),
                PillButton(
                  key: const ValueKey('partner-view-disconnect-confirm'),
                  label: 'Disconnect partner view',
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
                const SizedBox(height: 8),
                PillButton(
                  label: 'Cancel',
                  kind: PillKind.line,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
              ]),
            );
            if (ok != true) return;
            await n.disconnect();
            if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
          },
        ),
    ]);
    return RefreshIndicator(
      color: c.rose,
      onRefresh: n.refresh,
      child: ListView(
        key: const ValueKey('partner-dashboard'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          for (final w in children) ...[w, const SizedBox(height: 12)],
        ],
      ),
    );
  }
}

class _PartnerHero extends StatelessWidget {
  const _PartnerHero({required this.view, required this.hero, required this.today});
  final PartnerView view;
  final PartnerHero hero;
  final int today;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final v = view;
    final len = math.max(21, v.typical ?? 28);
    final cd = v.cycleDay == null ? null : v.cycleDay! + (today - v.day);
    final showArc = !v.pregnant && cd != null && v.phase != 'pill';
    return CustomPaint(
      key: const ValueKey('partner-hero'),
      painter: HeroGlowPainter(c.tintFor(hero.tone)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
        child: Column(children: [
          if (showArc)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: AspectRatio(
                  aspectRatio: 320 / 172,
                  child: CustomPaint(
                    painter: HeroArcPainter(
                      length: len,
                      segments: [
                        if (v.next != null)
                          ArcSegment(
                            cd + (v.next!.lo - today),
                            cd + (v.next!.hi - today),
                            c.rose.withValues(alpha: c.isDusk ? 0.52 : 0.42),
                          ),
                        if (v.fertile != null) ArcSegment(cd + (v.fertile!.lo - today), cd + (v.fertile!.hi - today), c.sage),
                        ArcSegment(1, 5, c.rose, roundCap: true),
                      ],
                      markerFraction: ((cd - 0.5) / len).clamp(0.0, 1.0),
                      track: c.track,
                      markerStroke: c.markFor(hero.tone),
                      markerFill: c.card,
                    ),
                  ),
                ),
              ),
            ),
          Text(hero.title,
              textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: c.ink)),
          const SizedBox(height: 4),
          Text(hero.sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
          if (v.mood.isNotEmpty || v.comfort.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final m in [...v.mood, ...v.comfort])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
                  child: Text(m, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink)),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({super.key, required this.text, required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      checked: on,
      button: true,
      label: text,
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(12),
        onActivate: onTap,
        child: PressScale(
          scale: 0.985,
          child: InkWell(
            canRequestFocus: false,
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, color: on ? c.sage : c.mute),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(text,
                        style: TextStyle(fontSize: 15, color: on ? c.mute : c.ink, decoration: on ? TextDecoration.lineThrough : null, decorationColor: c.mute)),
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
