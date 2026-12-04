import 'package:flutter/material.dart';

import '../app_state.dart';
import '../engine/claim_verifier.dart';
import '../engine/life_event.dart';
import 'format.dart';

/// Explains, step by step, how the engine decided an event's status.
class WhyPanel extends StatelessWidget {
  const WhyPanel({super.key, required this.event});
  final LifeEvent event;

  @override
  Widget build(BuildContext context) {
    final why = event.why;
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Why ${statusLabel(event.status)}?', style: t.titleMedium),
        const SizedBox(height: 8),

        // Final numbers with a belief / plausibility bar.
        _BeliefBar(belief: why.belief, plausibility: why.plausibility),
        const SizedBox(height: 4),
        Text('Belief ${pct(why.belief)} (proven needs 70%) · Plausibility ${pct(why.plausibility)}',
            style: t.bodySmall),
        const SizedBox(height: 12),

        if (why.note != null) ...[
          Text(why.note!, style: t.bodyMedium),
          const SizedBox(height: 12),
        ],

        if (why.contradictions.isNotEmpty) ...[
          Text('Contradictions', style: t.titleSmall?.copyWith(color: statusColor(ClaimStatus.contradicted))),
          for (final c in why.contradictions)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $c', style: t.bodyMedium),
            ),
          const SizedBox(height: 12),
        ],

        if (why.masses.isNotEmpty) ...[
          Text('What each source says (mass on "happened")', style: t.titleSmall),
          const SizedBox(height: 4),
          for (final m in why.masses)
            Row(children: [
              SizedBox(width: 44, child: Text(m.evidenceLabel, style: t.labelMedium)),
              Expanded(child: Text(m.sourceName, style: t.bodySmall)),
              Text(m.mass.happened.toStringAsFixed(2), style: t.labelMedium),
            ]),
          const SizedBox(height: 12),
          Text('Combining (Dempster\'s rule)', style: t.titleSmall),
          const SizedBox(height: 4),
          for (var i = 0; i < why.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${i + 1}. + ${why.steps[i].evidenceLabel} (${why.steps[i].inputMass.toStringAsFixed(2)}) '
                '→ happened ${why.steps[i].result.happened.toStringAsFixed(3)}, '
                'unknown ${why.steps[i].result.unknown.toStringAsFixed(3)}'
                '${why.steps[i].conflict > 0 ? ', conflict ${why.steps[i].conflict.toStringAsFixed(3)}' : ''}',
                style: t.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          const SizedBox(height: 8),
          Text('Status is decided by these numbers, never by the AI.', style: t.bodySmall?.copyWith(color: muted)),
        ],
        const SizedBox(height: 12),
        VerifierSection(event: event),
      ],
    );
  }
}

/// Verifier results for every AI answer sentence that cited this event's evidence.
class VerifierSection extends StatelessWidget {
  const VerifierSection({super.key, required this.event});
  final LifeEvent event;

  /// Stored sentences whose citations overlap this event's evidence labels.
  Future<List<(String, SentenceCheck)>> _load() async {
    final labels = {for (final e in event.items) e.label};
    final all = await appState.db.verifierResults();
    return [
      for (final (_, question, check) in all)
        if (check.cited.any(labels.contains)) (question, check),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder<List<(String, SentenceCheck)>>(
      future: _load(),
      builder: (context, snap) {
        final rows = snap.data ?? const [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('AI sentences about this event (verifier)', style: t.titleSmall),
            if (rows.isEmpty)
              Text('None yet. Ask a question about this day to see them here.', style: t.bodySmall),
            for (final (question, c) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    c.removed ? const _RemovedChip() : StatusChip(c.status!),
                    const SizedBox(width: 6),
                    if (c.similarity != null) Text('similarity ${c.similarity!.toStringAsFixed(2)}', style: t.labelSmall),
                  ]),
                  Text(c.claim, style: t.bodyMedium),
                  Text('Cites ${c.cited.join(', ')} · Q: $question', style: t.bodySmall),
                  for (final r in c.reasons) Text('• $r', style: t.bodySmall),
                ]),
              ),
          ],
        );
      },
    );
  }
}

class _RemovedChip extends StatelessWidget {
  const _RemovedChip();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
        child: const Text('REMOVED', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.grey)),
      );
}

/// A bar: solid part = belief, light part = extra plausibility, marker at 70%.
class _BeliefBar extends StatelessWidget {
  const _BeliefBar({required this.belief, required this.plausibility});
  final double belief, plausibility;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(belief >= 0.7 ? ClaimStatus.proven : ClaimStatus.guessed);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return SizedBox(
        height: 14,
        child: Stack(children: [
          Container(decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(7))),
          Container(
              width: w * plausibility,
              decoration: BoxDecoration(color: c.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(7))),
          Container(width: w * belief, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7))),
          Positioned(left: w * 0.7 - 1, top: 0, bottom: 0, child: Container(width: 2, color: Colors.black54)),
        ]),
      );
    });
  }
}
