import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/fact_engine.dart';
import 'package:lifecache/engine/photo_reading.dart';

void main() {
  test('headline is the biggest line with real words, never the status bar', () {
    final lines = [
      (text: '10:45 5G 87%', height: 30.0, confidence: null),
      (text: 'Boarding pass', height: 60.0, confidence: null),
      (text: 'Gate closes 20 minutes before departure', height: 24.0, confidence: null),
    ];
    expect(pickHeadline(lines), 'Boarding pass');
    expect(orderText(lines), 'Boarding pass 10:45 5G 87% Gate closes 20 minutes before departure');
  });

  test('no line with two words gives no headline', () {
    expect(pickHeadline([(text: '12:30', height: 50.0, confidence: null), (text: 'OK', height: 40.0, confidence: null)]), '');
  });

  test('vague and unsure labels are dropped, best 3 kept', () {
    final raw = [
      (label: 'Font', confidence: 0.95),
      (label: 'Food', confidence: 0.9),
      (label: 'Table', confidence: 0.8),
      (label: 'Cup', confidence: 0.75),
      (label: 'Plant', confidence: 0.72),
      (label: 'Dog', confidence: 0.5),
    ];
    expect(cleanLabels(raw), ['Food', 'Table', 'Cup']);
  });

  test('vision AI describes one photo per event, newest event first', () {
    final t = DateTime(2026, 12, 5);
    final events = buildEvents([
      for (var i = 0; i < 5; i++) EvidenceItem(id: i + 1, source: EvidenceSource.photo, time: t.add(Duration(minutes: i))),
      for (var i = 0; i < 3; i++)
        EvidenceItem(id: i + 10, source: EvidenceSource.photo, time: t.add(Duration(hours: 5, minutes: i))),
      EvidenceItem(id: 20, source: EvidenceSource.photo, time: t.add(const Duration(hours: 9)), caption: 'Already described'),
    ]);
    expect(pickCaptionTargets(events), [11, 3]); // middle photo of each, newest first, skips described
    expect(pickCaptionTargets(events, max: 1), [11]);
  });

  test('titles stop at garbled OCR words', () {
    expect(cleanWords('Rebuilding Your Past B0c?dest of the day'), ['Rebuilding', 'Your', 'Past']);
    expect(cleanWords('#@! x9z Boarding pass, Gate 12'), ['Boarding', 'pass', 'Gate', '12']);
    expect(cleanWords('12:30 4G'), isEmpty);
  });

  test('lines the reader is unsure of never become the headline', () {
    final lines = [
      (text: 'Enabl ifiew attributjnspection', height: 80.0, confidence: 0.41),
      (text: 'Developer options', height: 50.0, confidence: 0.97),
    ];
    expect(pickHeadline(lines), 'Developer options');
  });
}
