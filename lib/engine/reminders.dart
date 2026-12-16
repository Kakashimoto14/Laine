/// Local reminder settings and the exact payload handed to Android's AlarmManager.
/// With "Neutral notifications" on (the default), every reminder reads only
/// "Reminder" / "Check your notes": no periods, no pills, no app name on the lock screen.
library;

import 'dates.dart';
import 'models.dart';

enum ReminderKind { pill, period, checkin }

class ReminderSetting {
  const ReminderSetting(this.kind, {this.enabled = false, required this.minuteOfDay});
  final ReminderKind kind;
  final bool enabled;

  /// Minutes after local midnight.
  final int minuteOfDay;

  int get hour => minuteOfDay ~/ 60;
  int get minute => minuteOfDay % 60;

  ReminderSetting copyWith({bool? enabled, int? minuteOfDay}) =>
      ReminderSetting(kind, enabled: enabled ?? this.enabled, minuteOfDay: minuteOfDay ?? this.minuteOfDay);
}

const Map<ReminderKind, int> defaultReminderMinute = {
  ReminderKind.pill: 20 * 60, // 8:00 PM
  ReminderKind.period: 9 * 60, // 9:00 AM, 2 days before the window
  ReminderKind.checkin: 20 * 60 + 30, // 8:30 PM
};

const Map<ReminderKind, int> reminderIds = {ReminderKind.pill: 1, ReminderKind.period: 2, ReminderKind.checkin: 3};

const String neutralTitle = 'Reminder';
const String neutralBody = 'Check your notes';

Map<ReminderKind, ReminderSetting> defaultReminders() => {
      for (final k in ReminderKind.values) k: ReminderSetting(k, minuteOfDay: defaultReminderMinute[k]!),
    };

(String, String) reminderText(ReminderKind kind, {required bool neutral}) {
  if (neutral) return (neutralTitle, neutralBody);
  return switch (kind) {
    ReminderKind.pill => ('Pill reminder', 'Time for your pill'),
    ReminderKind.period => ('Heads up', 'Your period may start in about 2 days'),
    ReminderKind.checkin => ('Daily check-in', 'How are you feeling today?'),
  };
}

/// Builds the reminder list for Android. The period reminder fires once, 2 days before the
/// predicted window opens, and only while forecasting is active.
List<Map<String, Object>> reminderPayload({
  required Map<ReminderKind, ReminderSetting> settings,
  required bool neutral,
  required DayRange? nextPeriod,
  required LifeMode mode,
  required DateTime now,
  bool lossSupport = false,
}) {
  final out = <Map<String, Object>>[];
  for (final kind in ReminderKind.values) {
    final s = settings[kind];
    if (s == null || !s.enabled) continue;
    final (title, body) = reminderText(kind, neutral: neutral);
    final base = <String, Object>{
      'id': reminderIds[kind]!,
      'kind': kind.name,
      'title': title,
      'body': body,
      'hour': s.hour,
      'minute': s.minute,
    };
    if (kind == ReminderKind.period) {
      // Paused in pregnancy and after birth, and after a pregnancy loss (no period nudges then).
      if (nextPeriod == null || lossSupport || mode == LifeMode.pregnant || mode == LifeMode.postpartum) continue;
      final d = dateOfDay(nextPeriod.lo - 2);
      final at = DateTime(d.year, d.month, d.day, s.hour, s.minute);
      if (!at.isAfter(now)) continue;
      out.add({...base, 'daily': false, 'atMillis': at.millisecondsSinceEpoch});
    } else {
      out.add({...base, 'daily': true});
    }
  }
  return out;
}

String formatMinute(int m) {
  final h = m ~/ 60, mm = m % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${mm.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}
