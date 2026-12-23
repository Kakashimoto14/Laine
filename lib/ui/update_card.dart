import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/dates.dart';
import '../state/update_state.dart';
import '../theme/laine_theme.dart';
import '../update/update_manifest.dart';
import 'widgets.dart';

/// Everything about one waiting update: what changed, how big it is, and one button that always
/// says what happens next (download, continue, install).
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key, this.dismissible = true});

  /// On Today it can be put off for a few days. Under You it always shows.
  final bool dismissible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updateProvider);
    final m = u.manifest;
    if (dismissible && u.whatsNew && !u.hasUpdate) return const Padding(padding: EdgeInsets.only(bottom: 12), child: _WhatsNewCard());
    if (m == null || !u.hasUpdate || (dismissible && u.dismissed)) return const SizedBox.shrink();
    final content = _UpdateBody(u: u, m: m, dismissible: dismissible);
    return dismissible
        ? Padding(padding: const EdgeInsets.only(bottom: 12), child: LaineCard(key: const ValueKey('update-card'), child: content))
        : KeyedSubtree(key: const ValueKey('update-card'), child: content);
  }
}

class _UpdateBody extends ConsumerWidget {
  const _UpdateBody({required this.u, required this.m, required this.dismissible});
  final UpdateState u;
  final UpdateManifest m;
  final bool dismissible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final n = ref.read(updateProvider.notifier);
    final downloading = u.status == UpdateStatus.downloading;
    final ready = u.status == UpdateStatus.ready || u.status == UpdateStatus.needsPermission;
    final started = u.received > 0 && !ready;
    final body = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    final quiet = TextStyle(fontSize: 14, height: 1.4, color: c.mute);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CardTitle(
        ready ? 'Laine v${m.versionName} is ready to install' : 'Laine v${m.versionName} is available',
        icon: Icons.system_update_alt_outlined,
        sub: ready ? 'Downloaded and checked' : '${m.sizeLabel} download',
      ),
      for (final line in m.noteLines)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 10),
              child: Container(width: 5, height: 5, decoration: BoxDecoration(color: c.roseSolid, shape: BoxShape.circle)),
            ),
            Expanded(child: Text(line, style: body)),
          ]),
        ),
      if (downloading || started) ...[
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: u.progress,
            minHeight: 8,
            backgroundColor: c.track,
            valueColor: AlwaysStoppedAnimation(c.roseSolid),
            semanticsLabel: 'Update download',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          u.retrying
              ? 'Connection dropped. Trying again…'
              : '${formatMb(u.received)} of ${m.sizeLabel} · ${(u.progress * 100).round()}%',
          key: const ValueKey('update-progress'),
          style: quiet,
        ),
      ],
      const SizedBox(height: 10),
      if (downloading)
        PillButton(key: const ValueKey('update-pause'), label: 'Pause', kind: PillKind.line, onPressed: n.cancel)
      else
        PillButton(
          key: const ValueKey('update-now'),
          label: ready ? 'Install' : (started ? 'Continue download' : 'Download and install'),
          onPressed: ready ? n.install : n.download,
        ),
      if (dismissible && !downloading) ...[
        const SizedBox(height: 8),
        PillButton(key: const ValueKey('update-dismiss'), label: 'Not now', kind: PillKind.line, onPressed: n.dismiss),
      ],
      if (u.message != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(liveRegion: true, child: Text(u.message!, key: const ValueKey('update-message'), style: body)),
        ),
      const SizedBox(height: 10),
      Text('Comes from GitHub and is checked before it installs. Your entries stay on this phone.', style: quiet),
    ]);
  }
}

/// Shown once on Today after an update.
class _WhatsNewCard extends ConsumerWidget {
  const _WhatsNewCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final n = ref.read(updateProvider.notifier);
    final name = ref.watch(updateProvider.select((u) => u.version?.name)) ?? '';
    void open() {
      n.seenWhatsNew();
      showWhatsNew(context);
    }

    return LaineCard(
      key: const ValueKey('whats-new-card'),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.auto_awesome_outlined, size: 22, color: c.roseInk),
          const SizedBox(width: 12),
          Expanded(child: Text('Laine is updated to v$name', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink))),
          RoundIconButton(key: const ValueKey('whats-new-close'), icon: Icons.close, label: 'Close', color: c.mute, onPressed: n.seenWhatsNew),
        ]),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: PillButton(key: const ValueKey('whats-new-open'), label: 'See what changed', kind: PillKind.line, onPressed: open),
        ),
      ]),
    );
  }
}

/// Release notes for this and earlier versions, read from the app itself.
Future<void> showWhatsNew(BuildContext context) => showLaineSheet<void>(
      context,
      title: "What's new",
      full: true,
      builder: (_) => const _WhatsNewList(),
    );

class _WhatsNewList extends ConsumerWidget {
  const _WhatsNewList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final notes = ref.watch(releaseNotesProvider);
    final list = notes.value;
    if (list == null) {
      return Text(notes.hasError ? 'Could not read the notes.' : 'Loading…', style: TextStyle(fontSize: 15, color: c.mute));
    }
    return Column(key: const ValueKey('whats-new-list'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, v) in list.take(8).indexed) ...[
        if (i > 0) const SizedBox(height: 12),
        LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardTitle('Version ${v.version}', sub: i == 0 ? 'The version you have' : null),
            for (final item in v.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(item, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
              ),
          ]),
        ),
      ],
    ]);
  }
}

/// "Last checked" in words, for the App card under You.
String lastCheckedLabel(DateTime? last, DateTime now) {
  if (last == null) return 'Not checked yet';
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(last.year, last.month, last.day)).inDays;
  final h = last.hour % 12 == 0 ? 12 : last.hour % 12;
  final time = '$h:${last.minute.toString().padLeft(2, '0')} ${last.hour < 12 ? 'AM' : 'PM'}';
  return switch (days) {
    0 => 'Last checked today, $time',
    1 => 'Last checked yesterday, $time',
    _ => 'Last checked ${fmtDay(dayOf(last))}',
  };
}
