import 'burst.dart';
import 'clustering.dart';
import 'contradictions.dart';
import 'dempster_shafer.dart';
import 'evidence.dart';
import 'feedback.dart';
import 'gaps.dart';
import 'life_event.dart';
import 'plan_match.dart';
import 'scenes.dart';

/// All engine thresholds in one place.
class EngineSettings {
  final ClusterSettings cluster;
  final ContradictionSettings contradiction;
  final GapSettings gaps;
  final BurstSettings burst;
  final FeedbackSettings feedback;
  final Map<EvidenceSource, int> wrongReports; // "This is wrong" count per source type
  final double provenBelief; // belief at or above this = PROVEN

  const EngineSettings({
    this.cluster = const ClusterSettings(),
    this.contradiction = const ContradictionSettings(),
    this.gaps = const GapSettings(),
    this.burst = const BurstSettings(),
    this.feedback = const FeedbackSettings(),
    this.wrongReports = const {},
    this.provenBelief = 0.7,
  });
}

/// The fact engine: "AI writes, maths checks". Turns raw evidence into events
/// with a status that is decided by deterministic rules, never by the AI.
List<LifeEvent> buildEvents(List<EvidenceItem> evidence, [EngineSettings s = const EngineSettings()]) {
  // "This one is right" items are attached to the event they confirm (step 2b).
  final confirms = evidence.where((e) => e.source == EvidenceSource.userConfirmed).toList();
  // Screenshots of LifeCache itself show the app, not your day: never evidence.
  evidence = evidence.where((e) => e.source != EvidenceSource.userConfirmed && !isSelfScreenshot(e)).toList();

  // 1. Group photos/screenshots into clusters (ST-DBSCAN).
  final groups = clusterEvidence(evidence, s.cluster).map((c) => List<EvidenceItem>.of(c)).toList();

  // 2. A calendar entry takes only the photos that overlap its time AND whose
  // content mentions it. Time alone proves nothing about the plan.
  final calendar = evidence.where((e) => e.source == EvidenceSource.calendar).toList()
    ..sort((a, b) => a.time.compareTo(b.time));
  final planGroups = <List<EvidenceItem>>[]; // plan + its matching photos (or just the plan)
  final notes = <int, String>{}; // evidence id -> why something was not linked
  for (final cal in calendar) {
    List<EvidenceItem>? from;
    var matched = <EvidenceItem>[];
    final words = <String>{};
    var unmatched = 0; // photos in the plan's time that don't mention it
    final overlapping = <List<EvidenceItem>>[];
    for (final g in groups) {
      if (g.isEmpty || overlapOf(cal.time, cal.end, g.first.time, g.last.time) == Duration.zero) continue;
      overlapping.add(g);
      final hits = g.where((e) => _supportsPlan(cal, e)).toList();
      unmatched += g.length - hits.length;
      if (hits.length > matched.length) {
        matched = hits;
        from = g;
      }
    }
    if (from == null) {
      planGroups.add([cal]);
      if (unmatched > 0) {
        notes[cal.id] = 'Planned only: $unmatched photo(s) or screenshot(s) were taken in this time, '
            'but nothing in them mentions "${cal.caption}", so they are not counted.';
        for (final g in overlapping) {
          notes[g.first.id] = 'Taken during "${cal.caption}", but nothing in these mentions it, '
              'so they are not proof of that plan.';
        }
      }
    } else {
      for (final e in matched) {
        final w = planWordsIn(cal, e);
        words.addAll(w.isNotEmpty ? w : ['a ${sceneOfPlan(cal.caption)!.name.toLowerCase()} scene']);
        from.remove(e);
      }
      planGroups.add([...matched, cal]);
      notes[cal.id] = 'Linked to the plan because ${matched.map((e) => e.label).join(', ')} '
          'mention: ${words.join(', ')}.';
    }
  }
  groups.removeWhere((g) => g.isEmpty);

  // 2b. Attach each user confirmation to the group holding its anchor evidence.
  // If that evidence was forgotten, the confirmation has nothing to confirm and is ignored.
  final allGroups = [...groups, ...planGroups];
  for (final c in confirms) {
    final anchor = confirmAnchor(c);
    for (final g in allGroups) {
      if (g.any((e) => e.id == anchor)) {
        g.add(c);
        break;
      }
    }
  }

  // 3. Make an event from each group and score it.
  final events = [
    for (final g in allGroups) _makeEvent(g, s, [for (final e in g) if (notes[e.id] != null) notes[e.id]!]),
  ];

  // 4. Contradictions: impossible speed or overlapping events far apart.
  final byKey = {for (final e in events) e.key: e};
  // If you confirmed exactly one side, that side wins and only the other is CONTRADICTED.
  for (final c in findContradictions(events, s.contradiction)) {
    final a = byKey[c.eventKeyA]!, b = byKey[c.eventKeyB]!;
    if (a.userConfirmed != b.userConfirmed) {
      final winner = a.userConfirmed ? a : b;
      final loser = a.userConfirmed ? b : a;
      loser.status = ClaimStatus.contradicted;
      loser.why = loser.why.withContradiction('${c.reason} You said the other event is right.', winner.key);
      winner.why = winner.why.withContradiction('Resolved: ${c.reason} You confirmed this event.', loser.key);
    } else {
      a.status = ClaimStatus.contradicted;
      b.status = ClaimStatus.contradicted;
      a.why = a.why.withContradiction(c.reason, b.key);
      b.why = b.why.withContradiction(c.reason, a.key);
    }
  }

  // 5. Gaps: insert guessed Travel events.
  events.addAll(inferTravel(events, s.gaps));
  // Sort by start time; at the same time a real event comes before Travel.
  events.sort((a, b) {
    final byTime = a.start.compareTo(b.start);
    if (byTime != 0) return byTime;
    return (a.isTravel ? 1 : 0) - (b.isTravel ? 1 : 0);
  });
  return events;
}

