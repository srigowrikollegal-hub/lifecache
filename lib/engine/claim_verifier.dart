import 'evidence.dart';
import 'geo.dart';
import 'life_event.dart';

/// Turns text into a meaning vector. Supplied by the AI layer; null if no model.
typedef Embedder = Future<List<double>?> Function(String text);

class VerifierSettings {
  final double minSimilarity; // sentence must be at least this close in meaning to its evidence
  final Duration timeTolerance; // "10:30" matches evidence within this window

  const VerifierSettings({this.minSimilarity = 0.5, this.timeTolerance = const Duration(minutes: 20)});
}

/// The verifier's verdict on one sentence of an AI answer.
class SentenceCheck {
  final String sentence; // as the AI wrote it, with [E12] tags
  final String claim; // the sentence without the tags
  final List<String> cited; // e.g. ["E12", "E14"]
  final ClaimStatus? status; // null means removed (cites nothing)
  final double? similarity; // best meaning match with cited evidence
  final List<String> reasons; // plain-English reasons for the verdict

  const SentenceCheck({
    required this.sentence,
    required this.claim,
    required this.cited,
    required this.status,
    required this.similarity,
    required this.reasons,
  });

  bool get removed => status == null;

  Map<String, dynamic> toJson() => {
        'sentence': sentence,
        'claim': claim,
        'cited': cited,
        'status': status?.name,
        'similarity': similarity,
        'reasons': reasons,
      };

  factory SentenceCheck.fromJson(Map<String, dynamic> j) => SentenceCheck(
        sentence: j['sentence'],
        claim: j['claim'],
        cited: List<String>.from(j['cited']),
        status: j['status'] == null ? null : ClaimStatus.values.byName(j['status']),
        similarity: (j['similarity'] as num?)?.toDouble(),
        reasons: List<String>.from(j['reasons']),
      );
}

final _citationTag = RegExp(r'\[\s*E\d+(?:\s*[,;]\s*E?\d+)*\s*\]');
final _citationId = RegExp(r'E?(\d+)');

/// Split an answer into sentences. A citation tag written after the full stop
/// ("... at 10:30. [E4]") is kept with the sentence before it.
List<String> splitSentences(String text) {
  final rough = text.trim().split(RegExp(r'(?<=[.!?])\s+|\n+'));
  final out = <String>[];
  for (final piece in rough) {
    final p = piece.trim();
    if (p.isEmpty) continue;
    final onlyTags = p.replaceAll(_citationTag, '').replaceAll(RegExp(r'[\s.]'), '').isEmpty;
    if (onlyTags && out.isNotEmpty) {
      out[out.length - 1] = '${out.last} $p';
    } else {
      out.add(p);
    }
  }
  return out;
}

/// All evidence labels cited in a sentence, e.g. "[E3, E7]" -> ["E3", "E7"].
List<String> extractCitations(String sentence) {
  final ids = <String>[];
  for (final tag in _citationTag.allMatches(sentence)) {
    for (final m in _citationId.allMatches(tag.group(0)!)) {
      final label = 'E${m.group(1)}';
      if (!ids.contains(label)) ids.add(label);
    }
  }
  return ids;
}

/// Times of day mentioned in a sentence, as minutes after midnight.
/// Understands "10:30", "10.30", "3 pm", "3:15pm".
List<int> extractTimes(String sentence) {
  final times = <int>[];
  final re = RegExp(r'\b(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?(?![\d])', caseSensitive: false);
  for (final m in re.allMatches(sentence)) {
    final hasMinutes = m.group(2) != null;
    final ampm = m.group(3)?.toLowerCase().replaceAll('.', '');
    if (!hasMinutes && ampm == null) continue; // a plain number is not a time
    var h = int.parse(m.group(1)!);
    final min = hasMinutes ? int.parse(m.group(2)!) : 0;
    if (h > 23 || min > 59) continue;
    if (ampm == 'pm' && h < 12) h += 12;
    if (ampm == 'am' && h == 12) h = 0;
    times.add(h * 60 + min);
  }
  return times;
}

const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

// Capitalised words that are not names, so we don't demand them in evidence.
const _notNames = {
  'i', 'the', 'a', 'an', 'am', 'pm', 'today', 'yesterday', 'tomorrow', 'morning', 'evening',
  'january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september',
  'october', 'november', 'december', 'proven', 'guessed', 'ai', 'gps', 'ok',
  // Words from our own evidence format, not names:
  'photo', 'photos', 'screenshot', 'calendar', 'evidence', 'objects', 'text', 'title', 'planned',
  ..._weekdays,
};

