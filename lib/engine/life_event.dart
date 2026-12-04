import 'dempster_shafer.dart';
import 'evidence.dart';

/// The three labels every event and every AI sentence can get.
enum ClaimStatus { proven, guessed, contradicted }

String statusLabel(ClaimStatus s) => switch (s) {
      ClaimStatus.proven => 'PROVEN',
      ClaimStatus.guessed => 'GUESSED',
      ClaimStatus.contradicted => 'CONTRADICTED',
    };

/// Everything the Why panel needs to explain an event's status.
class WhyData {
  final List<MassInput> masses; // what each source said
  final List<CombinationStep> steps; // how they were combined
  final double belief;
  final double plausibility;
  final List<String> contradictions; // plain-English reasons
  final String? note; // e.g. why a Travel event was inferred
  final List<String> conflictsWith; // keys of events this one contradicts

  const WhyData({
    required this.masses,
    required this.steps,
    required this.belief,
    required this.plausibility,
    this.contradictions = const [],
    this.note,
    this.conflictsWith = const [],
  });

  /// Same numbers with one more contradiction reason (and the other event's key).
  WhyData withContradiction(String reason, String otherKey) => WhyData(
        masses: masses,
        steps: steps,
        belief: belief,
        plausibility: plausibility,
        contradictions: [...contradictions, reason],
        note: note,
        conflictsWith: [...conflictsWith, otherKey],
      );

  Map<String, dynamic> toJson() => {
        'masses': [
          for (final m in masses)
            {'label': m.evidenceLabel, 'source': m.sourceName, 'h': m.mass.happened, 'n': m.mass.notHappened},
        ],
        'steps': [
          for (final s in steps)
            {
              'label': s.evidenceLabel,
              'source': s.sourceName,
              'in': s.inputMass,
              'k': s.conflict,
              'h': s.result.happened,
              'n': s.result.notHappened,
              'u': s.result.unknown,
            },
        ],
        'belief': belief,
        'plausibility': plausibility,
        'contradictions': contradictions,
        'note': note,
        'conflicts': conflictsWith,
      };

  factory WhyData.fromJson(Map<String, dynamic> j) {
    double d(Object? v) => (v as num).toDouble();
    return WhyData(
      masses: [
        for (final m in j['masses'] as List)
          MassInput(m['label'], m['source'], MassFunction(d(m['h']), d(m['n']), 1 - d(m['h']) - d(m['n']))),
      ],
      steps: [
        for (final s in j['steps'] as List)
          CombinationStep(s['label'], s['source'], d(s['in']), d(s['k']), MassFunction(d(s['h']), d(s['n']), d(s['u']))),
      ],
      belief: d(j['belief']),
      plausibility: d(j['plausibility']),
      contradictions: List<String>.from(j['contradictions'] as List),
      note: j['note'] as String?,
      conflictsWith: List<String>.from((j['conflicts'] as List?) ?? const []),
    );
  }
}

/// One reconstructed event on the timeline.
class LifeEvent {
  final String key; // stable id, used to save evaluation marks
  final DateTime start;
  final DateTime end;
  final List<EvidenceItem> items; // supporting evidence (photos, screenshots, calendar)
  final double? lat; // average position of GPS items
  final double? lng;
  final String title;
  final bool isTravel; // inferred gap event, never proven
  ClaimStatus status;
  WhyData why;

  LifeEvent({
    required this.key,
    required this.start,
    required this.end,
    required this.items,
    required this.title,
    required this.status,
    required this.why,
    this.lat,
    this.lng,
    this.isTravel = false,
  });

  bool get hasGps => lat != null && lng != null;
  List<int> get evidenceIds => [for (final e in items) e.id];

  /// True if the user said "this one is right" for this event.
  bool get userConfirmed => items.any((e) => e.source == EvidenceSource.userConfirmed);
}
