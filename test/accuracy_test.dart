import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/burst.dart';
import 'package:lifecache/engine/clustering.dart';
import 'package:lifecache/engine/dhash.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/fact_engine.dart';
import 'package:lifecache/engine/media_origin.dart';
import 'package:lifecache/engine/metrics.dart';

void main() {
  final t0 = DateTime(2026, 12, 5, 9);
  DateTime at(int minutes, [int seconds = 0]) => t0.add(Duration(minutes: minutes, seconds: seconds));

  group('received pictures', () {
    test('chat apps and downloads are received, camera and screenshots are not', () {
      expect(isReceivedMedia('Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/'), isTrue);
      expect(isReceivedMedia('Download/'), isTrue);
      expect(isReceivedMedia('Pictures/Telegram/'), isTrue);
      expect(isReceivedMedia('DCIM/Camera/'), isFalse);
      expect(isReceivedMedia('DCIM/Screenshots/'), isFalse);
    });
  });

  group('screenshot app names', () {
    test('read from Samsung file names', () {
      expect(appFromScreenshotName('Screenshot_20261204-170215_Settings.jpg'), 'Settings');
      expect(appFromScreenshotName('Screenshot_20261204_170215_Google Play Store.png'), 'Google Play Store');
      expect(appFromScreenshotName('Screenshot_20261204-170215.png'), '');
      expect(appFromScreenshotName('IMG_20261204_170215.jpg'), '');
    });
    test('screenshots are titled by app, and Swiggy means a meal', () {
      final s1 = EvidenceItem(id: 1, source: EvidenceSource.screenshot, time: at(0), app: 'Settings');
      expect(buildEvents([s1]).single.title, 'Settings screenshot');
      final s2 = EvidenceItem(id: 2, source: EvidenceSource.screenshot, time: at(0), app: 'Swiggy', text: 'Order delivered');
      expect(buildEvents([s2]).single.title, isIn(['Breakfast', 'Lunch', 'Snack break', 'Dinner']));
    });
  });

  group('dHash', () {
    final ramp = [for (var r = 0; r < 8; r++) for (var c = 0; c < 9; c++) 200 - c * 20]; // brighter on the left
    test('every pixel brighter than its right neighbour gives all 64 bits set', () {
      expect(dHash(ramp), -1); // all ones in a 64-bit int
    });
    test('hamming distance counts differing bits', () {
      expect(hammingDistance(0, 0), 0);
      expect(hammingDistance(0, 7), 3);
      expect(hammingDistance(-1, 0), 64);
    });
    test('a slightly brighter copy has the same hash', () {
      expect(hammingDistance(dHash(ramp), dHash([for (final v in ramp) v + 10])), 0);
    });
  });

  group('burst uses how photos look', () {
    test('same moment but different looking photos both count', () {
      final a = EvidenceItem(id: 1, source: EvidenceSource.photo, time: at(0), dhash: 0);
      final b = EvidenceItem(id: 2, source: EvidenceSource.photo, time: at(0, 20), dhash: 0xFFFF); // 16 bits apart
      final c = EvidenceItem(id: 3, source: EvidenceSource.photo, time: at(0, 30), dhash: 3); // 2 bits from a
      expect(findBurstDuplicates([a, b, c]), {3: 1});
    });
  });

  group('PhotoTOC adaptive boundaries', () {
    test('a 20 min pause after quick shots splits; the same pause among slow shots does not', () {
      final quick = [at(0), at(0, 30), at(1), at(1, 30), at(21), at(21, 30), at(22)];
      expect(adaptiveBoundaries(quick), {4});
      final slow = [at(0), at(12), at(24), at(44), at(56)];
      expect(adaptiveBoundaries(slow), isEmpty);
    });
    test('clustering splits at the pause unless GPS shows you stayed in one place', () {
      // Quick shots every 30 s, a 20 min pause, then more quick shots.
      final secs = [0, 30, 60, 90, 120, 1320, 1350, 1380];
      final noGps = [
        for (final x in secs) EvidenceItem(id: x + 1, source: EvidenceSource.photo, time: at(0, x)),
      ];
      expect(clusterEvidence(noGps, const ClusterSettings()).length, 2);
      final samePlace = [
        for (final x in secs)
          EvidenceItem(id: x + 1, source: EvidenceSource.gpsPhoto, time: at(0, x), lat: 12.97, lng: 77.59),
      ];
      expect(clusterEvidence(samePlace, const ClusterSettings()).length, 1);
    });
  });

  group('calibration', () {
    test('perfect beliefs score 0, confident mistakes score high', () {
      final perfect = computeCalibration([(1.0, true), (0.0, false)]);
      expect(perfect.brier, 0);
      expect(perfect.ece, 0);
      final bad = computeCalibration([(0.9, false), (0.9, false)]);
      expect(bad.brier, closeTo(0.81, 1e-9));
      expect(bad.ece, closeTo(0.9, 1e-9));
    });
    test('no marks gives no numbers', () {
      expect(computeCalibration([]).brier, isNull);
    });
  });
}
