import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../backup/backup_codec.dart';
import '../data/vault_service.dart';
import '../engine/copy.dart';
import '../engine/models.dart';
import '../engine/privacy_notice.dart';
import '../engine/reminders.dart';
import '../state/partner_state.dart';
import '../state/session.dart';
import '../state/update_state.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'flo_wizard.dart';
import 'glyphs.dart';
import 'library_screen.dart';
import 'lock_screen.dart' show PinDots, PinKeypad;
import 'native.dart';
import 'painters.dart';
import 'pregnancy_tools.dart' show confirmEndPregnancy;
import 'partner_screens.dart';
import 'report_sheet.dart';
import 'sheets.dart';
import 'update_card.dart';
import 'widgets.dart';

/// What the privacy monitor shows: read from Android and from the open database, not assumed.
class PrivacyStatus {
  const PrivacyStatus({required this.permissions, required this.cipher});
  final InstalledPermissions? permissions;
  final String? cipher;
}

final privacyStatusProvider = FutureProvider.autoDispose<PrivacyStatus>((ref) async {
  ref.watch(sessionProvider.select((s) => s.kind));
  final perms = await installedPermissions();
  final cipher = await ref.read(sessionProvider.notifier).cipherName();
  return PrivacyStatus(permissions: perms, cipher: cipher);
});

const Map<String, String> _conditions = {
  'PMOS (PCOS)': 'pcos',
  'Endometriosis': 'endo',
  'Fibroids': 'fibroids',
  'PMDD': 'pmdd',
};

class YouTab extends ConsumerWidget {
  const YouTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final snap = session.snapshot;
    if (snap == null) return const SizedBox.shrink();
    final real = session.kind == VaultKind.real;

    final children = <Widget>[
      Row(children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
          child: session.disguised
              ? Icon(Icons.sticky_note_2_outlined, size: 28, color: c.roseInk)
              : LaineMark(color: c.rose, size: 32),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(session.disguised ? 'Notes' : 'Laine', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.ink)),
            Text('Your health data stays on this phone', style: TextStyle(fontSize: 13, color: c.mute)),
          ]),
        ),
      ]),
      LaineCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          LinkRow(
            icon: Icons.description_outlined,
            title: 'OB-GYN Report',
            sub: 'A clean one-page summary for your doctor',
            onTap: () => showReportSheet(context),
          ),
          LinkRow(
            icon: Icons.chat_bubble_outline,
            tone: Tone.sage,
            title: 'Ask Laine',
            sub: 'Private · Stays on this phone',
            onTap: () => showAskSheet(context),
          ),
          LinkRow(
            key: const ValueKey('you-library'),
            icon: Icons.menu_book_outlined,
            tone: Tone.mauve,
            title: 'Health library',
            // Counted from the bundled library so it never overstates what is sourced.
            sub: () {
              final all = ref.watch(askLibraryProvider).value?.articles ?? const [];
              if (all.isEmpty) return 'Health topics, sourced';
              final sourced = all.where((a) => a.sources.isNotEmpty).length;
              return '${all.length} articles · $sourced with sources';
            }(),
            onTap: () => showLibrary(context),
          ),
        ]),
      ),
      _GroupRow(
        key: const ValueKey('you-group-health'),
        icon: Icons.layers_outlined,
        tone: Tone.rose,
        title: 'My Health & Life Stage',
        sub: '${lifeStageName(snap.mode)} · Condition diaries',
        onTap: () => openYouSection(context, YouSection.health),
      ),
      _GroupRow(
        key: const ValueKey('you-group-partner'),
        icon: Icons.people_outline,
        tone: Tone.mauve,
        title: 'Partner Mode & Reminders',
        sub: real ? 'Partner link, reminders and theme' : 'Reminders and theme',
        onTap: () => openYouSection(context, YouSection.partner),
      ),
      _GroupRow(
        key: const ValueKey('you-group-privacy'),
        icon: Icons.shield_outlined,
        tone: Tone.sage,
        title: 'Privacy, Vault & Disguise',
        sub: real ? 'PIN, decoy, fingerprint, privacy monitor' : 'PIN, disguise, privacy monitor',
        onTap: () => openYouSection(context, YouSection.privacy),
      ),
      _GroupRow(
        key: const ValueKey('you-group-data'),
        icon: Icons.sync_alt,
        tone: Tone.peach,
        title: 'Switch from Flo, Backup & Updates',
        sub: real ? 'Import history, 12-word backup, app updates' : 'App updates',
        onTap: () => openYouSection(context, YouSection.data),
      ),
      Text(
        'Laine is not a method of birth control and does not diagnose any condition. Talk to a doctor about anything that worries you.',
        style: TextStyle(fontSize: 13, color: c.mute),
      ),
    ];

    return ListView(
      key: const PageStorageKey('you-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        for (final w in children) ...[w, const SizedBox(height: 12)],
      ],
    );
  }
}

