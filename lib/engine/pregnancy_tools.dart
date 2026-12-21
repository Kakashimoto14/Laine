/// Pregnancy tools: contraction timing (5-1-1 guidance), weight log summaries and the
/// compassionate pregnancy-loss support copy. Pure Dart.
library;

class Contraction {
  const Contraction(this.start, this.end);
  final DateTime start;
  final DateTime? end;

  Duration? get duration => end?.difference(start);
}

class ContractionStats {
  const ContractionStats({required this.count, this.avgDuration, this.avgInterval, required this.meets511, required this.guidance});
  final int count;

  /// Average length of the timed contractions.
  final Duration? avgDuration;

  /// Average time from the start of one contraction to the start of the next.
  final Duration? avgInterval;

  /// 5-1-1: about 5 minutes apart, lasting about 1 minute, for 1 hour.
  final bool meets511;
  final String guidance;
}

String formatDuration(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return m == 0 ? '${s}s' : '${m}m ${s.toString().padLeft(2, '0')}s';
}

/// Durations, intervals and the 5-1-1 check over the last hour of timed contractions.
ContractionStats contractionStats(List<Contraction> all, {DateTime? now}) {
  final done = all.where((c) => c.end != null && !c.end!.isBefore(c.start)).toList()..sort((a, b) => a.start.compareTo(b.start));
  const defaultGuidance =
      'Call your hospital or midwife when contractions come about 5 minutes apart, last about 1 minute, for 1 hour (5-1-1). Call right away if your water breaks, you bleed, or the baby moves less.';
  if (done.isEmpty) {
    return const ContractionStats(count: 0, meets511: false, guidance: 'Tap Start when a contraction begins and Stop when it ends.');
  }
  final anchor = now ?? done.last.start;
  final hour = done.where((c) {
    final diff = anchor.difference(c.start);
    return !diff.isNegative && diff <= const Duration(minutes: 60);
  }).toList();
  if (hour.isEmpty) {
    return ContractionStats(count: done.length, meets511: false, guidance: defaultGuidance);
  }
  final durations = [for (final c in hour) c.duration!];
  final intervals = [for (var i = 1; i < hour.length; i++) hour[i].start.difference(hour[i - 1].start)];
  Duration avg(List<Duration> xs) => Duration(milliseconds: xs.fold<int>(0, (a, d) => a + d.inMilliseconds) ~/ xs.length);
  final avgD = avg(durations);
  final avgI = intervals.isEmpty ? null : avg(intervals);
  final span = hour.last.start.difference(hour.first.start);
  final consistentIntervals = intervals.length >= 6 && intervals.every((d) => d <= const Duration(minutes: 7));
  final meets = avgI != null &&
      consistentIntervals &&
      avgI <= const Duration(minutes: 5, seconds: 30) &&
      avgD >= const Duration(seconds: 50) &&
      span >= const Duration(minutes: 55);
  final guidance = meets
      ? 'Your contractions match 5-1-1: about 5 minutes apart, about 1 minute long, for an hour. Call your hospital or midwife now.'
      : defaultGuidance;
  return ContractionStats(count: done.length, avgDuration: avgD, avgInterval: avgI, meets511: meets, guidance: guidance);
}

/// Shown after "Pregnancy ended / loss". Warm, physical and emotional; never celebratory.
const String lossSupportTitle = 'We are so sorry for your loss';
const List<String> lossSupportBody = [
  'There is no right way to feel. Grief can come in waves, and it is okay to rest and ask for help.',
  'Bleeding and cramps can last 1 to 2 weeks. Get care right away for soaking a pad every hour, fever, strong pain or a bad smell.',
  'Your period usually returns in 4 to 8 weeks. Laine has paused pregnancy content and reminders.',
  'Talking helps. Lean on someone you trust, your doctor or midwife, or a support group.',
];
