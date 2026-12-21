import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/flo_importer.dart';
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'native.dart' as native;
import 'sheets.dart' show SectionLabel;
import 'widgets.dart';

/// "Switch from Flo": quick-tap past periods, or import Flo's export file. 100% on-device.
/// With [onPlan] (onboarding, before a vault exists) the result is handed back instead of saved.
Future<void> showSwitchFromFlo(BuildContext context, {ValueChanged<HistoryImport>? onPlan}) => showLaineSheet<void>(
      context,
      title: 'Switch from Flo',
      full: true,
      scroll: false,
      builder: (_) => FloWizard(onPlan: onPlan),
    );

enum _Path { choose, quick, file }

class FloWizard extends ConsumerStatefulWidget {
  const FloWizard({super.key, this.onPlan});
  final ValueChanged<HistoryImport>? onPlan;

  @override
  ConsumerState<FloWizard> createState() => _FloWizardState();
}

class _FloWizardState extends ConsumerState<FloWizard> {
  _Path _path = _Path.choose;
  final Set<int> _starts = {};
  int _len = 5;
  HistoryImport? _plan;
  String? _error;
  bool _busy = false;

  int get _today => ref.read(todayProvider);

  Future<void> _save(HistoryImport plan) async {
    final onPlan = widget.onPlan;
    if (onPlan != null) {
      onPlan(plan);
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    try {
      await ref.read(sessionProvider.notifier).importHistory(plan);
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Nothing was changed. The import could not be saved, so your data is exactly as it was.';
        });
      }
    }
  }

  Future<void> _pickFile() async {
    setState(() => _error = null);
    ref.read(sessionProvider.notifier).pauseAutoLock();
    final bytes = await native.openFile();
    if (bytes == null || !mounted) return;
    try {
      final text = utf8.decode(bytes, allowMalformed: true);
      final plan = parseFloExport(text, today: _today);
      if (plan.isEmpty) throw const FloImportException('This Flo file has no periods or logs to import.');
      setState(() => _plan = plan);
    } on FloImportException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => switch (_path) {
        _Path.choose => StickyActions(body: _choose(context)),
        _Path.quick => _quick(context),
        _Path.file => _file(context),
      };

  Widget _choose(BuildContext context) {
    final c = context.laine;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Bring your history so predictions start sharp. Nothing is uploaded: 0 bytes leave this phone.',
          style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
      const SizedBox(height: 16),
      LaineCard(
        key: const ValueKey('flo-path-quick'),
        onTap: () => setState(() => _path = _Path.quick),
        child: _PathRow(icon: Icons.touch_app_outlined, title: '30-second quick-tap', sub: 'Tap the start day of each past period'),
      ),
      const SizedBox(height: 10),
      LaineCard(
        key: const ValueKey('flo-path-file'),
        onTap: () => setState(() => _path = _Path.file),
        child: _PathRow(icon: Icons.upload_file_outlined, title: 'Import my Flo file', sub: 'Periods, symptoms, moods and notes'),
      ),
    ]);
  }

  Widget _quick(BuildContext context) {
    final c = context.laine;
    final today = _today;
    final months = [for (var i = 0; i < 12; i++) DateTime.utc(dateOfDay(today).year, dateOfDay(today).month - i, 1)];
    final periods = quickTapPeriods(_starts, _len, today: today);
    final filled = {for (final p in periods) for (var d = p.lo; d <= p.hi; d++) d};
    final warnings = quickTapWarnings(periods);
    return StickyActions(
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Tap the first day of each period you remember.', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
        const SizedBox(height: 4),
        Text('For an exact length, also tap its last day. Laine fills the days in between.',
            style: TextStyle(fontSize: 14, color: c.mute)),
        const SizedBox(height: 12),
        const SectionLabel('Usual period length'),
        Wrap(spacing: 8, children: [
          for (final n in const [4, 5, 6, 7])
            LaineChip(key: ValueKey('flo-len-$n'), label: '$n days', on: _len == n, onTap: () => setState(() => _len = n)),
        ]),
        const SizedBox(height: 12),
        for (final m in months)
          _MiniMonth(
            month: m,
            today: today,
            selected: _starts,
            filled: filled,
            onTap: (d) {
              HapticFeedback.selectionClick();
              setState(() => _starts.contains(d) ? _starts.remove(d) : _starts.add(d));
            },
          ),
      ]),
      actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          liveRegion: true,
          child: Text(
            periods.isEmpty
                ? 'No periods tapped yet'
                : '${periods.length} ${periods.length == 1 ? 'period' : 'periods'}: '
                    '${periods.reversed.take(3).map((p) => '${fmtRange(p.lo, p.hi)} (${p.hi - p.lo + 1}d)').join(' · ')}'
                    '${periods.length > 3 ? ' · +${periods.length - 3} more' : ''}',
            key: const ValueKey('flo-quick-summary'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: c.ink),
          ),
        ),
        for (final w in warnings.take(2))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(w, key: const ValueKey('flo-quick-warning'), style: TextStyle(fontSize: 13, color: c.peachInk)),
          ),
        if (_error != null) ...[const SizedBox(height: 6), Text(_error!, style: TextStyle(color: c.roseInk))],
        const SizedBox(height: 10),
        PillButton(
          key: const ValueKey('flo-quick-save'),
          label: _busy ? 'Saving…' : 'Save & calculate',
          big: true,
          onPressed: periods.isEmpty || _busy ? null : () => _save(quickTapImport(_starts, _len, today: today)),
        ),
      ]),
    );
  }

  Widget _file(BuildContext context) {
    final c = context.laine;
    final plan = _plan;
    final steps = [
      'In Flo, tap your avatar (Menu), then Help, then Contact us.',
      'Turn off Anonymous Mode first: Flo cannot export data in Anonymous Mode.',
      'Send the request message below. Flo emails your data, usually as a password-protected archive.',
      'Extract the archive with a file manager, then choose the .json (or .txt) file here.',
    ];
    return StickyActions(
      actions: plan == null
          ? null
          : PillButton(
              key: const ValueKey('flo-import-save'),
              label: _busy ? 'Importing…' : 'Import into Laine',
              big: true,
              onPressed: _busy ? null : () => _save(plan),
            ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, s) in steps.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.peachTint, shape: BoxShape.circle),
              child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w700, color: c.peachInk)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(s, style: TextStyle(fontSize: 15, height: 1.4, color: c.ink))),
          ]),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        PillButton(
          key: const ValueKey('flo-copy-request'),
          label: 'Copy request message',
          icon: Icons.copy_outlined,
          kind: PillKind.line,
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: floExportRequestMessage));
            ref.read(sessionProvider.notifier).showToast('Request message copied');
          },
        ),
        PillButton(
          key: const ValueKey('flo-choose-file'),
          label: 'Choose Flo export file',
          icon: Icons.folder_open_outlined,
          onPressed: _pickFile,
        ),
      ]),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, key: const ValueKey('flo-error'), style: TextStyle(fontSize: 14, color: c.roseInk)),
      ],
      if (plan != null) ...[
        const SizedBox(height: 16),
        LaineCard(
          key: const ValueKey('flo-preview'),
          tone: Tone.sage,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('Preview', icon: Icons.visibility_outlined, tone: Tone.sage),
            Text(plan.summary, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
            if (plan.periods.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('From ${fmtDay(plan.periods.first.lo)} to ${fmtDay(plan.periods.last.lo)}',
                    style: TextStyle(fontSize: 14, color: c.mute)),
              ),
            if (plan.skippedCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${plan.skippedCount} entries could not be read and will be skipped.',
                    style: TextStyle(fontSize: 14, color: c.mute)),
              ),
            const SizedBox(height: 6),
            Text('Your Laine entries always win: Flo only fills empty days.', style: TextStyle(fontSize: 13.5, color: c.mute)),
          ]),
        ),
      ],
    ]),
    );
  }
}