/// Does photo [e] support plan [cal]? Yes if it mentions a word of the plan's
/// title, or shows the same kind of scene (a food photo during "Lunch").
bool _supportsPlan(EvidenceItem cal, EvidenceItem e) {
  if (planWordsIn(cal, e).isNotEmpty) return true;
  final planScene = sceneOfPlan(cal.caption);
  return planScene != null && sceneOf([e])?.scene.id == planScene.id;
}

LifeEvent _makeEvent(List<EvidenceItem> items, EngineSettings s, List<String> linkNotes) {
  items.sort((a, b) => a.time.compareTo(b.time));
  // "Real" = photos and screenshots. User confirmations don't set time or title.
  final real = items
      .where((e) => e.source != EvidenceSource.calendar && e.source != EvidenceSource.userConfirmed)
      .toList();
  final cal = items.where((e) => e.source == EvidenceSource.calendar).toList();

  // Time span: from real evidence if we have any, else from the calendar plan.
  final span = real.isNotEmpty ? real : cal;
  final start = span.first.time;
  final end = span.map((e) => e.end).reduce((a, b) => a.isAfter(b) ? a : b);

  // Position: average of items that have GPS.
  final gps = items.where((e) => e.hasGps).toList();
  final lat = gps.isEmpty ? null : gps.map((e) => e.lat!).reduce((a, b) => a + b) / gps.length;
  final lng = gps.isEmpty ? null : gps.map((e) => e.lng!).reduce((a, b) => a + b) / gps.length;

  // Burst de-duplication: near-identical shots of one moment count once.
  final dupes = findBurstDuplicates(items, s.burst);

  // Dempster-Shafer: every (non-duplicate) item adds its mass to "happened".
  // Source types you marked wrong before get a lower mass.
  double massOf(EvidenceItem e) {
    final n = s.wrongReports[e.source] ?? 0;
    return n > 0 ? adjustedMass(e.source, n, s.feedback) : e.reliability;
  }

  final inputs = [
    for (final e in items)
      if (!dupes.containsKey(e.id)) MassInput(e.label, sourceLabel(e.source), MassFunction.supporting(massOf(e))),
  ];
  final (result, steps) = combineAll(inputs);
  final status = result.belief >= s.provenBelief ? ClaimStatus.proven : ClaimStatus.guessed;

  // Key from the smallest non-user id, so confirming does not change the key.
  final keyItems = items.where((e) => e.source != EvidenceSource.userConfirmed);
  final minId = keyItems.map((e) => e.id).reduce((a, b) => a < b ? a : b);
  final notes = [...linkNotes, _burstNote(dupes), feedbackNote(items.map((e) => e.source), s.wrongReports, s.feedback)]
      .whereType<String>()
      .toList();
  return LifeEvent(
    key: 'ev_$minId',
    start: start,
    end: end,
    items: items,
    lat: lat,
    lng: lng,
    title: _titleFor(real, cal),
    status: status,
    why: WhyData(
      masses: inputs,
      steps: steps,
      belief: result.belief,
      plausibility: result.plausibility,
      note: notes.isEmpty ? null : notes.join('\n'),
    ),
  );
}