/// One of the four grouped rows on You.
class _GroupRow extends StatelessWidget {
  const _GroupRow({super.key, required this.icon, required this.tone, required this.title, required this.sub, required this.onTap});
  final IconData icon;
  final Tone tone;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return MergeSemantics(
      child: LaineCard(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: c.tintFor(tone), shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: c.inkFor(tone)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 2),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.mute)),
            ]),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, color: c.mute),
        ]),
      ),
    );
  }
}

enum YouSection { health, partner, privacy, data }

String _sectionTitle(YouSection s) => switch (s) {
      YouSection.health => 'My Health & Life Stage',
      YouSection.partner => 'Partner Mode & Reminders',
      YouSection.privacy => 'Privacy, Vault & Disguise',
      YouSection.data => 'Switch from Flo, Backup & Updates',
    };

/// Opens a You sub-screen. It closes itself when the vault locks.
Future<void> openYouSection(BuildContext context, YouSection section) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => YouSectionScreen(section: section)));

class YouSectionScreen extends ConsumerWidget {
  const YouSectionScreen({super.key, required this.section});
  final YouSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final snap = session.snapshot;
    final notifier = ref.read(sessionProvider.notifier);
    final real = session.kind == VaultKind.real;
    final children = snap == null
        ? const <Widget>[]
        : switch (section) {
            YouSection.health => <Widget>[
                LaineCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const CardTitle('Life stage', icon: Icons.layers_outlined, sub: 'Changes predictions and content'),
                    for (final st in lifeStages) ...[
                      _StageRow(info: st, on: st.mode == snap.mode, onTap: () => notifier.setLifeStage(st.mode)),
                      const SizedBox(height: 8),
                    ],
                  ]),
                ),
                if (snap.mode == LifeMode.pregnant)
                  LaineCard(
                    key: const ValueKey('pregnancy-ending'),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const CardTitle('Pregnancy update', icon: Icons.child_friendly_outlined, tone: Tone.mauve),
                      PillButton(
                        key: const ValueKey('baby-born'),
                        label: 'Baby was born',
                        kind: PillKind.sage,
                        onPressed: () => confirmEndPregnancy(context, ref, loss: false),
                      ),
                      const SizedBox(height: 8),
                      PillButton(
                        key: const ValueKey('pregnancy-loss'),
                        label: 'Pregnancy ended / loss',
                        kind: PillKind.line,
                        onPressed: () => confirmEndPregnancy(context, ref, loss: true),
                      ),
                    ]),
                  ),
                LaineCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const CardTitle('Tracking for my doctor',
                        icon: Icons.monitor_heart_outlined, sub: 'Turns on condition diaries. Laine never labels you with a condition.'),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final MapEntry(key: label, value: code) in _conditions.entries)
                        LaineChip(
                          key: ValueKey('condition-$code'),
                          label: label,
                          on: snap.conditions.contains(code),
                          onTap: () {
                            final next = {...snap.conditions};
                            if (!next.remove(code)) next.add(code);
                            notifier.setConditions(next);
                          },
                        ),
                    ]),
                    if (snap.conditions.contains('pcos'))
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text('With PMOS (PCOS) on, predictions use a wider range, because cycles can vary more.',
                            style: TextStyle(fontSize: 13, color: c.mute)),
                      ),
                  ]),
                ),
              ],
            YouSection.partner => <Widget>[
                if (real) const PartnerModeCard(),
                if (real) const _RemindersCard(),
                LaineCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const CardTitle('Theme', icon: Icons.wb_sunny_outlined),
                    ThemeChoice(dusk: session.dusk, onChanged: notifier.setDusk),
                  ]),
                ),
              ],
            YouSection.privacy => <Widget>[
                _DiscretionCard(real: real),
                const _PrivacyMonitor(),
                LaineCard(
                  child: SizedBox(
                    width: double.infinity,
                    child: PillButton(
                      key: const ValueKey('delete-everything'),
                      label: 'Delete everything',
                      icon: Icons.delete_outline,
                      kind: PillKind.line,
                      onPressed: () async {
                        final ok = await confirmDeleteEverything(context);
                        if (ok != true) return;
                        await notifier.deleteEverything();
                      },
                    ),
                  ),
                ),
              ],
            YouSection.data => <Widget>[
                if (real)
                  LaineCard(
                    key: const ValueKey('switch-from-flo-card'),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const CardTitle('Switch from Flo',
                          icon: Icons.sync_alt, tone: Tone.peach, sub: 'Bring your past periods. Everything stays on this phone.'),
                      PillButton(
                        key: const ValueKey('open-flo-wizard'),
                        label: 'Import past periods',
                        kind: PillKind.line,
                        onPressed: () => showSwitchFromFlo(context),
                      ),
                    ]),
                  ),
                if (real) const _BackupCard(),
                const _UpdatesCard(),
              ],
          };
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: c.ink,
        title: Text(_sectionTitle(section), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink)),
      ),
      body: ListView(
        key: const PageStorageKey('you-sub-scroll'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          for (final w in children) ...[w, const SizedBox(height: 12)],
        ],
      ),
    );
  }
}

