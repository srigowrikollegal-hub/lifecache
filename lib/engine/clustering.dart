import 'evidence.dart';
import 'geo.dart';

/// Settings for ST-DBSCAN (spatio-temporal clustering).
class ClusterSettings {
  final Duration timeEps; // items closer than this in time can be neighbours
  final double distanceEpsMetres; // ... and closer than this in space
  final double minCaptionSimilarity; // ... and at least this similar in meaning

  const ClusterSettings({
    this.timeEps = const Duration(minutes: 30),
    this.distanceEpsMetres = 200,
    this.minCaptionSimilarity = 0.35,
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
  clusters.sort((a, b) => a.first.time.compareTo(b.first.time));
  return clusters;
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
