// dHash ("difference hash", N. Krawetz): a 64-bit fingerprint of how a picture LOOKS.
// Near-identical shots have hashes that differ in only a few bits.
// Pure Dart, unit tested.

/// [gray] is a 9 x 8 grayscale image, row by row (72 values, 0-255).
/// Each bit says "is this pixel brighter than the one to its right?".
int dHash(List<int> gray) {
  assert(gray.length == 72);
  var hash = 0;
  for (var row = 0; row < 8; row++) {
    for (var col = 0; col < 8; col++) {
      final left = gray[row * 9 + col], right = gray[row * 9 + col + 1];
      hash = (hash << 1) | (left > right ? 1 : 0);
    }
  }
  return hash;
}

/// Number of bits that differ between two hashes (0 = same look, 64 = opposite).
int hammingDistance(int a, int b) {
  var x = a ^ b, count = 0;
  while (x != 0) {
    x &= x - 1; // clear the lowest set bit
    count++;
  }
  return count;
}
