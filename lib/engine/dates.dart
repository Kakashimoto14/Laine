import 'package:intl/intl.dart';

/// The engine counts time in whole calendar days since 1970-01-01 (UTC).
/// Using plain integers keeps every rule free of time-zone and DST bugs.
int dayOf(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

/// Today's local calendar date as an engine day number.
int todayDay() => dayOf(DateTime.now());

DateTime dateOfDay(int day) =>
    DateTime.fromMillisecondsSinceEpoch(day * Duration.millisecondsPerDay, isUtc: true);

final DateFormat _monthDay = DateFormat('MMM d', 'en_US');
final DateFormat _weekday = DateFormat('E', 'en_US');
final DateFormat _monthYear = DateFormat('MMMM yyyy', 'en_US');

/// "Dec 16"
String fmtDay(int day) => _monthDay.format(dateOfDay(day));

/// "Dec 31 – Jan 6" (a single date when both ends match).
String fmtRange(int lo, int hi) => lo == hi ? fmtDay(lo) : '${fmtDay(lo)} – ${fmtDay(hi)}';

/// "Wed"
String weekdayShort(int day) => _weekday.format(dateOfDay(day));

/// "December 2026"
String fmtMonthYear(int day) => _monthYear.format(dateOfDay(day));

/// Day of month, 1–31.
int dayOfMonth(int day) => dateOfDay(day).day;

/// Monday of the week containing [day].
int mondayOf(int day) => day - ((dateOfDay(day).weekday + 6) % 7);
