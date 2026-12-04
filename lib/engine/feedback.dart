import 'evidence.dart';

// Your corrections, turned into numbers the engine can use.

/// Source key of a "this one is right" item. The number is the smallest
/// evidence id of the event you confirmed, so the engine knows where it belongs.
const userConfirmPrefix = 'user_confirm_';
String confirmKeyFor(int anchorEvidenceId) => '$userConfirmPrefix$anchorEvidenceId';

/// Which evidence id a user-confirmed item points at (null for other items).
int? confirmAnchor(EvidenceItem e) {
  if (e.source != EvidenceSource.userConfirmed || !e.sourceKey.startsWith(userConfirmPrefix)) return null;
  return int.tryParse(e.sourceKey.substring(userConfirmPrefix.length));
}

/// How much each "This is wrong" report lowers a source type's mass.
class FeedbackSettings {
  final double stepPerReport;
  final double minMass;
  const FeedbackSettings({this.stepPerReport = 0.05, this.minMass = 0.1});
}

/// Mass for a source type after [reports] "This is wrong" reports on events using it.
double adjustedMass(EvidenceSource s, int reports, [FeedbackSettings f = const FeedbackSettings()]) {
  final base = defaultReliability[s]!;
  if (reports <= 0 || s == EvidenceSource.userConfirmed) return base;
  final m = base - f.stepPerReport * reports;
  return m < f.minMass ? f.minMass : m;
}

/// One line per lowered source type used in an event, for the Why panel.
String? feedbackNote(Iterable<EvidenceSource> sources, Map<EvidenceSource, int> reports,
    [FeedbackSettings f = const FeedbackSettings()]) {
  final lines = <String>[];
  for (final s in sources.toSet()) {
    final n = reports[s] ?? 0;
    if (n <= 0 || s == EvidenceSource.userConfirmed) continue;
    lines.add('Your feedback: ${sourceLabel(s)} mass lowered '
        '${defaultReliability[s]!.toStringAsFixed(2)} → ${adjustedMass(s, n, f).toStringAsFixed(2)} '
        '($n event${n == 1 ? '' : 's'} marked wrong).');
  }
  return lines.isEmpty ? null : lines.join('\n');
}
