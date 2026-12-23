import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/dates.dart';
import '../engine/report.dart';
import '../report/pdf_report.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'native.dart';
import 'widgets.dart';

Future<void> showReportSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'Doctor report', full: true, scroll: false, builder: (_) => const ReportView());

class ReportView extends ConsumerStatefulWidget {
  const ReportView({super.key});

  @override
  ConsumerState<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends ConsumerState<ReportView> {
  bool _open = false;
  bool _busy = false;
  String _status = '';

  Future<void> _copy(DoctorReport r) async {
    await copySensitive(r.plainText);
    if (mounted) setState(() => _status = 'Copied. Paste it into a message or note.');
  }

  Future<void> _pdf(DoctorReport r, {required bool save}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Making your PDF on this phone…';
    });
    final bytes = await buildReportPdf(r);
    final name = 'Laine-report-${fmtDay(r.prepared).replaceAll(' ', '-')}.pdf';
    // The system share or save screen briefly hides Laine; don't lock for that short trip.
    ref.read(sessionProvider.notifier).pauseAutoLock();
    String msg;
    if (save) {
      final ok = await savePdf(bytes, name);
      msg = ok == null ? 'Saving is available on Android.' : (ok ? 'PDF saved.' : 'Not saved.');
    } else {
      final out = await sharePdf(bytes, name);
      msg = switch (out) {
        ShareOutcome.done => 'PDF ready to save, print or share.',
        ShareOutcome.unavailable => 'Sharing is available on Android.',
        ShareOutcome.failed => 'Could not open the share screen.',
      };
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final m = ref.watch(todayModelProvider);
    if (m == null) return const SizedBox.shrink();
    final r = m.report;
    return StickyActions(
      actions: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PillButton(
          key: const ValueKey('report-pdf'),
          label: 'Share PDF',
          icon: Icons.ios_share,
          onPressed: _busy ? null : () => _pdf(r, save: false),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: PillButton(
              key: const ValueKey('report-save'),
              label: 'Save PDF',
              icon: Icons.save_alt_outlined,
              kind: PillKind.line,
              onPressed: _busy ? null : () => _pdf(r, save: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: PillButton(
              key: const ValueKey('report-copy'),
              label: 'Copy text',
              icon: Icons.content_copy,
              kind: PillKind.line,
              onPressed: () => _copy(r),
            ),
          ),
        ]),
        if (_status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(liveRegion: true, child: Text(_status, style: TextStyle(fontSize: 13, color: c.mute))),
          ),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('One page for your OB-GYN', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.roseInk)),
            Text('Cycle summary', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.ink)),
            Text('Prepared ${fmtDay(r.prepared)} on this phone. ${DoctorReport.noteLine}',
                style: TextStyle(fontSize: 13, color: c.mute)),
            const SizedBox(height: 10),
            for (final (i, (k, v)) in r.rows.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: c.line))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 42, child: Text(k, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink))),
                  const SizedBox(width: 8),
                  Expanded(flex: 58, child: Text(v, style: TextStyle(fontSize: 14, color: c.ink))),
                ]),
              ),
            const SizedBox(height: 10),
            Text('Things to ask about', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
            const SizedBox(height: 4),
            if (r.asks.isEmpty)
              Text('Nothing flagged', key: const ValueKey('report-nothing'), style: TextStyle(fontSize: 14, color: c.ink))
            else
              for (final a in r.asks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('•  ', style: TextStyle(fontSize: 14, color: c.ink)),
                    Expanded(child: Text(a, style: TextStyle(fontSize: 14, height: 1.4, color: c.ink))),
                  ]),
                ),
            const SizedBox(height: 6),
            Text('Created privately on your phone.', key: const ValueKey('report-footer'), style: TextStyle(fontSize: 13, color: c.mute)),
          ]),
        ),
        const SizedBox(height: 12),
        _PlainText(text: r.plainText, open: _open, onToggle: () => setState(() => _open = !_open)),
      ]),
    );
  }
}

class _PlainText extends StatelessWidget {
  const _PlainText({required this.text, required this.open, required this.onToggle});
  final String text;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(LaineRadius.panel), border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          button: true,
          expanded: open,
          label: 'Plain text version',
          excludeSemantics: true,
          onTap: onToggle,
          child: LaineFocusable(
            borderRadius: BorderRadius.circular(16),
            onActivate: onToggle,
            child: PressScale(
              child: GestureDetector(
                key: const ValueKey('report-plain-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  tapFeedback();
                  onToggle();
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(child: Text('Plain text version', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink))),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: context.motion(220),
                        child: Icon(Icons.expand_more, size: 22, color: c.mute),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SelectableText(text, key: const ValueKey('report-plain'), style: TextStyle(fontSize: 13, height: 1.45, color: c.ink)),
          ),
      ]),
    );
  }
}