/// Discretion: neutral notifications, disguise, biometrics, decoy PIN and Lock now, each with
/// clear vertical space so nothing overlaps at large text sizes.
class _DiscretionCard extends ConsumerWidget {
  const _DiscretionCard({required this.real});
  final bool real;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final snap = session.snapshot!;
    final notifier = ref.read(sessionProvider.notifier);
    return LaineCard(
      key: const ValueKey('discretion-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Discretion', icon: Icons.visibility_off_outlined),
        LaineSwitchRow(
          label: 'Neutral notifications',
          hint: 'Lock screen shows: “${snap.neutralNotifications || (real && session.hasDecoy) ? '$neutralTitle · $neutralBody' : 'Pill reminder · Time for your pill'}”',
          value: snap.neutralNotifications,
          onChanged: notifier.setNeutralNotifications,
        ),
        LaineSwitchRow(
          key: const ValueKey('disguise-switch'),
          label: 'Disguise the app',
          hint: 'Shows as “Notes” with a plain notepad icon on your home screen',
          value: session.disguised,
          onChanged: notifier.setDisguise,
        ),
        if (real)
          LaineSwitchRow(
            key: const ValueKey('block-screenshots-switch'),
            label: 'Block all screenshots',
            hint: 'Blocks screenshots and screen recording everywhere in Laine. PIN and recovery screens are always blocked.',
            value: session.blockScreenshots,
            onChanged: notifier.setBlockScreenshots,
          ),
        if (real)
          LaineSwitchRow(
            key: const ValueKey('biometric-switch'),
            label: 'Fingerprint or face unlock',
            hint: 'Opens your real vault only. Turn off if you may be asked to unlock under pressure.',
            value: session.biometric,
            onChanged: notifier.setBiometric,
          ),
        if (snap.mode == LifeMode.teen)
          LaineSwitchRow(
            label: 'Show sex & intimacy logging',
            hint: 'Hidden by default in First periods mode',
            value: snap.teenIntimacy,
            onChanged: notifier.setTeenIntimacy,
          ),
        if (real) ...[
          const SizedBox(height: 4),
          LinkRow(
            key: const ValueKey('change-pin-row'),
            icon: Icons.password_outlined,
            tone: Tone.sage,
            title: 'Change PIN',
            sub: 'Update your ${session.pinLength}-digit PIN or switch between 4 and 6 digits',
            onTap: () => showChangePinSheet(context),
          ),
          LinkRow(
            key: const ValueKey('decoy-row'),
            icon: Icons.vpn_key_outlined,
            tone: Tone.mauve,
            title: session.hasDecoy ? 'Manage decoy PIN' : 'Set a decoy PIN',
            sub: 'Opens a separate, empty space. Your real entries are never opened.',
            onTap: () => showDecoyPinSheet(context),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: PillButton(
            key: const ValueKey('lock-now'),
            label: 'Lock now',
            leading: Glyph(GlyphKind.padlock, key: const ValueKey('lock-now-padlock'), size: 18, color: c.ink),
            kind: PillKind.line,
            onPressed: notifier.lock,
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Reminders
// ---------------------------------------------------------------------------

class _RemindersCard extends ConsumerWidget {
  const _RemindersCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final snap = ref.watch(sessionProvider.select((s) => s.snapshot))!;
    final notifier = ref.read(sessionProvider.notifier);
    Widget row(ReminderKind k, String label, String hint, {bool timed = true}) {
      final s = snap.reminder(k);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LaineSwitchRow(
          key: ValueKey('reminder-${k.name}'),
          label: label,
          hint: hint,
          value: s.enabled,
          onChanged: (v) => notifier.setReminder(s.copyWith(enabled: v)),
        ),
        if (s.enabled && timed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PillButton(
              label: formatMinute(s.minuteOfDay),
              icon: Icons.schedule,
              kind: PillKind.line,
              onPressed: () async {
                final m = await showTimeSheet(context, s.minuteOfDay);
                if (m != null) await notifier.setReminder(s.copyWith(minuteOfDay: m));
              },
            ),
          ),
      ]);
    }

    return LaineCard(
      key: const ValueKey('reminders-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Reminders', icon: Icons.notifications_active_outlined, sub: 'Made on this phone. Nothing is sent anywhere.'),
        row(ReminderKind.pill, 'Daily pill or medicine', 'At the time you pick'),
        row(ReminderKind.period, 'Period coming soon', '2 days before your predicted window, at 9:00 AM', timed: false),
        row(ReminderKind.checkin, 'Gentle daily check-in', 'A quiet nudge to log how you feel'),
        Text(
          snap.neutralNotifications
              ? 'Neutral notifications are on: every reminder reads only “$neutralTitle · $neutralBody”.'
              : 'Neutral notifications are off. Your lock screen still shows only “$neutralTitle”.',
          style: TextStyle(fontSize: 13, color: c.mute),
        ),
      ]),
    );
  }
}

