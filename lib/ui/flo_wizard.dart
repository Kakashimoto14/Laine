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
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    try {
      await ref.read(sessionProvider.notifier).importHistory(plan);
      if (mounted) Navigator.of(context).pop();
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

  void _backToChoose() => setState(() {
        _path = _Path.choose;
        _error = null;
      });

  Widget _backLink(LaineColors c) => Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          button: true,
          label: 'Back to import options',
          excludeSemantics: true,
          onTap: _backToChoose,
          child: LaineFocusable(
            onActivate: _backToChoose,
            child: PressScale(
              child: GestureDetector(
                key: const ValueKey('flo-back'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  tapFeedback();
                  _backToChoose();
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.chevron_left, size: 20, color: c.roseInk),
                      const SizedBox(width: 2),
                      Text('Import options', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.roseInk)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _path == _Path.choose,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _path != _Path.choose) _backToChoose();
        },
        child: switch (_path) {
          _Path.choose => StickyActions(body: _choose(context)),
          _Path.quick => _quick(context),
          _Path.file => _file(context),
        },
      );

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

    // Flatten into small items (intro, month headers, and individual week rows) so lazy
    // rendering builds only rows actually inside the visible viewport above ActionBar.
    final items = <_QuickItem>[const _QuickIntro()];
    for (final m in months) {
      final first = dayOf(m);
      final daysIn = DateTime.utc(m.year, m.month + 1, 0).day;
      final lead = (m.weekday + 6) % 7;
      items.add(_QuickMonthHeader(first));
      final totalSlots = lead + daysIn;
      for (var rowStart = 0; rowStart < totalSlots; rowStart += 7) {
        final days = <int?>[
          for (var col = 0; col < 7; col++)
            () {
              final slot = rowStart + col;
              if (slot < lead || slot >= totalSlots) return null;
              return first + (slot - lead);
            }(),
        ];
        items.add(_QuickWeekRow(days, isLastRow: rowStart + 7 >= totalSlots));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView.builder(
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return switch (item) {
              _QuickIntro() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _backLink(c),
                  Text('Tap the first day of each period you remember.',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                  const SizedBox(height: 4),
                  Text('For an exact length, also tap its last day. Laine fills the days in between.',
                      style: TextStyle(fontSize: 14, color: c.mute)),
                  const SizedBox(height: 12),
                  const SectionLabel('Usual period length'),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final n in const [4, 5, 6, 7])
                      LaineChip(key: ValueKey('flo-len-$n'), label: '$n days', on: _len == n, onTap: () => setState(() => _len = n)),
                  ]),
                  const SizedBox(height: 12),
                ]),
              _QuickMonthHeader(:final firstDay) => _MiniMonthHeader(firstDay: firstDay),
              _QuickWeekRow(:final days, :final isLastRow) => _MiniWeekRow(
                  days: days,
                  today: today,
                  selected: _starts,
                  filled: filled,
                  bottomPad: isLastRow ? 14 : 0,
                  onTap: (d) {
                    HapticFeedback.selectionClick();
                    setState(() => _starts.contains(d) ? _starts.remove(d) : _starts.add(d));
                  },
                ),
            };
          },
        ),
      ),
      ActionBar(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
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
          if (_error != null) ...[
            const SizedBox(height: 6),
            Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: c.roseInk))),
          ],
          const SizedBox(height: 10),
          PillButton(
            key: const ValueKey('flo-quick-save'),
            label: _busy ? 'Saving…' : 'Save & calculate',
            big: true,
            onPressed: periods.isEmpty || _busy ? null : () => _save(quickTapImport(_starts, _len, today: today)),
          ),
        ]),
      ),
    ]);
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
        _backLink(c),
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
          Semantics(
            liveRegion: true,
            child: Text(_error!, key: const ValueKey('flo-error'), style: TextStyle(fontSize: 14, color: c.roseInk)),
          ),
        ],
        if (plan != null) ...[
          const SizedBox(height: 16),
          LaineCard(
            key: const ValueKey('flo-preview'),
            tone: Tone.sage,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CardTitle('Preview', icon: Icons.visibility_outlined, tone: Tone.sage, tinted: true),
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
              Text('Your Laine entries always win: Flo only fills empty days.', style: TextStyle(fontSize: 14, color: c.mute)),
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
          Text(sub, style: TextStyle(fontSize: 14, color: c.mute)),
        ]),
      ),
      Icon(Icons.chevron_right, color: c.mute),
    ]);
  }
}

sealed class _QuickItem {
  const _QuickItem();
}

class _QuickIntro extends _QuickItem {
  const _QuickIntro();
}

class _QuickMonthHeader extends _QuickItem {
  const _QuickMonthHeader(this.firstDay);
  final int firstDay;
}

class _QuickWeekRow extends _QuickItem {
  const _QuickWeekRow(this.days, {required this.isLastRow});
  final List<int?> days;
  final bool isLastRow;
}

class _MiniMonthHeader extends StatelessWidget {
  const _MiniMonthHeader({required this.firstDay});
  final int firstDay;

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        header: true,
        child: Text(fmtMonthYear(firstDay), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
      ),
      const SizedBox(height: 6),
      ExcludeSemantics(
        child: Row(children: [
          for (final wd in _weekdays)
            Expanded(
              child: Center(
                child: Text(wd, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.mute)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 2),
    ]);
  }
}

/// One 7-column week row inside the quick-tap calendar (48 dp tap targets, future days disabled).
class _MiniWeekRow extends StatelessWidget {
  const _MiniWeekRow({
    required this.days,
    required this.today,
    required this.selected,
    required this.filled,
    required this.bottomPad,
    required this.onTap,
  });

  final List<int?> days;
  final int today;
  final Set<int> selected;
  final Set<int> filled;
  final double bottomPad;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPad),
      child: Row(children: [
        for (final day in days)
          Expanded(
            child: day == null
                ? const SizedBox(height: 48)
                : () {
                    final on = selected.contains(day);
                    final fill = !on && filled.contains(day);
                    final future = day > today;
                    final numDay = dateOfDay(day).day;
                    return SizedBox(
                      height: 48,
                      child: Semantics(
                        button: !future,
                        enabled: !future,
                        selected: on,
                        excludeSemantics: true,
                        onTap: future ? null : () => onTap(day),
                        label: '${fmtDay(day)}${on ? ', tapped' : fill ? ', period day' : future ? ', future date' : ''}',
                        child: GestureDetector(
                          key: ValueKey('flo-day-$day${on ? '-on' : fill ? '-fill' : ''}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: future ? null : () => onTap(day),
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: on ? c.roseSolid : (fill ? c.roseTint : Colors.transparent),
                                shape: BoxShape.circle,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '$numDay',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                                    color: on
                                        ? c.onRose
                                        : (fill ? c.roseInk : (future ? c.mute.withValues(alpha: 0.45) : c.ink)),
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
          ),
      ]),
    );
  }
}

