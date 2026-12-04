import 'life_event.dart';

/// One user judgement: what the app said, and whether the user agreed it was right.
class Mark {
  final String shownStatus; // 'proven', 'guessed', 'contradicted' or 'removed'
  final bool correct;
  const Mark(this.shownStatus, this.correct);
}

/// A ratio with its sample size, so the UI never shows a % without its n.
class Ratio {
  final int hits;
  final int total;
  const Ratio(this.hits, this.total);
  double? get value => total == 0 ? null : hits / total;
  String get label => total == 0 ? 'no data yet' : '${(hits * 100 / total).round()}% ($hits/$total)';
}

class EvalMetrics {
  final Ratio eventPrecision; // PROVEN events the user marked correct
  final Ratio guessedRight; // GUESSED events that turned out correct
  final Ratio contradictionsRight; // CONTRADICTED events the user agreed were wrong
  final Ratio sentencePrecision; // PROVEN sentences marked correct
  final Ratio catchRate; // wrong sentences the verifier did NOT mark PROVEN

  const EvalMetrics(
      this.eventPrecision, this.guessedRight, this.contradictionsRight, this.sentencePrecision, this.catchRate);
}

Ratio _ratio(Iterable<Mark> marks, bool Function(Mark) hit) => Ratio(marks.where(hit).length, marks.length);

/// Compute all evaluation numbers from the user's marks. Pure maths, no AI.
EvalMetrics computeMetrics({required List<Mark> eventMarks, required List<Mark> sentenceMarks}) {
  final proven = ClaimStatus.proven.name;
  return EvalMetrics(
    _ratio(eventMarks.where((m) => m.shownStatus == proven), (m) => m.correct),
    _ratio(eventMarks.where((m) => m.shownStatus == ClaimStatus.guessed.name), (m) => m.correct),
    _ratio(eventMarks.where((m) => m.shownStatus == ClaimStatus.contradicted.name), (m) => !m.correct),
    _ratio(sentenceMarks.where((m) => m.shownStatus == proven), (m) => m.correct),
    // Of all sentences the user says are wrong, how many did the verifier catch?
    _ratio(sentenceMarks.where((m) => !m.correct), (m) => m.shownStatus != proven),
  );
}