/// Capitalised words that look like names or places (the first word of a
/// sentence is skipped because it is capitalised anyway).
List<String> extractNames(String claim) {
  final words = claim.split(RegExp(r'\s+'));
  final names = <String>[];
  for (var i = 1; i < words.length; i++) {
    final w = words[i].replaceAll(RegExp(r"^[^A-Za-z]+|[^A-Za-z']+$"), '');
    if (w.length < 2 || !RegExp(r'^[A-Z][a-zA-Z\x27-]*$').hasMatch(w)) continue;
    final core = w.toLowerCase().replaceAll(RegExp(r"'s$"), '');
    if (_notNames.contains(core)) continue;
    names.add(core);
  }
  return names;
}

/// Does any cited item happen at (about) this time of day?
bool _timeMatches(int minutes, List<EvidenceItem> items, Duration tol) {
  for (final e in items) {
    final start = e.time.hour * 60 + e.time.minute;
    final end = e.end.hour * 60 + e.end.minute;
    final lo = start - tol.inMinutes, hi = (end < start ? start : end) + tol.inMinutes;
    if (minutes >= lo && minutes <= hi) return true;
    final hh = (minutes ~/ 60).toString(), mm = (minutes % 60).toString().padLeft(2, '0');
    if (e.text.contains('$hh:$mm')) return true; // time written inside a screenshot
  }
  return false;
}

/// "AI writes, maths checks": check every sentence of an AI answer against the
/// evidence it cites. Only sentences that pass every check are PROVEN.
Future<List<SentenceCheck>> verifyAnswer(
  String answer,
  Map<String, EvidenceItem> evidenceByLabel,
  Embedder? embed, [
  VerifierSettings s = const VerifierSettings(),
]) async {
  final results = <SentenceCheck>[];
  for (final sentence in splitSentences(answer)) {
    final cited = extractCitations(sentence);
    final claim = sentence
        .replaceAll(_citationTag, '')
        .replaceAllMapped(RegExp(r'\s+([.,!?])'), (m) => m.group(1)!) // "beach ." -> "beach."
        .trim();
    final reasons = <String>[];

    // Rule 1: a sentence that cites nothing is removed.
    if (cited.isEmpty) {
      results.add(SentenceCheck(
          sentence: sentence, claim: claim, cited: cited, status: null, similarity: null, reasons: ['Cites no evidence, so it was removed.']));
      continue;
    }

    // Rule 2: every cited ID must exist.
    final missing = cited.where((c) => !evidenceByLabel.containsKey(c)).toList();
    if (missing.isNotEmpty) reasons.add('Cites ${missing.join(', ')}, which does not exist.');
    final items = [for (final c in cited) if (evidenceByLabel[c] != null) evidenceByLabel[c]!];

    // Rule 3: times, weekdays and names must appear in the cited evidence.
    for (final t in extractTimes(claim)) {
      if (!_timeMatches(t, items, s.timeTolerance)) {
        reasons.add('Time ${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')} is not in the cited evidence.');
      }
    }
    final lower = claim.toLowerCase();
    for (var d = 0; d < 7; d++) {
      if (lower.contains(_weekdays[d]) && !items.any((e) => e.time.weekday == d + 1)) {
        reasons.add('Cited evidence is not from a ${_weekdays[d]}.');
      }
    }
    final evidenceText = items.map((e) => e.searchableText.toLowerCase()).join(' ');
    for (final name in extractNames(claim)) {
      if (!evidenceText.contains(name)) reasons.add('"$name" does not appear in the cited evidence.');
    }

    // Rule 4: the sentence must mean something close to its evidence.
    double? best;
    if (embed == null || items.isEmpty) {
      reasons.add('Meaning check not run (no embedding model).');
    } else {
      final claimVec = await embed(claim);
      for (final e in items) {
        final evVec = e.embedding ?? await embed(e.searchableText);
        if (claimVec == null || evVec == null) continue;
        final sim = cosineSimilarity(claimVec, evVec);
        if (best == null || sim > best) best = sim;
      }
      if (best == null) {
        reasons.add('Meaning check failed (embedding unavailable).');
      } else if (best < s.minSimilarity) {
        reasons.add('Meaning similarity ${best.toStringAsFixed(2)} is below ${s.minSimilarity}.');
      }
    }

    final proven = reasons.isEmpty;
    if (proven) reasons.add('All checks passed (similarity ${best!.toStringAsFixed(2)}).');
    results.add(SentenceCheck(
      sentence: sentence,
      claim: claim,
      cited: cited,
      status: proven ? ClaimStatus.proven : ClaimStatus.guessed,
      similarity: best,
      reasons: reasons,
    ));
  }
  return results;
}
