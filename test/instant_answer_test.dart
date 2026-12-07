import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/date_parser.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/instant_answer.dart';
import 'package:lifecache/engine/life_event.dart';

// Small hand-made events (not real data) to test the fact engine's instant answer.
LifeEvent _event(String title, DateTime start, int minutes, ClaimStatus status, double belief,
    {List<EvidenceItem> items = const [], String? contradiction}) {
  return LifeEvent(
    key: title,
    start: start,
    end: start.add(Duration(minutes: minutes)),
    items: items,
    title: title,
    status: status,
    why: WhyData(
        masses: const [],
        steps: const [],
        belief: belief,
        plausibility: 1,
        contradictions: [if (contradiction != null) contradiction]),
  );
}

void main() {
  final now = DateTime(2026, 12, 7, 20);
  final lunchPhoto = EvidenceItem(id: 3, source: EvidenceSource.photo, time: DateTime(2026, 12, 7, 13), text: 'Paneer thali');
  final events = [
    _event('Lunch', DateTime(2026, 12, 7, 13), 40, ClaimStatus.proven, 0.82, items: [lunchPhoto]),
    _event('Team meeting', DateTime(2026, 12, 7, 9, 30), 60, ClaimStatus.guessed, 0.3),
    _event('Gym', DateTime(2026, 12, 6, 18), 60, ClaimStatus.contradicted, 0.5, contradiction: 'Too fast: 300 km/h'),
  ];

  test('a date question lists that day\'s events in time order with status and IDs', () {
    final lines = engineAnswer('What did I do today?', events, parseDateWindow('What did I do today?', now));
    expect(lines.map((l) => l.text), [
      '09:30-10:30 Team meeting: GUESSED, belief 30%',
      '13:00-13:40 Lunch: PROVEN, belief 82%',
    ]);
    expect(lines.last.cited, ['E3']);
    expect(lines.last.status, ClaimStatus.proven);
  });

  test('a contradicted event carries its reason', () {
    final lines = engineAnswer('yesterday', events, parseDateWindow('yesterday', now));
    expect(lines.single.status, ClaimStatus.contradicted);
    expect(lines.single.reason, 'Too fast: 300 km/h');
  });

  test('without a date, events are found by shared words in title or evidence', () {
    expect(engineAnswer('When did I eat paneer?', events, null).single.text, startsWith('13:00-13:40 Lunch'));
    expect(engineAnswer('What happened at the meeting?', events, null).single.text, contains('Team meeting'));
    expect(engineAnswer('What did I do?', events, null), isEmpty); // only question words
  });

  test('at most max lines, keeping the best-supported events', () {
    final lines = engineAnswer('today', events, parseDateWindow('today', now), max: 1);
    expect(lines.single.text, contains('Lunch'));
  });
}
