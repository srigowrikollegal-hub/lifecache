import 'package:flutter/material.dart';

import '../app_state.dart';
import '../engine/claim_verifier.dart';
import '../engine/life_event.dart';
import '../engine/metrics.dart';
import 'format.dart';

/// You mark events and answer sentences as correct or incorrect; the app shows
/// precision and the verifier's catch rate computed only from your marks.
class EvaluationScreen extends StatefulWidget {
  const EvaluationScreen({super.key});

  @override
  State<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationScreenState extends State<EvaluationScreen> {
  // Long jobs may finish after the user leaves this screen: ignore updates then.
  @override
  void setState(VoidCallback fn) {
    if (mounted) super.setState(fn);
  }

  Map<(String, String), (String, bool)> _marks = {};
  List<(int, String, SentenceCheck)> _sentences = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final marks = await appState.db.marks();
    final sentences = await appState.db.verifierResults();
    setState(() {
      _marks = marks;
      _sentences = sentences;
    });
  }

  Future<void> _mark(String type, String key, String shown, bool? correct) async {
    if (correct == null) {
      await appState.db.clearMark(type, key);
    } else {
      await appState.db.setMark(type, key, shown, correct);
    }
    await _load();
  }

  EvalMetrics get _metrics => computeMetrics(
        eventMarks: [for (final e in _marks.entries) if (e.key.$1 == 'event') Mark(e.value.$1, e.value.$2)],
        sentenceMarks: [for (final e in _marks.entries) if (e.key.$1 == 'sentence') Mark(e.value.$1, e.value.$2)],
      );

  /// Belief vs your verdict for each marked event that still exists (not Travel, which has no real belief).
  Calibration get _calibration {
    final byKey = {for (final e in appState.events) e.key: e};
    return computeCalibration([
      for (final m in _marks.entries)
        if (m.key.$1 == 'event' && byKey[m.key.$2] != null && !byKey[m.key.$2]!.isTravel)
          (byKey[m.key.$2]!.why.belief, m.value.$2),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final m = _metrics;
    final cal = _calibration;
    // SAMPLE data is never used in results.
    final real = appState.events.where((e) => !e.items.any((i) => i.isSample)).toList();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Evaluation'),
          bottom: const TabBar(tabs: [Tab(text: 'Events'), Tab(text: 'Answer sentences')]),
        ),
        body: Column(
          children: [
            Card(
              margin: const EdgeInsets.all(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Results from your marks', style: t.titleMedium),
                  const SizedBox(height: 4),
                  Text('PROVEN events correct (precision): ${m.eventPrecision.label}'),
                  Text('GUESSED events that were right: ${m.guessedRight.label}'),
                  Text('CONTRADICTED events that were really wrong: ${m.contradictionsRight.label}'),
                  Text('PROVEN sentences correct: ${m.sentencePrecision.label}'),
                  Text('Verifier catch rate (wrong sentences not marked PROVEN): ${m.catchRate.label}'),
                  // Do the belief numbers mean what they say? 0 = perfect.
                  Text(cal.n == 0
                      ? 'Calibration: no data yet'
                      : 'Calibration (n=${cal.n}): Brier ${cal.brier!.toStringAsFixed(2)}, '
                          'ECE ${cal.ece!.toStringAsFixed(2)} (0 is perfect)'),
                ]),
              ),
            ),
            Expanded(
              child: TabBarView(children: [
                ListView(children: [
                  for (final e in real.reversed)
                    _MarkTile(
                      title: e.title,
                      subtitle: '${fmtDateTime(e.start)} · ${statusLabel(e.status)}',
                      status: e.status,
                      mark: _marks[('event', e.key)]?.$2,
                      onMark: (c) => _mark('event', e.key, e.status.name, c),
                    ),
                ]),
                ListView(children: [
                  if (_sentences.isEmpty)
                    const Padding(padding: EdgeInsets.all(24), child: Text('Ask a question first; its sentences appear here.')),
                  for (final (id, question, c) in _sentences)
                    _MarkTile(
                      title: c.claim,
                      subtitle: 'Q: $question · ${c.removed ? 'REMOVED' : statusLabel(c.status!)}',
                      status: c.status,
                      mark: _marks[('sentence', '$id')]?.$2,
                      onMark: (v) => _mark('sentence', '$id', c.status?.name ?? 'removed', v),
                    ),
                ]),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row with correct / incorrect toggle buttons. Tapping the active one clears it.
class _MarkTile extends StatelessWidget {
  const _MarkTile({required this.title, required this.subtitle, required this.status, required this.mark, required this.onMark});
  final String title, subtitle;
  final ClaimStatus? status;
  final bool? mark;
  final void Function(bool?) onMark;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(Icons.circle, size: 12, color: status == null ? Colors.grey : statusColor(status!)),
      title: Text(title, maxLines: 3, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Correct',
          onPressed: () => onMark(mark == true ? null : true),
          icon: Icon(mark == true ? Icons.check_circle : Icons.check_circle_outline, color: mark == true ? Colors.green : null),
        ),
        IconButton(
          tooltip: 'Incorrect',
          onPressed: () => onMark(mark == false ? null : false),
          icon: Icon(mark == false ? Icons.cancel : Icons.cancel_outlined, color: mark == false ? Colors.red : null),
        ),
      ]),
    );
  }
}
