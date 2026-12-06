// Pure rules for turning raw ML Kit output into useful names.
// No Flutter imports, so they are unit tested in test/photo_reading_test.dart.

import 'evidence.dart';
import 'life_event.dart';

/// One line of text found in a picture: its height in pixels (bigger = larger font)
/// and how sure the reader is (0-1, null if unknown).
typedef TextLine = ({String text, double height, double? confidence});

/// The headline of a screenshot or slide: the line in the largest font that has
/// at least 2 real words. Status bars ("10:45 5G 87%") are small and have no
/// words, so they are never picked. Lines the reader is less than 85% sure of
/// are skipped, so garbled text never becomes a name. Returns '' if nothing qualifies.
String pickHeadline(List<TextLine> lines) {
  bool hasWords(String s) => RegExp(r'[A-Za-z]{2,}').allMatches(s).length >= 2;
  final good = lines.where((l) => hasWords(l.text) && (l.confidence ?? 1) >= 0.85).toList()..sort((a, b) => b.height.compareTo(a.height));
  return good.isEmpty ? '' : good.first.text.trim();
}

/// Text to save for a picture: the headline first, then everything else in
/// reading order (without repeating the headline). Cut to [max] characters.
String orderText(List<TextLine> lines, {int max = 2000}) {
  final head = pickHeadline(lines);
  final rest = lines.map((l) => l.text.trim()).where((t) => t.isNotEmpty && t != head);
  final text = [if (head.isNotEmpty) head, ...rest].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length > max ? text.substring(0, max) : text;
}

/// ML Kit labels that describe shapes or styles, not what the photo is about.
/// They were the main source of wrong-looking names.
const vagueLabels = {
  'font', 'pattern', 'rectangle', 'circle', 'darkness', 'event', 'fun', 'leisure', 'product', 'brand',
  'logo', 'material', 'number', 'paper', 'poster', 'room', 'screenshot', 'text', 'design', 'symbol',
};

/// Keep only confident, specific labels, most confident first, at most 3.
List<String> cleanLabels(List<({String label, double confidence})> raw, {double minConfidence = 0.7}) {
  final ok = raw
      .where((l) => l.confidence >= minConfidence && !vagueLabels.contains(l.label.toLowerCase()))
      .toList()
    ..sort((a, b) => b.confidence.compareTo(a.confidence));
  return ok.take(3).map((l) => l.label).toList();
}

/// Which photos the slow vision AI should describe: one per event, newest
/// events first, so every recent card gets a real name (instead of 40 shots of
/// one moment). The middle photo of each event is the most typical one.
List<int> pickCaptionTargets(List<LifeEvent> events, {int max = 40}) {
  final targets = <int>[];
  for (final e in events.reversed) {
    if (targets.length >= max) break;
    if (e.isTravel) continue;
    final photos = e.items
        .where((i) => i.source != EvidenceSource.calendar && i.source != EvidenceSource.userConfirmed)
        .toList();
    if (photos.isEmpty || photos.any((i) => i.caption.isNotEmpty)) continue; // nothing to do
    targets.add(photos[photos.length ~/ 2].id);
  }
  return targets;
}
