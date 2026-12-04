import 'life_event.dart';

// The nightly summary: counted by plain code from the timeline.

/// "Today: 3 proven, 2 guessed, 1 contradicted" for the real (non-travel)
/// events that touch [day]. Travel is left out because it is always a guess.
String dailySummaryText(List<LifeEvent> events, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  final today = events.where((e) => !e.isTravel && e.start.isBefore(end) && !e.end.isBefore(start));
  int count(ClaimStatus s) => today.where((e) => e.status == s).length;
  return 'Today: ${count(ClaimStatus.proven)} proven, ${count(ClaimStatus.guessed)} guessed, '
      '${count(ClaimStatus.contradicted)} contradicted';
}

/// When to show tonight's summary, or null if that time has already passed.
DateTime? tonightAt(DateTime now, {int hour = 21}) {
  final t = DateTime(now.year, now.month, now.day, hour);
  return now.isBefore(t) ? t : null;
}
