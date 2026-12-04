import 'geo.dart';
import 'life_event.dart';

/// Thresholds for the two contradiction checks.
class ContradictionSettings {
  final double maxSpeedKmh; // faster than this between events = impossible trip
  final double minDistanceMetres; // ignore smaller jumps (normal GPS error)
  final double overlapDistanceMetres; // overlapping events further apart than this = impossible

  const ContradictionSettings({
    this.maxSpeedKmh = 120,
    this.minDistanceMetres = 1000,
    this.overlapDistanceMetres = 1000,
  });
}

/// A contradiction found between two events, with a reason a person can read.
class Contradiction {
  final String eventKeyA;
  final String eventKeyB;
  final String reason;
  const Contradiction(this.eventKeyA, this.eventKeyB, this.reason);
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Check every pair of events with GPS for:
/// 1. Overlap: both happening at the same time at places more than 1 km apart.
/// 2. Speed: getting from one to the next would need more than 120 km/h.
List<Contradiction> findContradictions(List<LifeEvent> events, ContradictionSettings s) {
  final located = events.where((e) => e.hasGps && !e.isTravel).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final found = <Contradiction>[];

  for (var i = 0; i < located.length; i++) {
    for (var j = i + 1; j < located.length; j++) {
      final a = located[i], b = located[j];
      final metres = haversineMetres(a.lat!, a.lng!, b.lat!, b.lng!);
      final km = metres / 1000;
      final overlaps = !b.start.isAfter(a.end) && !a.start.isAfter(b.end);

      if (overlaps) {
        if (metres > s.overlapDistanceMetres) {
          found.add(Contradiction(a.key, b.key,
              '"${a.title}" (${_hhmm(a.start)}) and "${b.title}" (${_hhmm(b.start)}) overlap in time '
              'but are ${km.toStringAsFixed(1)} km apart.'));
        }
        continue;
      }
      // Only check speed between neighbours in time (i and i+1).
      if (j != i + 1) continue;
      if (metres < s.minDistanceMetres) continue;
      final hours = b.start.difference(a.end).inSeconds / 3600;
      if (hours <= 0) continue;
      final speed = km / hours;
      if (speed > s.maxSpeedKmh) {
        found.add(Contradiction(a.key, b.key,
            'From "${a.title}" (ends ${_hhmm(a.end)}) to "${b.title}" (starts ${_hhmm(b.start)}): '
            '${km.toStringAsFixed(1)} km in ${(hours * 60).round()} min needs ${speed.round()} km/h '
            '(limit ${s.maxSpeedKmh.round()}).'));
      }
    }
  }
  return found;
}
