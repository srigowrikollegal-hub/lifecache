// Unit tests for the memory practice quiz. All data here is made up for tests only.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/daily_summary.dart';
import 'package:lifecache/export/caregiver_pdf.dart';
import 'package:lifecache/engine/dempster_shafer.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/life_event.dart';
import 'package:lifecache/engine/quiz.dart';

LifeEvent ev(int id, int hour, String title, ClaimStatus status, {bool travel = false}) {
  final t = DateTime(2026, 12, 3, hour);
  return LifeEvent(
    key: 'ev_$id',
    start: t,
    end: t,
    items: [EvidenceItem(id: id, source: EvidenceSource.gpsPhoto, time: t, lat: 12.97, lng: 77.59)],
    title: title,
    status: status,
    isTravel: travel,
    why: const WhyData(masses: <MassInput>[], steps: <CombinationStep>[], belief: 0.8, plausibility: 1),
  );
}

void main() {
  final events = [
    ev(1, 9, 'Breakfast at home', ClaimStatus.proven),
    ev(2, 11, 'Project presentation', ClaimStatus.proven),
    ev(3, 13, 'Lunch with team', ClaimStatus.proven),
    ev(4, 15, 'Gym session', ClaimStatus.guessed),
    ev(5, 16, 'Coffee shop', ClaimStatus.contradicted),
    ev(6, 17, 'Travel', ClaimStatus.guessed, travel: true),
    ev(7, 18, '3 photos', ClaimStatus.proven),
  ];

  test('only PROVEN, non-travel events with a real title are used', () {
    expect(quizEvents(events).map((e) => e.key), ['ev_1', 'ev_2', 'ev_3']);
  });

  test('every right answer comes from a proven event', () {
    final provenTitles = {'Breakfast at home', 'Project presentation', 'Lunch with team'};
    for (var seed = 0; seed < 20; seed++) {
      final quiz = makeQuiz(events, count: 3, seed: seed);
      expect(quiz, isNotEmpty);
      for (final q in quiz) {
        final right = q.options[q.correct];
        expect(q.options.toSet().length, q.options.length); // no duplicate options
        expect(q.evidence, isNotEmpty);
        if (!right.contains(':')) expect(provenTitles, contains(right));
        expect(q.options, isNot(contains('Gym session'))); // guessed events never appear
      }
    }
  });

  test('"when" question has the real start time as the answer', () {
    final q = makeQuiz([events[1]], count: 1, seed: 1).single;
    expect(q.options[q.correct], '11:00');
  });

  test('no proven events means no quiz', () {
    expect(makeQuiz(events.where((e) => e.status != ClaimStatus.proven).toList()), isEmpty);
  });

  test('nightly summary counts the day, without travel', () {
    expect(dailySummaryText(events, DateTime(2026, 12, 3)), 'Today: 4 proven, 1 guessed, 1 contradicted');
    expect(dailySummaryText(events, DateTime(2026, 12, 4)), 'Today: 0 proven, 0 guessed, 0 contradicted');
  });

  test('summary is scheduled for 9 pm only if 9 pm is still ahead', () {
    expect(tonightAt(DateTime(2026, 12, 3, 18)), DateTime(2026, 12, 3, 21));
    expect(tonightAt(DateTime(2026, 12, 3, 21, 5)), isNull);
  });

  test('caregiver PDF has only the PROVEN events of the day and is a real PDF', () async {
    final rows = caregiverEvents(events, DateTime(2026, 12, 3));
    expect(rows.map((e) => e.key), ['ev_1', 'ev_2', 'ev_3', 'ev_7']);
    final bytes = await buildCaregiverPdf(events, DateTime(2026, 12, 3), now: DateTime(2026, 12, 3, 22));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('non-Latin text becomes ? in the PDF instead of empty boxes', () {
    expect(pdfSafe('Café ಸಭೆ'), 'Café ???'); // 3 Kannada code points
  });
}
