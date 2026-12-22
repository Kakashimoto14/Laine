import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/update_state.dart';
import '../theme/laine_theme.dart';
import '../update/update_manifest.dart';
import 'widgets.dart';

/// Rosewood "Laine vX.Y.Z is ready" card with notes, progress, cancel and dismiss.
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key, this.dismissible = true});
  final bool dismissible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final u = ref.watch(updateProvider);
    final m = u.manifest;
    if (m == null || !u.hasUpdate || (dismissible && u.dismissed)) return const SizedBox.shrink();
    final n = ref.read(updateProvider.notifier);
    final downloading = u.status == UpdateStatus.downloading;
    final total = u.total > 0 ? u.total : m.sizeBytes;
    final pct = total > 0 ? (u.received / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return Container(
      key: const ValueKey('update-card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: c.roseSolid, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.system_update_alt_outlined, size: 22, color: c.onRose),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Laine v${m.versionName} is ready · ${m.sizeLabel}',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.onRose)),
          ),
          if (dismissible && !downloading)
            Semantics(
              button: true,
              label: 'Dismiss update',
              excludeSemantics: true,
              onTap: n.dismiss,
              child: LaineFocusable(
                onActivate: n.dismiss,
                child: PressScale(
                  child: GestureDetector(
                    key: const ValueKey('update-dismiss'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      tapFeedback();
                      n.dismiss();
                    },
                    child: SizedBox(width: 48, height: 48, child: Icon(Icons.close, size: 20, color: c.onRose)),
                  ),
                ),
              ),
            ),
        ]),
        if (m.notes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(m.notes, style: TextStyle(fontSize: 14, height: 1.4, color: c.onRose)),
        ],
        const SizedBox(height: 12),
        if (downloading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 8,
              child: Stack(children: [
                Positioned.fill(child: ColoredBox(color: c.onRose.withValues(alpha: 0.25))),
                FractionallySizedBox(widthFactor: pct, child: ColoredBox(color: c.onRose)),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text('${formatMb(u.received)} / ${formatMb(total)} · ${(pct * 100).round()}%',
                key: const ValueKey('update-progress'), style: TextStyle(fontSize: 13, color: c.onRose)),
          ),
          const SizedBox(height: 8),
          _LightButton(label: 'Cancel', onTap: n.cancel),
        ] else
          _LightButton(
            key: const ValueKey('update-now'),
            label: u.status == UpdateStatus.installing ? 'Opening installer…' : 'Update now',
            onTap: u.status == UpdateStatus.installing ? null : n.download,
          ),
        if (u.message != null) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(u.message!, style: TextStyle(fontSize: 13, color: c.onRose))),
        ],
        const SizedBox(height: 6),
        Text('Downloaded from GitHub and checked against its SHA-256 before installing.',
            style: TextStyle(fontSize: 13, color: c.onRose)),
      ]),
    );
  }
}

class _LightButton extends StatelessWidget {
  const _LightButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: LaineFocusable(
        enabled: enabled,
        onActivate: onTap,
        child: PressScale(
          enabled: enabled,
          child: GestureDetector(
            onTap: enabled
                ? () {
                    tapFeedback();
                    onTap!();
                  }
                : null,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.65,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(color: c.onRose, borderRadius: BorderRadius.circular(999)),
                child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.roseInk)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
