import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/metrics.dart';
import 'package:lifecache/ui/effects/sunset_sky.dart';

void main() {
  test('metrics from marks', () {
    final m = computeMetrics(
      eventMarks: const [
        Mark('proven', true),
        Mark('proven', true),
        Mark('proven', false),
        Mark('guessed', true),
        Mark('contradicted', false),
      ],
      sentenceMarks: const [
        Mark('proven', true),
        Mark('proven', false), // wrong but marked PROVEN: missed
        Mark('guessed', false), // wrong and caught
        Mark('removed', false), // wrong and caught
      ],
    );
    expect(m.eventPrecision.value, closeTo(2 / 3, 1e-9));
    expect(m.guessedRight.label, '100% (1/1)');
    expect(m.contradictionsRight.value, 1);
    expect(m.sentencePrecision.value, 0.5);
    expect(m.catchRate.value, closeTo(2 / 3, 1e-9));
  });

  test('no marks gives no numbers', () {
    final m = computeMetrics(eventMarks: const [], sentenceMarks: const []);
    expect(m.eventPrecision.value, isNull);
    expect(m.catchRate.label, 'no data yet');
  });

  test('sky colours: noon is lighter than midnight, and keyframes are exact', () {
    final (noonTop, _) = skyColors(12);
    final (nightTop, _) = skyColors(0);
    expect(noonTop.computeLuminance(), greaterThan(nightTop.computeLuminance()));
    expect(skyColors(24), skyColors(0));
  });
}
