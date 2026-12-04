// Unit tests for the pure-Dart fact engine. All data here is made up for tests only.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/burst.dart';
import 'package:lifecache/engine/clustering.dart';
import 'package:lifecache/engine/contradictions.dart';
import 'package:lifecache/engine/date_parser.dart';
import 'package:lifecache/engine/dempster_shafer.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/fact_engine.dart';
import 'package:lifecache/engine/geo.dart';
import 'package:lifecache/engine/life_event.dart';

// Two test locations about 1.1 km apart, and one ~30 km away.
const double latA = 12.9716, lngA = 77.5946;
const double latB = 12.9816, lngB = 77.5946;
const double latFar = 13.2500, lngFar = 77.5946;

EvidenceItem photo(int id, DateTime t, {double? lat, double? lng, List<double>? emb, String caption = ''}) =>
    EvidenceItem(
      id: id,
      source: lat == null ? EvidenceSource.photo : EvidenceSource.gpsPhoto,
      time: t,
      lat: lat,
      lng: lng,
      embedding: emb,
      caption: caption,
    );

DateTime at(int h, int m) => DateTime(2026, 12, 3, h, m);

void main() {
  group('geo', () {
    test('haversine: 0.01 degree of latitude is about 1.11 km', () {
      expect(haversineMetres(latA, lngA, latB, lngB), closeTo(1112, 5));
    });
    test('cosine similarity', () {
      expect(cosineSimilarity([1, 0], [1, 0]), closeTo(1, 1e-9));
      expect(cosineSimilarity([1, 0], [0, 1]), closeTo(0, 1e-9));
      expect(cosineSimilarity([], []), 0);
    });
  });

  group('clustering (ST-DBSCAN)', () {
    test('items close in time and space form one cluster', () {
      final c = clusterEvidence([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 20), lat: latA, lng: lngA),
        photo(3, at(10, 45), lat: latA, lng: lngA), // chained via item 2
      ], const ClusterSettings());
      expect(c.length, 1);
      expect(c.first.map((e) => e.id), [1, 2, 3]);
    });
    test('a time gap over 30 min splits clusters', () {
      final c = clusterEvidence([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 31), lat: latA, lng: lngA),
      ], const ClusterSettings());
      expect(c.length, 2);
    });
    test('distance over 200 m splits clusters', () {
      final c = clusterEvidence([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 5), lat: latB, lng: lngB),
      ], const ClusterSettings());
      expect(c.length, 2);
    });
    test('item without GPS joins by time only', () {
      final c = clusterEvidence([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 5)),
      ], const ClusterSettings());
      expect(c.length, 1);
    });
    test('unrelated captions (low embedding similarity) split clusters', () {
      final c = clusterEvidence([
        photo(1, at(10, 0), lat: latA, lng: lngA, emb: [1, 0]),
        photo(2, at(10, 5), lat: latA, lng: lngA, emb: [0, 1]),
      ], const ClusterSettings());
      expect(c.length, 2);
    });
    test('overlap: instant inside range counts, outside does not', () {
      expect(overlapOf(at(10, 30), at(10, 30), at(10, 0), at(11, 0)) > Duration.zero, isTrue);
      expect(overlapOf(at(12, 0), at(12, 0), at(10, 0), at(11, 0)), Duration.zero);
    });
  });

  group('Dempster-Shafer', () {
    test('single source: belief = mass, plausibility = 1', () {
      final (m, steps) = combineAll([MassInput('E1', 'x', MassFunction.supporting(0.8))]);
      expect(m.belief, closeTo(0.8, 1e-9));
      expect(m.plausibility, closeTo(1, 1e-9));
      expect(steps.length, 1);
    });
    test('two supporting sources: 1 - (1-a)(1-b)', () {
      final (m, _) = combineAll([
        MassInput('E1', 'x', MassFunction.supporting(0.6)),
        MassInput('E2', 'y', MassFunction.supporting(0.3)),
      ]);
      expect(m.belief, closeTo(1 - 0.4 * 0.7, 1e-9)); // 0.72
    });
    test('conflict is measured and normalised away', () {
      final (m, k) = combine(const MassFunction(0.6, 0, 0.4), const MassFunction(0, 0.5, 0.5));
      expect(k, closeTo(0.3, 1e-9));
      expect(m.happened, closeTo(0.3 / 0.7, 1e-9));
      expect(m.notHappened, closeTo(0.2 / 0.7, 1e-9));
      expect(m.unknown, closeTo(0.2 / 0.7, 1e-9));
      expect(m.happened + m.notHappened + m.unknown, closeTo(1, 1e-9));
      expect(m.plausibility, closeTo(1 - 0.2 / 0.7, 1e-9));
    });
    test('total conflict falls back to unknown', () {
      final (m, k) = combine(const MassFunction(1, 0, 0), const MassFunction(0, 1, 0));
      expect(k, 1);
      expect(m.unknown, 1);
    });
  });

  group('fact engine', () {
    test('GPS photo alone is PROVEN (0.8 >= 0.7)', () {
      final ev = buildEvents([photo(1, at(10, 0), lat: latA, lng: lngA)]);
      expect(ev.single.status, ClaimStatus.proven);
      expect(ev.single.why.belief, closeTo(0.8, 1e-9));
    });
    test('photo without GPS alone is GUESSED (0.6)', () {
      expect(buildEvents([photo(1, at(10, 0))]).single.status, ClaimStatus.guessed);
    });
    test('calendar alone is GUESSED (0.3) and titled from the calendar', () {
      final cal = EvidenceItem(
          id: 5, source: EvidenceSource.calendar, time: at(14, 0), endTime: at(15, 0), caption: 'Team review');
      final e = buildEvents([cal]).single;
      expect(e.status, ClaimStatus.guessed);
      expect(e.title, 'Team review');
      expect(e.why.belief, closeTo(0.3, 1e-9));
    });
    test('calendar attaches by overlap and lifts belief to PROVEN', () {
      final cal = EvidenceItem(
          id: 9, source: EvidenceSource.calendar, time: at(9, 30), endTime: at(10, 30), caption: 'Presentation');
      final e = buildEvents([photo(1, at(10, 0)), cal]).single;
      expect(e.items.length, 2);
      expect(e.title, 'Presentation');
      expect(e.why.belief, closeTo(0.72, 1e-9));
      expect(e.status, ClaimStatus.proven);
      expect(e.why.steps.length, 2);
    });
    test('speed contradiction: 30 km in 10 min', () {
      final ev = buildEvents([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 10), lat: latFar, lng: lngFar),
      ]);
      expect(ev.where((e) => e.status == ClaimStatus.contradicted).length, 2);
      expect(ev.first.why.contradictions.single, contains('km/h'));
    });
    test('normal trip is not a contradiction: 1.1 km in 40 min', () {
      final ev = buildEvents([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 40), lat: latB, lng: lngB),
      ]);
      expect(ev.any((e) => e.status == ClaimStatus.contradicted), isFalse);
    });
    test('overlap contradiction: an event 30 km away happens inside another event', () {
      // Photos 1, 2, 4 form one event at A from 10:00 to 10:50; photo 3 is at 10:20 far away.
      final ev = buildEvents([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 25), lat: latA, lng: lngA),
        photo(4, at(10, 50), lat: latA, lng: lngA),
        photo(3, at(10, 20), lat: latFar, lng: lngFar),
      ]);
      final contradicted = ev.where((e) => e.status == ClaimStatus.contradicted).toList();
      expect(contradicted, isNotEmpty);
      expect(contradicted.expand((e) => e.why.contradictions).any((r) => r.contains('overlap')), isTrue);
    });
    test('travel gap: 2 h between places 1.1 km apart inserts GUESSED Travel', () {
      final ev = buildEvents([
        photo(1, at(9, 0), lat: latA, lng: lngA),
        photo(2, at(11, 0), lat: latB, lng: lngB),
      ]);
      expect(ev.length, 3);
      final travel = ev[1];
      expect(travel.isTravel, isTrue);
      expect(travel.status, ClaimStatus.guessed);
      expect(travel.start, at(9, 0));
      expect(travel.end, at(11, 0));
    });
    test('no travel for short gap or same place', () {
      expect(buildEvents([photo(1, at(9, 0), lat: latA, lng: lngA), photo(2, at(9, 40), lat: latB, lng: lngB)])
          .any((e) => e.isTravel), isFalse);
      expect(buildEvents([photo(1, at(9, 0), lat: latA, lng: lngA), photo(2, at(12, 0), lat: latA, lng: lngA)])
          .any((e) => e.isTravel), isFalse);
    });
    test('Why data survives a JSON round trip', () {
      final e = buildEvents([photo(1, at(10, 0), lat: latA, lng: lngA), photo(2, at(10, 5), lat: latA, lng: lngA)])
          .single;
      final back = WhyData.fromJson(e.why.toJson());
      expect(back.belief, closeTo(e.why.belief, 1e-9));
      expect(back.steps.length, 2);
      expect(back.masses.first.evidenceLabel, 'E1');
    });
  });

  group('burst de-duplication', () {
    DateTime sec(int s) => DateTime(2026, 12, 3, 10, 0, s);

    test('five shots in 10 seconds at one spot count once', () {
      final items = [for (var i = 1; i <= 5; i++) photo(i, sec(i * 2), lat: latA, lng: lngA)];
      expect(findBurstDuplicates(items), {2: 1, 3: 1, 4: 1, 5: 1});
      final ev = buildEvents(items).single;
      expect(ev.why.masses.length, 1); // only E1 adds mass
      expect(ev.why.belief, closeTo(0.8, 1e-9)); // not 1 - 0.2^5
      expect(ev.status, ClaimStatus.proven);
      expect(ev.why.note, contains('E2, E3, E4, E5 counted once with E1'));
      expect(ev.items.length, 5); // duplicates still shown as evidence
    });

    test('photos more than 60 s apart are independent', () {
      final items = [photo(1, at(10, 0)), photo(2, at(10, 2))];
      expect(findBurstDuplicates(items), isEmpty);
      expect(buildEvents(items).single.why.masses.length, 2);
    });

    test('same second but different meaning is not a burst', () {
      final items = [photo(1, sec(0), emb: [1, 0]), photo(2, sec(5), emb: [0, 1])];
      expect(findBurstDuplicates(items), isEmpty);
    });

    test('same second but 100 m apart is not a burst', () {
      final items = [photo(1, sec(0), lat: latA, lng: lngA), photo(2, sec(5), lat: latA + 0.001, lng: lngA)];
      expect(findBurstDuplicates(items), isEmpty);
    });

    test('different source types are never merged', () {
      final shot = EvidenceItem(id: 2, source: EvidenceSource.screenshot, time: sec(3));
      expect(findBurstDuplicates([photo(1, sec(0)), shot]), isEmpty);
    });
  });

  group('contradiction settings', () {
    test('small GPS jumps are ignored', () {
      final ev = buildEvents([
        photo(1, at(10, 0), lat: latA, lng: lngA),
        photo(2, at(10, 0), lat: latA + 0.003, lng: lngA), // ~330 m, same minute
      ], const EngineSettings(contradiction: ContradictionSettings()));
      expect(ev.any((e) => e.status == ClaimStatus.contradicted), isFalse);
    });
  });

  group('date parser', () {
    final now = DateTime(2026, 12, 4, 15, 0); // a Friday
    test('yesterday', () => expect(parseDateWindow('What happened yesterday?', now)!.start, DateTime(2026, 12, 3)));
    test('today', () => expect(parseDateWindow('what did I do today', now)!.start, DateTime(2026, 12, 4)));
    test('weekday means the last one', () {
      expect(parseDateWindow('my talk on Monday', now)!.start, DateTime(2026, 11, 30));
      expect(parseDateWindow('last Friday', now)!.start, DateTime(2026, 11, 27));
    });
    test('day and month', () {
      expect(parseDateWindow('the 3rd of December', now)!.start, DateTime(2026, 12, 3));
      expect(parseDateWindow('at 10 on dec 2', now)!.start, DateTime(2026, 12, 2));
      expect(parseDateWindow('on 2/12', now)!.start, DateTime(2026, 12, 2));
    });
    test('future date without year means last year', () {
      expect(parseDateWindow('25 December', now)!.start, DateTime(2025, 12, 25));
    });
    test('no date', () => expect(parseDateWindow('what happened at my presentation', now), isNull));
    test('window is one whole day', () {
      final w = parseDateWindow('yesterday', now)!;
      expect(w.contains(DateTime(2026, 12, 3, 23, 59)), isTrue);
      expect(w.contains(DateTime(2026, 12, 4)), isFalse);
    });
  });
}
