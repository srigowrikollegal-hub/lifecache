import 'dart:math';

// Small maths helpers: distance on Earth and vector similarity.

const double _earthRadiusMetres = 6371000;

double _toRadians(double degrees) => degrees * pi / 180;

/// Great-circle distance between two GPS points, in metres (haversine formula).
double haversineMetres(double lat1, double lng1, double lat2, double lng2) {
  final dLat = _toRadians(lat2 - lat1);
  final dLng = _toRadians(lng2 - lng1);
  final a = sin(dLat / 2) * sin(dLat / 2) +
      cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2);
  return 2 * _earthRadiusMetres * asin(sqrt(a));
}

/// Cosine similarity between two vectors: 1 = same direction, 0 = unrelated.
double cosineSimilarity(List<double> a, List<double> b) {
  if (a.length != b.length || a.isEmpty) return 0;
  double dot = 0, normA = 0, normB = 0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  if (normA == 0 || normB == 0) return 0;
  return dot / (sqrt(normA) * sqrt(normB));
}
