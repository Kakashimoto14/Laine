import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/vault_service.dart';
import '../engine/copy.dart';
import '../engine/models.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'lock_screen.dart' show PinDots, PinKeypad;
import 'native.dart';
import 'painters.dart';
import 'report_sheet.dart';
import 'sheets.dart';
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
  'PCOS': 'pcos',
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
    final notifier = ref.read(sessionProvider.notifier);
    final real = session.kind == VaultKind.real;

    final children = <Widget>[
      Row(children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
          child: LaineMark(color: c.rose, size: 32),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Laine', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.ink)),
            Text('Everything stays on this phone', style: TextStyle(fontSize: 13, color: c.mute)),
          ]),
        ),
      ]),
      LaineCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          LinkRow(
            icon: Icons.description_outlined,
            title: 'One-page OB-GYN report',
            sub: 'Copy or save a clean summary for your doctor',
            onTap: () => showReportSheet(context),
          ),
          LinkRow(
            icon: Icons.chat_bubble_outline,
            tone: Tone.sage,
            title: 'Ask Laine offline',
            sub: 'Built-in library, no internet needed',
            onTap: () => showAskSheet(context),
          ),
        ]),
      ),
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Life stage', icon: Icons.layers_outlined, sub: 'Changes predictions and content'),
          for (final st in lifeStages) ...[
            _StageRow(info: st, on: st.mode == snap.mode, onTap: () => notifier.setLifeStage(st.mode)),
            const SizedBox(height: 8),
          ],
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
              child: Text('With PCOS on, predictions use a wider range, because cycles can vary more.',
                  style: TextStyle(fontSize: 13, color: c.mute)),
            ),
        ]),
      ),
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Theme', icon: Icons.wb_sunny_outlined),
          ThemeChoice(dusk: session.dusk, onChanged: notifier.setDusk),
        ]),
      ),
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Discretion', icon: Icons.lock_outline),
          LaineSwitchRow(
            label: 'Neutral notifications',
            hint: 'Preview: “${snap.neutralNotifications ? 'Reminder' : 'Your period may start in 2 days'}”',
            value: snap.neutralNotifications,
            onChanged: notifier.setNeutralNotifications,
          ),
          if (snap.mode == LifeMode.teen)
            LaineSwitchRow(
              label: 'Show sex & intimacy logging',
              hint: 'Hidden by default in First periods mode',
              value: snap.teenIntimacy,
              onChanged: notifier.setTeenIntimacy,
            ),
          if (real)
            LinkRow(
              icon: Icons.vpn_key_outlined,
              tone: Tone.mauve,
              title: session.hasDecoy ? 'Change decoy PIN' : 'Set a decoy PIN',
              sub: 'Opens a separate, empty space. Your real entries are never opened.',
              onTap: () => showDecoyPinSheet(context),
            ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Lock now', icon: Icons.lock_outline, kind: PillKind.line, onPressed: notifier.lock),
          ),
        ]),
      ),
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
              if (ok == true) await notifier.deleteEverything();
            },
          ),
        ),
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
      child: GestureDetector(
        key: ValueKey('stage-${info.mode.name}'),
        onTap: onTap,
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
    final String internet;
    if (status == null) {
      internet = 'Checking…';
    } else if (perms == null) {
      internet = 'Checked on Android only';
    } else if (!perms.internet) {
      internet = 'Not requested ✓';
    } else if (perms.debuggable) {
      internet = 'Debug build only (developer tools)';
    } else {
      internet = 'Requested';
    }
    final cipher = status?.cipher;
    final rows = <(String, String)>[
      ('Internet permission (checked by Android)', internet),
      ('Encrypted database', status == null ? 'Checking…' : (cipher == null ? 'Unavailable' : 'On · $cipher')),
      ('Trackers, ads or analytics', 'None'),
      ('Cloud backup of app data', 'Off'),
    ];
    return LaineCard(
      key: const ValueKey('privacy-monitor'),
      tone: Tone.sage,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Live privacy monitor', icon: Icons.shield_outlined, tone: Tone.sage),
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
          'Your entries are stored in an encrypted SQLite database on this phone (SQLite3 Multiple Ciphers). The key '
          'lives in the Android Keystore. Laine has no account and cannot reach the internet.',
          style: TextStyle(fontSize: 13, height: 1.4, color: c.ink),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Decoy PIN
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

  Future<void> _digit(String d) async {
    if (_busy || _pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < 4) return;
    final pin = _pin;
    if (_first == null) {
      setState(() {
        _first = pin;
        _pin = '';
      });
      return;
    }
    if (pin != _first) {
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
      nav.pop();
    } on PinSetupError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _first = null;
        _pin = '';
        _error = e.message;
        _shakes++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Column(children: [
      Text(
        _first == null ? 'Choose a 4-digit decoy PIN, different from your PIN.' : 'Enter the decoy PIN again.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, color: c.ink),
      ),
      PinDots(key: ValueKey(_shakes), filled: _pin.length, total: 4, shake: _shakes > 0),
      PinKeypad(onDigit: _digit, onBackspace: () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1))),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(_error ?? 'The decoy space starts empty. Changing this PIN erases what was in it.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: _error == null ? c.mute : c.roseInk)),
      ),
    ]);
  }
}
