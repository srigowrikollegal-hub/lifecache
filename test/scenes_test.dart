import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/evidence.dart';
import 'package:lifecache/engine/fact_engine.dart';
import 'package:lifecache/engine/life_event.dart';
import 'package:lifecache/engine/scenes.dart';

void main() {
  DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 5, h, m);
  EvidenceItem pic(int id, DateTime t, {List<String> labels = const [], String text = '', EvidenceSource? source}) =>
      EvidenceItem(id: id, source: source ?? EvidenceSource.photo, time: t, labels: labels, text: text);

  test('food at 13:10 is named Lunch, at 20:00 Dinner', () {
    expect(buildEvents([pic(1, at(13, 10), labels: ['Food', 'Tableware'])]).single.title, 'Lunch');
    expect(buildEvents([pic(1, at(20), labels: ['Food'])]).single.title, 'Dinner');
  });

  test('screenshot words name a scene, one stray word does not', () {
    final ticket = pic(1, at(9), text: 'Boarding pass PNR X1Y2 Gate 4', source: EvidenceSource.screenshot);
    expect(sceneOf([ticket])!.scene.id, 'travel');
    final stray = pic(2, at(9), text: 'see you in class tomorrow', source: EvidenceSource.screenshot);
    expect(sceneOf([stray]), isNull);
  });

  test('a calendar title maps to a scene', () {
    expect(sceneOfPlan('Team lunch')!.id, 'meal');
    expect(sceneOfPlan('Zumba class')!.id, 'exercise'); // specific beats general
    expect(sceneOfPlan('Physics class')!.id, 'work');
    expect(sceneOfPlan('Gym')!.id, 'exercise');
    expect(sceneOfPlan('Call Ravi'), isNull);
  });

  test('a food photo during a Lunch plan proves it, without sharing a word', () {
    final plan = EvidenceItem(
        id: 9, source: EvidenceSource.calendar, time: at(13), endTime: at(14), caption: 'Lunch with team');
    final food = EvidenceItem(
        id: 1, source: EvidenceSource.gpsPhoto, time: at(13, 20), lat: 12.9, lng: 77.6, labels: ['Food']);
    final e = buildEvents([plan, food]);
    final lunch = e.firstWhere((x) => x.title == 'Lunch with team');
    expect(lunch.items.map((i) => i.id), unorderedEquals([1, 9]));
    expect(lunch.status, ClaimStatus.proven);
    expect(lunch.why.note, contains('a meal scene'));
  });

  test('screenshots of LifeCache itself are ignored', () {
    final self = pic(1, at(10), text: 'LifeCache PROVEN 80% GUESSED', source: EvidenceSource.screenshot);
    expect(isSelfScreenshot(self), isTrue);
    expect(buildEvents([self]), isEmpty);
  });
}