class _PathRow extends StatelessWidget {
  const _PathRow({required this.icon, required this.title, required this.sub});
  final IconData icon;
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Row(children: [
      Icon(icon, color: c.peachInk),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
          Text(sub, style: TextStyle(fontSize: 13.5, color: c.mute)),
        ]),
      ),
      Icon(Icons.chevron_right, color: c.mute),
    ]);
  }
}

/// A compact month grid for quick-tap (future days disabled).
class _MiniMonth extends StatelessWidget {
  const _MiniMonth({required this.month, required this.today, required this.selected, required this.filled, required this.onTap});
  final DateTime month;
  final int today;
  final Set<int> selected;

  /// Days that will be saved as period days (tapped or filled in).
  final Set<int> filled;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final first = dayOf(month);
    final daysIn = DateTime.utc(month.year, month.month + 1, 0).day;
    final lead = (month.weekday + 6) % 7;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(fmtMonthYear(first), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth / 7).floorToDouble();
          return Wrap(children: [
            for (var i = 0; i < lead; i++) SizedBox(width: w, height: 40),
            for (var d = 0; d < daysIn; d++)
              () {
                final day = first + d;
                final on = selected.contains(day);
                final fill = !on && filled.contains(day);
                final future = day > today;
                return SizedBox(
                  width: w,
                  height: 40,
                  child: Semantics(
                    button: !future,
                    selected: on,
                    label: '${fmtDay(day)}${on ? ', tapped' : fill ? ', period day' : ''}',
                    child: GestureDetector(
                      key: ValueKey('flo-day-$day${on ? '-on' : fill ? '-fill' : ''}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: future ? null : () => onTap(day),
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: on ? c.rose : (fill ? c.roseTint : Colors.transparent),
                            shape: BoxShape.circle,
                          ),
                          child: Text('${d + 1}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                                color: on ? c.onRose : (fill ? c.roseInk : (future ? c.line : c.ink)),
                              )),
                        ),
                      ),
                    ),
                  ),
                );
              }(),
          ]);
        }),
      ]),
    );
  }
}

