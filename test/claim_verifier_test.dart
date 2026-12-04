// Unit tests for the claim verifier. The embedder here is a tiny fake
// (word counting over a fixed vocabulary) so tests need no AI model.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/claim_verifier.dart';
import 'package:lifecache/engine/translation_check.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/life_event.dart';

const _vocab = ['presentation', 'slides', 'coffee', 'beach', 'meeting', 'priya', 'talk'];

Future<List<double>?> fakeEmbed(String text) async {
  final l = text.toLowerCase();
  return [for (final w in _vocab) l.contains(w) ? 1.0 : 0.0];
}

void main() {
  final e1 = EvidenceItem(
    id: 1,
    source: EvidenceSource.screenshot,
    time: DateTime(2026, 12, 3, 10, 30), // a Thursday
    text: 'Slides: Quarterly review by Priya',
    caption: 'presentation slides on a projector',
  );
  final e2 = EvidenceItem(
    id: 2,
    source: EvidenceSource.photo,
    time: DateTime(2026, 12, 3, 13, 0),
    caption: 'coffee cup on a table',
  );
  final evidence = {'E1': e1, 'E2': e2};

  Future<SentenceCheck> check(String s) async => (await verifyAnswer(s, evidence, fakeEmbed)).single;

  group('parsing helpers', () {
    test('splitSentences keeps a trailing tag with its sentence', () {
      expect(splitSentences('A was here [E1]. B was there. [E2]'), ['A was here [E1].', 'B was there. [E2]']);
    });
    test('extractCitations', () {
      expect(extractCitations('x [E1, E2] and [E3] and [E1]'), ['E1', 'E2', 'E3']);
      expect(extractCitations('no tags'), isEmpty);
    });
    test('extractTimes', () {
      expect(extractTimes('at 3 pm and 10:45, 12am'), [15 * 60, 10 * 60 + 45, 0]);
      expect(extractTimes('I took 3 photos'), isEmpty);
    });
    test('extractNames skips the first word and common words', () {
      expect(extractNames('Then I met Rahul on Monday in Bengaluru.'), ['rahul', 'bengaluru']);
    });
  });

  group('verifier verdicts', () {
    test('PROVEN: cites real evidence, time matches, meaning matches', () async {
      final r = await check('Priya gave the presentation at 10:30. [E1]');
      expect(r.status, ClaimStatus.proven);
      expect(r.similarity, greaterThan(0.5));
    });
    test('removed: cites nothing', () async {
      final r = await check('It was a sunny day.');
      expect(r.removed, isTrue);
    });
    test('GUESSED: cites an ID that does not exist', () async {
      final r = await check('You went to the beach [E99].');
      expect(r.status, ClaimStatus.guessed);
      expect(r.reasons.first, contains('E99'));
    });
    test('GUESSED: name not in cited evidence', () async {
      final r = await check('You had coffee with Rahul. [E2]');
      expect(r.status, ClaimStatus.guessed);
      expect(r.reasons.join(), contains('rahul'));
    });
    test('GUESSED: wrong time', () async {
      final r = await check('The presentation started at 9 am. [E1]');
      expect(r.status, ClaimStatus.guessed);
      expect(r.reasons.join(), contains('9:00'));
    });
    test('GUESSED: wrong weekday', () async {
      final r = await check('On Monday the presentation slides were shown. [E1]');
      expect(r.status, ClaimStatus.guessed);
    });
    test('GUESSED: meaning too far from evidence', () async {
      final r = await check('You walked on the beach. [E1]');
      expect(r.status, ClaimStatus.guessed);
      expect(r.similarity, lessThan(0.5));
    });
    test('GUESSED when no embedding model is available', () async {
      final r = (await verifyAnswer('Priya gave the presentation. [E1]', evidence, null)).single;
      expect(r.status, ClaimStatus.guessed);
      expect(r.reasons.join(), contains('not run'));
    });
    test('results survive a JSON round trip', () async {
      final r = await check('Priya gave the presentation at 10:30. [E1]');
      final back = SentenceCheck.fromJson(r.toJson());
      expect(back.status, r.status);
      expect(back.cited, ['E1']);
    });
  });

  group('translation check (answers in Hindi / Kannada)', () {
    const en = 'You gave the talk at 10:30 am in Hall 2 [E4, E7].';
    test('a faithful Hindi translation passes', () {
      expect(translationProblem(en, 'आपने हॉल 2 में सुबह 10:30 बजे भाषण दिया [E4, E7]।'), isNull);
    });
    test('Kannada digits count as the same numbers', () {
      expect(translationProblem(en, 'ನೀವು ಹಾಲ್ ೨ ರಲ್ಲಿ ಬೆಳಿಗ್ಗೆ ೧೦:೩೦ ಕ್ಕೆ ಭಾಷಣ ಮಾಡಿದಿರಿ [E4, E7].'), isNull);
    });
    test('a dropped citation is caught', () {
      expect(translationProblem(en, 'आपने हॉल 2 में सुबह 10:30 बजे भाषण दिया [E4]।'), contains('evidence IDs'));
    });
    test('a changed time is caught', () {
      expect(translationProblem(en, 'आपने हॉल 2 में सुबह 11:30 बजे भाषण दिया [E4, E7]।'), contains('number'));
    });
  });
}
