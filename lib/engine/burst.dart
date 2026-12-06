import 'dhash.dart';
import 'evidence.dart';
import 'geo.dart';

/// When are two photos "the same moment" (a burst), not independent evidence?
class BurstSettings {
  final Duration window; // taken within this time of the burst's first photo
  final double maxMetres; // and this close (if both have GPS)
  final double minSimilarity; // and this similar in meaning (if both have embeddings)
  final int maxHashBits; // and look alike: dHash differs in at most this many of 64 bits

  const BurstSettings({
    this.window = const Duration(seconds: 60),
    this.maxMetres = 50,
    this.minSimilarity = 0.9,
    this.maxHashBits = 10, // common starting point for 64-bit dHash
  });
}

/// Finds near-identical items. Returns duplicateId -> keeperId (the first photo
/// of its burst). Only the keeper adds mass in Dempster-Shafer, because ten
/// shots of the same moment are one piece of evidence, not ten.
/// Calendar and user-confirmed items are never treated as bursts.
Map<int, int> findBurstDuplicates(List<EvidenceItem> items, [BurstSettings s = const BurstSettings()]) {
  final sorted = items
      .where((e) => e.source != EvidenceSource.calendar && e.source != EvidenceSource.userConfirmed)
      .toList()
    ..sort((a, b) => a.time.compareTo(b.time));
  final keepers = <EvidenceItem>[];
  final duplicates = <int, int>{};

  for (final e in sorted) {
    EvidenceItem? match;
    for (final k in keepers) {
      if (k.source != e.source) continue;
      if (e.time.difference(k.time).abs() > s.window) continue;
      if (k.hasGps && e.hasGps && haversineMetres(k.lat!, k.lng!, e.lat!, e.lng!) > s.maxMetres) continue;
      if (k.dhash != null && e.dhash != null) {
        // Best test: do the two pictures actually look the same?
        if (hammingDistance(k.dhash!, e.dhash!) > s.maxHashBits) continue;
      } else if (k.embedding != null && e.embedding != null &&
          cosineSimilarity(k.embedding!, e.embedding!) < s.minSimilarity) {
        continue;
      }
      match = k;
      break;
    }
    if (match == null) {
      keepers.add(e);
    } else {
      duplicates[e.id] = match.id;
    }
  }
  return duplicates;
}