/// Picks a time of day (minutes after midnight) with large, simple chips.
Future<int?> showTimeSheet(BuildContext context, int initial) => showLaineSheet<int>(
      context,
      title: 'Reminder time',
      scroll: false,
      builder: (_) => _TimeView(initial: initial),
    );

class _TimeView extends StatefulWidget {
  const _TimeView({required this.initial});
  final int initial;

  @override
  State<_TimeView> createState() => _TimeViewState();
}

class _TimeViewState extends State<_TimeView> {
  late int _h12 = (widget.initial ~/ 60) % 12 == 0 ? 12 : (widget.initial ~/ 60) % 12;
  late int _min = (widget.initial % 60) - (widget.initial % 60) % 5;
  late bool _pm = widget.initial ~/ 60 >= 12;

  int get _value => ((_h12 % 12) + (_pm ? 12 : 0)) * 60 + _min;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return StickyActions(
      actions: SizedBox(
        width: double.infinity,
        child: PillButton(label: 'Save time', big: true, onPressed: () => Navigator.of(context).pop(_value)),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
          child: Text(
            formatMinute(_value),
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: c.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const SectionLabel('Hour'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var h = 1; h <= 12; h++) LaineChip(label: '$h', on: _h12 == h, onTap: () => setState(() => _h12 = h)),
        ]),
        const SizedBox(height: 12),
        const SectionLabel('Minutes'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var m = 0; m < 60; m += 5)
            LaineChip(label: ':${m.toString().padLeft(2, '0')}', on: _min == m, onTap: () => setState(() => _min = m)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          LaineChip(label: 'AM', on: !_pm, onTap: () => setState(() => _pm = false)),
          LaineChip(label: 'PM', on: _pm, onTap: () => setState(() => _pm = true)),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Backup & Transfer (real vault only)
// ---------------------------------------------------------------------------

final wordlistProvider = FutureProvider<List<String>>(
  (ref) async => parseWordlist(await rootBundle.loadString(backupWordlistAsset)),
);

class _BackupCard extends ConsumerStatefulWidget {
  const _BackupCard();

  @override
  ConsumerState<_BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends ConsumerState<_BackupCard> {
  bool _busy = false;
  String? _status;

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Encrypting on this phone…';
    });
    final words = await ref.read(wordlistProvider.future);
    final made = await ref.read(sessionProvider.notifier).createBackup(words);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = null;
    });
    if (made == null) return;
    await showLaineSheet<void>(
      context,
      title: 'Your 12-word recovery phrase',
      full: true,
      scroll: false,
      builder: (_) => _PhraseView(phrase: made.$1, bytes: made.$2),
    );
  }

  Future<void> _restore() async {
    ref.read(sessionProvider.notifier).pauseAutoLock();
    final bytes = await openFile();
    if (!mounted || bytes == null) return;
    if (backupHeader(bytes) == null) {
      setState(() => _status = 'That file is not a Laine backup.');
      return;
    }
    await showLaineSheet<void>(context, title: 'Restore from backup', full: true, scroll: false, builder: (_) => _RestoreView(bytes: bytes));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return LaineCard(
      key: const ValueKey('backup-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Backup & Transfer',
            icon: Icons.backup_outlined, sub: 'An encrypted .laine file that only your 12-word phrase can open'),
        LinkRow(
          key: const ValueKey('backup-export'),
          icon: Icons.backup_outlined,
          tone: Tone.sage,
          title: 'Export encrypted backup',
          sub: 'Your real space only. Save it anywhere, even a cloud folder.',
          onTap: _export,
        ),
        LinkRow(
          key: const ValueKey('backup-restore'),
          icon: Icons.restore,
          tone: Tone.sage,
          title: 'Restore from backup',
          sub: 'Replaces what is in Laine now, after you enter the phrase',
          onTap: _restore,
        ),
        if (_busy || _status != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(liveRegion: true, child: Text(_status ?? '', style: TextStyle(fontSize: 13, color: c.mute))),
          ),
      ]),
    );
  }
}

