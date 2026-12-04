// Find the date a question is about, e.g. "What happened yesterday?".
// Pure Dart so it can be unit tested. Dates are read the Indian way (day/month).

/// A time window: from [start] (inclusive) to [end] (exclusive).
class DateWindow {
  final DateTime start;
  final DateTime end;
  const DateWindow(this.start, this.end);

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  @override
  String toString() => 'DateWindow($start - $end)';
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};
const _weekdayNames = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

const _fullMonths = [
  'january', 'february', 'march', 'april', 'may', 'june',
  'july', 'august', 'september', 'october', 'november', 'december',
];

/// Month number for "dec" or "december" (also "sept"); null for any other word.
int? _monthOf(String word) {
  if (_months.containsKey(word)) return _months[word];
  if (word == 'sept') return 9;
  final i = _fullMonths.indexOf(word);
  return i >= 0 ? i + 1 : null;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
DateWindow _wholeDay(DateTime d) => DateWindow(_day(d), _day(d).add(const Duration(days: 1)));

/// Returns the window the question refers to, or null if it names no date.
DateWindow? parseDateWindow(String question, DateTime now) {
  final q = question.toLowerCase();
  final today = _day(now);

  if (q.contains('day before yesterday')) return _wholeDay(today.subtract(const Duration(days: 2)));
  if (q.contains('yesterday') || q.contains('last night')) {
    return _wholeDay(today.subtract(const Duration(days: 1)));
  }
  if (q.contains('today') || q.contains('tonight') || RegExp(r'this (morning|afternoon|evening)').hasMatch(q)) {
    return _wholeDay(today);
  }
  if (q.contains('last week')) return DateWindow(today.subtract(const Duration(days: 7)), today);
  if (q.contains('this week')) {
    return DateWindow(today.subtract(Duration(days: today.weekday - 1)), today.add(const Duration(days: 1)));
  }

  // Weekday: "on Monday", "last Friday" -> the most recent such day before today.
  for (var i = 0; i < 7; i++) {
    if (RegExp('\\b${_weekdayNames[i]}\\b').hasMatch(q)) {
      var back = (today.weekday - (i + 1)) % 7;
      if (back == 0) back = 7; // "Monday" asked on a Monday means last week
      return _wholeDay(today.subtract(Duration(days: back)));
    }
  }

  // "3 Dec", "3rd of December", "December 3".
  int? day, month;
  for (final m in RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([a-z]+)\b').allMatches(q)) {
    if (_monthOf(m.group(2)!) != null) {
      day = int.parse(m.group(1)!);
      month = _monthOf(m.group(2)!);
      break;
    }
  }
  if (day == null) {
    for (final m in RegExp(r'\b([a-z]+)\s+(\d{1,2})(?:st|nd|rd|th)?\b').allMatches(q)) {
      if (_monthOf(m.group(1)!) != null) {
        day = int.parse(m.group(2)!);
        month = _monthOf(m.group(1)!);
        break;
      }
    }
  }

  // "3/12" or "3/12/2026" (day/month).
  int? year;
  final slash = RegExp(r'\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?\b').firstMatch(q);
  if (day == null && slash != null) {
    day = int.parse(slash.group(1)!);
    month = int.parse(slash.group(2)!);
    if (slash.group(3) != null) {
      year = int.parse(slash.group(3)!);
      if (year < 100) year += 2000;
    }
  }

  if (day != null && month != null && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
    var date = DateTime(year ?? today.year, month, day);
    if (date.month != month) return null; // e.g. 31 Feb
    // Without a year, a future date means last year's.
    if (year == null && date.isAfter(today)) date = DateTime(today.year - 1, month, day);
    return _wholeDay(date);
  }
  return null;
}
