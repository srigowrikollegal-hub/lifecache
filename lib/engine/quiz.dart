import 'dart:math';

import 'life_event.dart';

// Memory practice quiz. Questions are built ONLY from PROVEN events, by plain
// code (no AI), so every right answer is backed by evidence.

class QuizQuestion {
  final String prompt;
  final List<String> options;
  final int correct; // index into options
  final List<String> evidence; // labels like E12 that prove the answer

  const QuizQuestion(this.prompt, this.options, this.correct, this.evidence);
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String _day(DateTime t) => '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';
bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Titles like "3 photos" or "Screenshot" say nothing you could remember.
bool hasMemorableTitle(LifeEvent e) =>
    !RegExp(r'^(\d+ (photos?|screenshots?)|1 photo|Screenshot|Calendar entry)$').hasMatch(e.title);

/// Events a quiz may use: PROVEN, not inferred travel, with a real title.
List<LifeEvent> quizEvents(List<LifeEvent> events) =>
    events.where((e) => e.status == ClaimStatus.proven && !e.isTravel && hasMemorableTitle(e)).toList();

/// Build up to [count] questions. [seed] makes the quiz repeatable in tests.
List<QuizQuestion> makeQuiz(List<LifeEvent> events, {int count = 5, int? seed}) {
  final rnd = Random(seed);
  final pool = quizEvents(events)..shuffle(rnd);
  final titles = {for (final e in pool) e.title}.toList();
  final out = <QuizQuestion>[];

  // Put the right answer among the wrong ones at a random place.
  QuizQuestion ask(String prompt, String right, List<String> wrong, LifeEvent proof, [LifeEvent? proof2]) {
    final options = [right, ...wrong]..shuffle(rnd);
    final labels = [...proof.items.map((i) => i.label), ...?proof2?.items.map((i) => i.label)];
    return QuizQuestion(prompt, options, options.indexOf(right), labels);
  }

  for (final e in pool) {
    if (out.length >= count) break;
    switch (out.length % 3) {
      case 0: // When did it happen?
        final wrong = <String>{};
        for (final h in [-2, -1, 1, 2]..shuffle(rnd)) {
          if (wrong.length == 3) break;
          final t = e.start.add(Duration(hours: h));
          if (_sameDay(t, e.start)) wrong.add(_hm(t));
        }
        if (wrong.length < 2) continue;
        out.add(ask('When did this happen on ${_day(e.start)}: "${e.title}"?', _hm(e.start), wrong.toList(), e));
      case 1: // Which came first?
        final other = pool.where((o) => o != e && o.title != e.title && _sameDay(o.start, e.start) && o.start != e.start);
        if (other.isEmpty) {
          if (titles.length < 2) continue;
          // No second event that day: ask "what happened at this time?" instead.
          final wrong = (titles.where((t) => t != e.title).toList()..shuffle(rnd)).take(3).toList();
          out.add(ask('What happened at ${_hm(e.start)} on ${_day(e.start)}?', e.title, wrong, e));
          continue;
        }
        final o = other.first;
        final first = e.start.isBefore(o.start) ? e : o;
        final second = first == e ? o : e;
        out.add(ask('Which came first on ${_day(e.start)}?', first.title, [second.title], first, second));
      default: // What happened at this time?
        if (titles.length < 2) continue;
        final wrong = (titles.where((t) => t != e.title).toList()..shuffle(rnd)).take(3).toList();
        out.add(ask('What happened at ${_hm(e.start)} on ${_day(e.start)}?', e.title, wrong, e));
    }
  }
  return out;
}