class _PhraseView extends ConsumerStatefulWidget {
  const _PhraseView({required this.phrase, required this.bytes});
  final List<String> phrase;
  final Uint8List bytes;

  @override
  ConsumerState<_PhraseView> createState() => _PhraseViewState();
}

class _PhraseViewState extends ConsumerState<_PhraseView> {
  String? _status;
  bool _restoreSecure = false;

  @override
  void initState() {
    super.initState();
    _restoreSecure = ref.read(sessionProvider).blockScreenshots;
    setScreenSecure(true);
  }

  @override
  void dispose() {
    setScreenSecure(_restoreSecure);
    super.dispose();
  }

  Future<void> _save() async {
    ref.read(sessionProvider.notifier).pauseAutoLock();
    final d = DateTime.now();
    final name = 'Laine-backup-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.laine';
    final ok = await saveFile(widget.bytes, name, 'application/octet-stream');
    if (!mounted) return;
    setState(() => _status = ok == null ? 'Saving is available on Android.' : (ok ? 'Backup saved.' : 'Not saved.'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final bigText = MediaQuery.textScalerOf(context).scale(1) >= 1.6;
    return StickyActions(
      actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (_status != null) ...[
          Semantics(liveRegion: true, child: Text(_status!, style: TextStyle(fontSize: 14, color: c.mute))),
          const SizedBox(height: 8),
        ],
        PillButton(
          key: const ValueKey('backup-save'),
          label: "I've written them down · Save backup file",
          big: true,
          onPressed: _save,
        ),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          'Write these words down, in order, and keep them somewhere safe. They are the only way to open this backup. '
          'Laine does not keep a copy.',
          style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
        ),
        const SizedBox(height: 14),
        LaineCard(
          key: const ValueKey('phrase-grid'),
          child: LayoutBuilder(builder: (context, box) {
            final cols = bigText || box.maxWidth < 280 ? 1 : 2;
            final tileW = cols == 1 ? box.maxWidth : (box.maxWidth - 8) / 2;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (i, w) in widget.phrase.indexed)
                Container(
                  width: tileW,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
                  child: Text('${i + 1}. $w', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink)),
                ),
            ]);
          }),
        ),
        const SizedBox(height: 12),
        Text('Anyone with the file and these words can read your data. Never share the words.',
            style: TextStyle(fontSize: 13, color: c.roseInk)),
      ]),
    );
  }
}

class _RestoreView extends ConsumerStatefulWidget {
  const _RestoreView({required this.bytes});
  final Uint8List bytes;

  @override
  ConsumerState<_RestoreView> createState() => _RestoreViewState();
}

class _RestoreViewState extends ConsumerState<_RestoreView> {
  final _words = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final words = await ref.read(wordlistProvider.future);
      await ref.read(sessionProvider.notifier).restoreBackup(widget.bytes, normalizePhrase(_words.text), words);
      if (mounted) nav.pop();
    } on BackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not restore this backup right now. Your current data was not changed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final created = backupHeader(widget.bytes)?['created'];
    return StickyActions(
      actions: PillButton(key: const ValueKey('restore-go'), label: _busy ? 'Restoring…' : 'Restore backup', big: true, onPressed: _go),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(created == null ? 'Enter your 12-word recovery phrase.' : 'Backup made $created. Enter its 12-word recovery phrase.',
            style: TextStyle(fontSize: 15, color: c.ink)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.inputBorder)),
          child: TextField(
            enableIMEPersonalizedLearning: false,
            key: const ValueKey('restore-words'),
            controller: _words,
            minLines: 3,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            cursorOpacityAnimates: false,
            style: TextStyle(fontSize: 16, color: c.ink),
            decoration: bareInput(hintText: 'word1 word2 word3 …', hintColor: c.mute),
          ),
        ),
        const SizedBox(height: 10),
        Text('Restoring replaces everything in your space with the backup and disconnects any active Partner link. Your decoy space is not affected.',
            style: TextStyle(fontSize: 13, color: c.mute)),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(fontSize: 14, color: c.roseInk))),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// App & Updates
