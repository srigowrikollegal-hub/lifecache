// Dempster-Shafer evidence combination over two outcomes:
//   H = the event happened, N = it did not happen, U = unknown (either).
// Each source puts some mass on H (or N) and the rest on U ("I don't know").

class MassFunction {
  final double happened; // m({H})
  final double notHappened; // m({N})
  final double unknown; // m({H, N})

  const MassFunction(this.happened, this.notHappened, this.unknown);

  /// A source that supports "happened" with strength [m]; the rest is unknown.
  factory MassFunction.supporting(double m) => MassFunction(m, 0, 1 - m);

  /// Total ignorance: we know nothing yet.
  static const MassFunction vacuous = MassFunction(0, 0, 1);

  /// Belief = mass that definitely supports H.
  double get belief => happened;

  /// Plausibility = mass that does not argue against H.
  double get plausibility => happened + unknown;
}

/// One step of combining, kept for the Why panel.
class CombinationStep {
  final String evidenceLabel; // e.g. "E12"
  final String sourceName; // e.g. "Photo with GPS"
  final double inputMass; // mass this source put on H
  final double conflict; // K: how much the two sides disagreed
  final MassFunction result; // combined masses after this step

  const CombinationStep(this.evidenceLabel, this.sourceName, this.inputMass, this.conflict, this.result);
}

/// Dempster's rule of combination for two mass functions.
/// Returns the combined masses and the conflict K.
(MassFunction, double) combine(MassFunction a, MassFunction b) {
  // Conflict: one says H while the other says N.
  final k = a.happened * b.notHappened + a.notHappened * b.happened;
  if (k >= 1) {
    // Total conflict: Dempster's rule is undefined. Fall back to "unknown".
    return (MassFunction.vacuous, k);
  }
  final h = a.happened * b.happened + a.happened * b.unknown + a.unknown * b.happened;
  final n = a.notHappened * b.notHappened + a.notHappened * b.unknown + a.unknown * b.notHappened;
  final u = a.unknown * b.unknown;
  final norm = 1 - k; // spread away the conflicting mass
  return (MassFunction(h / norm, n / norm, u / norm), k);
}

/// Input to [combineAll]: one source's label, name and mass.
class MassInput {
  final String evidenceLabel;
  final String sourceName;
  final MassFunction mass;
  const MassInput(this.evidenceLabel, this.sourceName, this.mass);
}

/// Combine many sources one by one, recording each step.
(MassFunction, List<CombinationStep>) combineAll(List<MassInput> inputs) {
  var current = MassFunction.vacuous;
  final steps = <CombinationStep>[];
  for (final input in inputs) {
    final (next, k) = combine(current, input.mass);
    current = next;
    steps.add(CombinationStep(input.evidenceLabel, input.sourceName, input.mass.happened, k, current));
  }
  return (current, steps);
}
