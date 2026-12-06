import 'dart:math' as math;

import 'evidence.dart';
import 'geo.dart';

/// Settings for ST-DBSCAN (spatio-temporal clustering).
class ClusterSettings {
  final Duration timeEps; // items closer than this in time can be neighbours
  final double distanceEpsMetres; // ... and closer than this in space
  final double minCaptionSimilarity; // ... and at least this similar in meaning
  final bool adaptiveSplit; // also split at unusually long pauses (PhotoTOC)
  final Duration minSplitGap; // a pause must be at least this long to split

  const ClusterSettings({
    this.timeEps = const Duration(minutes: 30),
    this.distanceEpsMetres = 200,
    this.minCaptionSimilarity = 0.35,
    this.adaptiveSplit = true,
    this.minSplitGap = const Duration(minutes: 15),
  });
}

/// Are two items close enough to belong to the same event?
/// - Time gap must be within timeEps.
/// - If BOTH have GPS, they must be within distanceEps. If one has no GPS we
///   cannot judge space, so time decides.
/// - If BOTH have embeddings, their meaning must be similar enough; this splits
///   unrelated things that happen at the same time and place.
bool areNeighbours(EvidenceItem a, EvidenceItem b, ClusterSettings s) {
  final gap = a.time.difference(b.time).abs();
  if (gap > s.timeEps) return false;

  if (a.hasGps && b.hasGps) {
    final metres = haversineMetres(a.lat!, a.lng!, b.lat!, b.lng!);
    if (metres > s.distanceEpsMetres) return false;
  }

  if (a.embedding != null && b.embedding != null) {
    if (cosineSimilarity(a.embedding!, b.embedding!) < s.minCaptionSimilarity) return false;
  }
  return true;
}

/// ST-DBSCAN with minPts = 1: every item belongs to some cluster (a single photo
/// is still an event). A cluster is everything reachable through neighbour links.
/// Calendar items are NOT clustered here; they attach later by time overlap.
List<List<EvidenceItem>> clusterEvidence(List<EvidenceItem> items, ClusterSettings s) {
  // Sort by time so clusters and output are in a stable order.
  final points = items.where((e) => e.source != EvidenceSource.calendar).toList()
    ..sort((a, b) => a.time.compareTo(b.time));

  final visited = List<bool>.filled(points.length, false);
  final clusters = <List<EvidenceItem>>[];

  for (var start = 0; start < points.length; start++) {
    if (visited[start]) continue;
    // Breadth-first search: grow the cluster from this point.
    final cluster = <EvidenceItem>[];
    final queue = <int>[start];
    visited[start] = true;
    while (queue.isNotEmpty) {
      final i = queue.removeLast();
      cluster.add(points[i]);
      for (var j = 0; j < points.length; j++) {
        if (!visited[j] && areNeighbours(points[i], points[j], s)) {
          visited[j] = true;
          queue.add(j);
        }
      }
    }
    cluster.sort((a, b) => a.time.compareTo(b.time));
    clusters.add(cluster);
  }

  // Adaptive split: cut a cluster where the pause is much longer than the
  // usual rhythm of photos around it.
  if (s.adaptiveSplit && points.length > 2) {
    final cuts = adaptiveBoundaries([for (final p in points) p.time], minGap: s.minSplitGap)
        .map((i) => points[i].id)
        .toSet(); // ids of photos that START a new event
    final split = <List<EvidenceItem>>[];
    for (final c in clusters) {
      var part = <EvidenceItem>[];
      for (final e in c) {
        if (part.isNotEmpty && cuts.contains(e.id) && !_samePlace(part.last, e, s)) {
          split.add(part);
          part = [];
        }
        part.add(e);
      }
      split.add(part);
    }
    clusters
      ..clear()
      ..addAll(split);
  }
  clusters.sort((a, b) => a.first.time.compareTo(b.first.time));
  return clusters;
}

/// Both have GPS and are within the distance limit: you stayed put, so a pause
/// alone (e.g. the Q&A 20 minutes after a talk) is not a new event.
bool _samePlace(EvidenceItem a, EvidenceItem b, ClusterSettings s) =>
    a.hasGps && b.hasGps && haversineMetres(a.lat!, a.lng!, b.lat!, b.lng!) <= s.distanceEpsMetres;

/// PhotoTOC adaptive event boundaries (Platt, Czerwinski & Field, Microsoft Research, 2002).
/// [times] must be sorted. Gap g_N (between photo N-1 and N) is a boundary when
///   log(g_N) >= K + average of log(g) over the gaps from N-d to N+d.
/// Logs are used because gaps range from seconds to days. Only gaps of at
/// least [minGap] count, so a short coffee break never splits an event.
/// Returns the indexes N of photos that start a new event.
Set<int> adaptiveBoundaries(List<DateTime> times,
    {int d = 10, double k = 2.833, Duration minGap = const Duration(minutes: 15)}) { // k = log(17)
  final logGaps = [
    for (var i = 1; i < times.length; i++) math.log(times[i].difference(times[i - 1]).inSeconds.abs() + 1.0),
  ];
  final cuts = <int>{};
  for (var n = 0; n < logGaps.length; n++) {
    final from = math.max(0, n - d), to = math.min(logGaps.length - 1, n + d);
    var sum = 0.0;
    for (var i = from; i <= to; i++) {
      sum += logGaps[i];
    }
    final average = sum / (to - from + 1);
    final gapSeconds = times[n + 1].difference(times[n]).inSeconds.abs();
    if (gapSeconds >= minGap.inSeconds && logGaps[n] >= k + average) cuts.add(n + 1);
  }
  return cuts;
}

/// How long two time ranges overlap. Zero if they don't overlap.
/// A photo (instant) inside a calendar range counts as a tiny positive overlap.
Duration overlapOf(DateTime aStart, DateTime aEnd, DateTime bStart, DateTime bEnd) {
  final start = aStart.isAfter(bStart) ? aStart : bStart;
  final end = aEnd.isBefore(bEnd) ? aEnd : bEnd;
  if (end.isBefore(start)) return Duration.zero;
  // +1 ms so an instant touching a range still counts as overlapping.
  return end.difference(start) + const Duration(milliseconds: 1);
}