// ---------------------------------------------------------------------------

class _UpdatesCard extends ConsumerWidget {
  const _UpdatesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final u = ref.watch(updateProvider);
    final n = ref.read(updateProvider.notifier);
    return LaineCard(
      key: const ValueKey('updates-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle('App & Updates', icon: Icons.system_update_alt_outlined, sub: u.version?.label ?? 'Version shown on Android'),
        LaineSwitchRow(
          label: 'Auto-check for updates',
          hint: 'At most every 12 hours, from GitHub Releases. Sends no health data.',
          value: u.autoCheck,
          onChanged: n.setAutoCheck,
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: PillButton(
            key: const ValueKey('check-updates'),
            label: u.status == UpdateStatus.checking ? 'Checking…' : 'Check for updates',
            icon: Icons.refresh,
            kind: PillKind.line,
            onPressed: u.status == UpdateStatus.checking ? null : () => n.check(),
          ),
        ),
        if (u.message != null && !u.hasUpdate)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(u.message!, style: TextStyle(fontSize: 14, color: c.mute))),
          ),
        if (u.hasUpdate) ...[const SizedBox(height: 12), const UpdateCard(dismissible: false)],
      ]),
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({required this.info, required this.on, required this.onTap});
  final LifeStageInfo info;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      selected: on,
      label: '${info.name}. ${info.note}',
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(16),
        onActivate: onTap,
        child: PressScale(
          scale: 0.985,
          child: GestureDetector(
            key: ValueKey('stage-${info.mode.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: on ? c.roseTint : c.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: on ? c.rose : c.line),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(info.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                    Text(info.note, style: TextStyle(fontSize: 13, color: c.mute)),
                  ]),
                ),
                if (on) Icon(Icons.check, size: 20, color: c.roseInk),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrivacyMonitor extends ConsumerWidget {
  const _PrivacyMonitor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final status = ref.watch(privacyStatusProvider).value;
    final perms = status?.permissions;
    final cipher = status?.cipher;
    final linked = ref.watch(partnerOwnerProvider.select((p) => p.linked)) &&
        ref.watch(sessionProvider.select((s) => s.kind)) == VaultKind.real;
    final rows = <(String, String)>[
      ('Health data sent online', linked ? 'E2EE Partner Sync only (unreadable by server)' : 'Never (0 bytes)'),
      ('Partner sync', linked ? 'On · end-to-end encrypted' : 'Off'),
      (
        'Network scope',
        perms != null && !perms.internet
            ? 'None'
            : linked
                ? 'GitHub Releases updater + encrypted partner relay'
                : 'GitHub Releases updater only'
      ),
      ('Encrypted database', status == null ? 'Checking…' : (cipher == null ? 'Unavailable' : 'On · $cipher')),
      ('Trackers, ads or analytics', 'None'),
      ('Cloud backup of app data', 'Off'),
    ];
    return LaineCard(
      key: const ValueKey('privacy-monitor'),
      tone: Tone.sage,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Live privacy monitor', icon: Icons.shield_outlined, tone: Tone.sage, tinted: true),
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(k, style: TextStyle(fontSize: 15, color: c.ink))),
              const SizedBox(width: 12),
              Flexible(
                child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
              ),
            ]),
          ),
        const SizedBox(height: 6),
        Text(
          linked
              ? 'Your entries live in an encrypted database on this phone. Partner sync sends only what you chose to share, '
                  'encrypted on this phone with a key the relay never sees. The updater talks only to GitHub Releases. No tracking.'
              : 'Your entries live in an encrypted SQLite database on this phone, with the key in the Android Keystore. '
                  'The only network code in use is the updater, which talks to GitHub Releases and checks each download '
                  'against its SHA-256. Partner sync stays off until you link a partner. No account, no tracking.',
          style: TextStyle(fontSize: 13, height: 1.4, color: c.ink),
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          key: const ValueKey('privacy-notice-open'),
          onPressed: () => showPrivacyNotice(context),
          icon: Icon(Icons.description_outlined, size: 18, color: c.sageInk),
          label: Text('Read the full privacy notice', style: TextStyle(fontWeight: FontWeight.w600, color: c.sageInk)),
        ),
      ]),
    );
  }
}