/// "Burst: E5, E6 counted once with E4 (same moment)." or null if no bursts.
String? _burstNote(Map<int, int> dupes) {
  if (dupes.isEmpty) return null;
  final byKeeper = <int, List<int>>{};
  dupes.forEach((dup, keeper) => byKeeper.putIfAbsent(keeper, () => []).add(dup));
  final parts = [
    for (final k in byKeeper.keys.toList()..sort())
      '${(byKeeper[k]!..sort()).map((d) => 'E$d').join(', ')} counted once with E$k',
  ];
  return 'Burst: ${parts.join('; ')} (near-identical shots of the same moment add no extra belief).';
}

/// Pick a short title: calendar name, scene, AI caption, screenshot app, text read in a photo, then labels.
String _titleFor(List<EvidenceItem> real, List<EvidenceItem> cal) {
  if (cal.isNotEmpty && cal.first.caption.isNotEmpty) return cal.first.caption;
  if (real.isEmpty) return 'Calendar entry';
  // What the photos show: "Lunch", "Evening workout"... (fast keyword rules).
  final scene = sceneOf(real);
  if (scene != null) return sceneTitle(scene.scene, real.first.time);
  for (final e in real) {
    if (e.caption.isNotEmpty) return e.caption;
  }
  // Screenshots: name them after the app they were taken in (exact, from the file name).
  final apps = {for (final e in real) if (e.app.isNotEmpty) e.app}.toList();
  if (apps.isNotEmpty && real.every((e) => e.source == EvidenceSource.screenshot)) {
    return apps.length == 1 ? '${apps.first} screenshot${real.length > 1 ? 's' : ''}' : 'Screenshots: ${apps.take(2).join(', ')}';
  }
  // No caption yet: use the first words of text read from a screenshot or slide.
  for (final e in real) {
    final words = cleanWords(e.text);
    if (words.length >= 2) return '"${words.join(' ')}"';
  }
  // No text either: name it by the two things seen in the most photos.
  final counts = <String, int>{};
  for (final e in real) {
    for (final l in e.labels.toSet()) {
      counts[l] = (counts[l] ?? 0) + 1;
    }
  }
  if (counts.isNotEmpty) {
    final names = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return 'Photos of ${names.take(2).join(', ').toLowerCase()}';
  }
  if (real.every((e) => e.source == EvidenceSource.screenshot)) {
    return real.length == 1 ? 'Screenshot' : '${real.length} screenshots';
  }
  return real.length == 1 ? '1 photo' : '${real.length} photos';
}

/// The first clean words of OCR text (at most 6), stopping at the first garbled
/// one like "B0c?dest", so a title never shows OCR noise.
/// A clean word is letters only, a plain number, or a short capital code, ignoring edge punctuation.
List<String> cleanWords(String text) {
  final words = <String>[];
  for (final raw in text.split(' ')) {
    final w = raw.replaceAll(RegExp(r"^[^A-Za-z0-9]+|[^A-Za-z0-9]+$"), ''); // trim quotes, commas...
    if (w.isEmpty) continue;
    final ok = RegExp(r"^[A-Za-z][A-Za-z'-]*$").hasMatch(w) || // a word
        RegExp(r'^[0-9]+([:.][0-9]+)?$').hasMatch(w) || // a number or time
        RegExp(r'^[A-Z0-9]{2,6}$').hasMatch(w); // a code like 6E or A55
    if (!ok) {
      if (words.length >= 2) break; // keep the clean phrase we have
      words.clear(); // noise before any phrase: start again after it
      continue;
    }
    words.add(w);
    if (words.length == 6) break;
  }
  return words.any((w) => RegExp('[A-Za-z]{2}').hasMatch(w)) ? words : [];
}
