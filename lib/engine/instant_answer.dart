import 'date_parser.dart';
import 'life_event.dart';

/// One line of the fact engine's own answer: no AI involved, so it is instant
/// and its status is exactly the event's status from Dempster-Shafer.
class EngineLine {
  final String text; // e.g. "09:10-10:05 Breakfast: PROVEN, belief 82%"
  final ClaimStatus status;
  final List<String> cited; // evidence IDs, e.g. ["E3", "E5"]
  final String? reason; // contradiction reason or travel note
  const EngineLine(this.text, this.status, this.cited, [this.reason]);
}

String _two(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

Set<String> _words(String s) =>
    s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 2).toSet();

// Question words that say nothing about the topic.
const _stopWords = {
  'what', 'when', 'where', 'who', 'did', 'does', 'the', 'and', 'happened', 'happen', 'was', 'were',
  'have', 'had', 'how', 'my', 'today', 'yesterday', 'this', 'that', 'with', 'for', 'about', 'day', 'tell',
};

/// Answer [question] from the timeline alone. If it names a date, list that
/// date's events; otherwise list the events whose title or evidence shares a
/// word with the question. At most [max] lines, in time order.
List<EngineLine> engineAnswer(String question, List<LifeEvent> events, DateWindow? window, {int max = 6}) {
  List<LifeEvent> picked;
  if (window != null) {
    picked = events.where((e) => e.start.isBefore(window.end) && !e.end.isBefore(window.start)).toList();
  } else {
    final q = _words(question).difference(_stopWords);
    int overlap(LifeEvent e) =>
        _words('${e.title} ${e.items.map((i) => i.searchableText).join(' ')}').intersection(q).length;
    picked = events.where((e) => !e.isTravel && overlap(e) > 0).toList()
      ..sort((a, b) => overlap(b).compareTo(overlap(a)));
  }
  // Too many? Keep the best-supported events, then put them back in time order.
  if (picked.length > max) {
    picked.sort((a, b) => b.why.belief.compareTo(a.why.belief));
    picked = picked.take(max).toList();
  }
  picked.sort((a, b) => a.start.compareTo(b.start));

  return [
    for (final e in picked)
      EngineLine(
        '${_hm(e.start)}-${_hm(e.end)} ${e.title}: ${statusLabel(e.status)}, '
        'belief ${(e.why.belief * 100).round()}%',
        e.status,
        [for (final i in e.items.take(3)) i.label],
        e.why.contradictions.isNotEmpty ? e.why.contradictions.first : e.why.note,
      ),
  ];
}