/// The full privacy notice (lib/engine/privacy_notice.dart), readable offline.
Future<void> showPrivacyNotice(BuildContext context) => showLaineSheet<void>(
      context,
      title: 'Privacy notice',
      full: true,
      builder: (context) {
        final c = context.laine;
        return Padding(
          key: const ValueKey('privacy-notice'),
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Version $privacyNoticeVersion', style: TextStyle(fontSize: 13, color: c.mute)),
            for (final s in privacyNotice) ...[
              const SizedBox(height: 18),
              Semantics(header: true, child: Text(s.heading, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink))),
              for (final p in s.paragraphs)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(p, style: TextStyle(fontSize: 15, height: 1.5, color: c.ink)),
                ),
            ],
          ]),
        );
      },
    );

// ---------------------------------------------------------------------------
// Decoy PIN & Change PIN
// ---------------------------------------------------------------------------

Future<void> showDecoyPinSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'Decoy PIN', builder: (_) => const _DecoyPinView());

class _DecoyPinView extends ConsumerStatefulWidget {
  const _DecoyPinView();

  @override
  ConsumerState<_DecoyPinView> createState() => _DecoyPinViewState();
}

class _DecoyPinViewState extends ConsumerState<_DecoyPinView> {
  String _pin = '';
  String? _first;
  String? _error;
  int _shakes = 0;
  bool _busy = false;
  bool _restoreSecure = false;

  @override
  void initState() {
    super.initState();
    _restoreSecure = ref.read(sessionProvider).blockScreenshots;
    setScreenSecure(true);
  }

  @override
  void dispose() {
    setScreenSecure(_restoreSecure);
    super.dispose();
  }

  Future<void> _digit(String d) async {
    final targetLen = ref.read(sessionProvider).pinLength;
    if (_busy || _pin.length >= targetLen) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < targetLen) return;
    final pin = _pin;
    if (_first == null) {
      setState(() {
        _first = pin;
        _pin = '';
      });
      return;
    }
    if (pin != _first) {
      HapticFeedback.mediumImpact();
      setState(() {
        _first = null;
        _pin = '';
        _error = "Those PINs didn't match. Start again.";
        _shakes++;
      });
      return;
    }
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    try {
      await ref.read(sessionProvider.notifier).setDecoyPin(pin);
      if (mounted) nav.pop();
    } on PinSetupError catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _busy = false;
        _first = null;
        _pin = '';
        _error = e.message;
        _shakes++;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _first = null;
        _pin = '';
        _error = 'Could not save decoy PIN right now. Please try again.';
        _shakes++;
      });
    }
  }

  Future<void> _remove() async {
    if (_busy) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    try {
      await ref.read(sessionProvider.notifier).removeDecoyPin();
      if (mounted) nav.pop();
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not remove decoy PIN right now.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final len = session.pinLength;
    return Column(children: [
      if (session.biometric) ...[
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.roseTint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.rose),
          ),
          child: Text(
            'Fingerprint or face unlock always opens your real vault — turn it off if you may be asked to unlock under pressure.',
            style: TextStyle(fontSize: 14, height: 1.4, color: c.roseInk),
          ),
        ),
      ],
      Text(
        _first == null ? 'Choose a $len-digit decoy PIN, different from your PIN.' : 'Enter the decoy PIN again.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, color: c.ink),
      ),
      PinDots(key: ValueKey('$_shakes-$len'), filled: _pin.length, total: len, shake: _shakes > 0),
      Opacity(
        opacity: _busy ? 0.5 : 1,
        child: PinKeypad(
          onDigit: _digit,
          onBackspace: () {
            if (_busy || _pin.isEmpty) return;
            setState(() => _pin = _pin.substring(0, _pin.length - 1));
          },
        ),
      ),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(
          _error ?? 'The decoy space starts empty. Changing this PIN erases what was in it.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: _error == null ? c.mute : c.roseInk),
        ),
      ),
      if (session.hasDecoy) ...[
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: PillButton(
            key: const ValueKey('remove-decoy-pin'),
            label: 'Remove decoy PIN',
            kind: PillKind.line,
            onPressed: _busy ? null : _remove,
          ),
        ),
      ],
    ]);
  }
}

