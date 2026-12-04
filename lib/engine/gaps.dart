import 'geo.dart';
import 'life_event.dart';

/// Settings for inferring Travel events in gaps.
class GapSettings {
  final Duration minGap; // gaps longer than this may hide a trip
  final double differentPlaceMetres; // places further apart than this are "different"

  const GapSettings({this.minGap = const Duration(minutes: 45), this.differentPlaceMetres = 200});
}

String _duration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? '$h h $m min' : '$m min';
}

/// Look at events next to each other in time. If there is a long gap and the
/// two places are different, insert a "Travel" event. It is always GUESSED,
/// because no evidence shows the trip itself.
List<LifeEvent> inferTravel(List<LifeEvent> events, GapSettings s) {
  final sorted = events.where((e) => !e.isTravel).toList()..sort((a, b) => a.start.compareTo(b.start));
  final travel = <LifeEvent>[];

  for (var i = 0; i + 1 < sorted.length; i++) {
    final a = sorted[i], b = sorted[i + 1];
    if (!a.hasGps || !b.hasGps) continue; // can't tell if places differ
    final gap = b.start.difference(a.end);
    if (gap <= s.minGap) continue;
    final metres = haversineMetres(a.lat!, a.lng!, b.lat!, b.lng!);
    if (metres <= s.differentPlaceMetres) continue;

    travel.add(LifeEvent(
      key: 'travel_${a.key}_${b.key}',
      start: a.end,
      end: b.start,
      items: const [],
      title: 'Travel',
      isTravel: true,
      status: ClaimStatus.guessed,
      why: WhyData(
        masses: const [],
        steps: const [],
        belief: 0,
        plausibility: 1,
        note: 'No evidence for ${_duration(gap)} between "${a.title}" and "${b.title}", '
            'which are ${(metres / 1000).toStringAsFixed(1)} km apart. A trip is the likely '
            'explanation, so it is shown, but always as GUESSED.',
      ),
    ));
  }
  return travel;
}