Future<void> showChangePinSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'Change PIN', builder: (_) => const _ChangePinView());

enum _ChangeStep { currentPin, newPin, confirmNew }

class _ChangePinView extends ConsumerStatefulWidget {
  const _ChangePinView();

  @override
  ConsumerState<_ChangePinView> createState() => _ChangePinViewState();
}

class _ChangePinViewState extends ConsumerState<_ChangePinView> {
  _ChangeStep _step = _ChangeStep.currentPin;
  int _newLen = 6;
  String _pin = '';
  String? _currentPin;
  String? _firstNew;
  String? _error;
  int _shakes = 0;
  bool _busy = false;
  bool _restoreSecure = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(sessionProvider);
    _restoreSecure = s.blockScreenshots;
    _newLen = s.pinLength;
    setScreenSecure(true);
  }

  @override
  void dispose() {
    setScreenSecure(_restoreSecure);
    super.dispose();
  }

  int get _targetLen => _step == _ChangeStep.currentPin ? ref.read(sessionProvider).pinLength : _newLen;

  Future<void> _digit(String d) async {
    final len = _targetLen;
    if (_busy || _pin.length >= len) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < len) return;
    final pin = _pin;
    switch (_step) {
      case _ChangeStep.currentPin:
        setState(() {
          _currentPin = pin;
          _pin = '';
          _step = _ChangeStep.newPin;
        });
      case _ChangeStep.newPin:
        setState(() {
          _firstNew = pin;
          _pin = '';
          _step = _ChangeStep.confirmNew;
        });
      case _ChangeStep.confirmNew:
        if (pin != _firstNew) {
          HapticFeedback.mediumImpact();
          setState(() {
            _firstNew = null;
            _pin = '';
            _step = _ChangeStep.newPin;
            _error = "Those new PINs didn't match. Try again.";
            _shakes++;
          });
          return;
        }
        setState(() => _busy = true);
        final nav = Navigator.of(context);
        try {
          await ref.read(sessionProvider.notifier).changeRealPin(currentPin: _currentPin!, newPin: pin);
          if (mounted) nav.pop();
        } on PinSetupError catch (e) {
          if (!mounted) return;
          HapticFeedback.mediumImpact();
          setState(() {
            _busy = false;
            _pin = '';
            _firstNew = null;
            _currentPin = null;
            _step = _ChangeStep.currentPin;
            _error = e.message;
            _shakes++;
          });
        } on Object {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _pin = '';
            _firstNew = null;
            _currentPin = null;
            _step = _ChangeStep.currentPin;
            _error = 'Could not update your PIN right now. Please try again.';
            _shakes++;
          });
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final len = _targetLen;
    final prompt = switch (_step) {
      _ChangeStep.currentPin => 'Enter your current $len-digit PIN',
      _ChangeStep.newPin => 'Choose a new $_newLen-digit PIN',
      _ChangeStep.confirmNew => 'Enter your new PIN once more',
    };
    return Column(children: [
      Text(prompt, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: c.ink)),
      if (_step == _ChangeStep.newPin && !_busy && ref.watch(sessionProvider.select((s) => s.hasDecoy))) ...[
        const SizedBox(height: 6),
        Text('Your decoy PIN uses $_newLen digits, so your new PIN does too.',
            key: const ValueKey('change-pin-len-locked'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: c.mute)),
      ] else if (_step == _ChangeStep.newPin && !_busy) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          LaineChip(
            key: const ValueKey('change-pin-len-6'),
            label: '6 digits (recommended)',
            on: _newLen == 6,
            onTap: () => setState(() {
              _newLen = 6;
              _pin = '';
            }),
          ),
          LaineChip(
            key: const ValueKey('change-pin-len-4'),
            label: '4 digits',
            on: _newLen == 4,
            onTap: () => setState(() {
              _newLen = 4;
              _pin = '';
            }),
          ),
        ]),
      ],
      PinDots(key: ValueKey('$_shakes-$len-$_step'), filled: _pin.length, total: len, shake: _shakes > 0),
      Opacity(
        opacity: _busy ? 0.5 : 1,
        child: PinKeypad(
          onDigit: _digit,
          onBackspace: () {
            if (_busy || _pin.isEmpty) return;
            setState(() => _pin = _pin.substring(0, _pin.length - 1));
          },
        ),
      ),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(
          _error ?? 'Your entries stay untouched. Only the PIN key wrapping changes.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: _error == null ? c.mute : c.roseInk),
        ),
      ),
    ]);
  }
}

