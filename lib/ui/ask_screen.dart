import 'package:flutter/material.dart';

import '../ai/ask_service.dart';
import '../app_state.dart';
import '../engine/claim_verifier.dart';
import '../engine/evidence.dart';
import '../engine/life_event.dart';
import '../engine/translation_check.dart';
import 'event_sheet.dart';
import 'format.dart';

/// Ask a question; get an answer where every sentence is colour-coded by the verifier.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _controller = TextEditingController();
  AskResult? _result;
  bool _thinking = false;
  bool _showRemoved = false;

  Future<void> _ask() async {
    final q = _controller.text.trim();
    if (q.isEmpty || _thinking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _thinking = true;
      _result = null;
    });
    AskResult r;
    try {
      r = await appState.asker.ask(q, language: appState.answerLanguage);
    } catch (e) {
      r = AskResult(
          question: q, window: null, evidence: const [], answer: '', checks: const [], timingsMs: const {},
          error: 'Something went wrong: $e');
    }
    if (!mounted) return; // user left the screen while the AI was thinking
    setState(() {
      _result = r;
      _thinking = false;
    });
  }

  void _openEvidence(EvidenceItem item) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: EvidenceTile(item: item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Ask')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _ask(),
            decoration: InputDecoration(
              hintText: 'What happened at my presentation yesterday?',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(onPressed: _ask, icon: const Icon(Icons.send), tooltip: 'Ask'),
            ),
          ),
          const SizedBox(height: 8),
          // Answer language. The check always runs on the English answer first.
          SegmentedButton<AnswerLanguage>(
            segments: [
              for (final l in AnswerLanguage.values) ButtonSegment(value: l, label: Text(languageName(l))),
            ],
            selected: {appState.answerLanguage},
            onSelectionChanged: (v) {
              appState.setAnswerLanguage(v.first); // saved for next time
              setState(() {});
            },
          ),
          const SizedBox(height: 8),
          const Text('AI writes, maths checks: each sentence is checked against the evidence it cites.'),
          if (_thinking) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (r != null) ..._resultView(r),
        ],
      ),
    );
  }

  List<Widget> _resultView(AskResult r) {
    final t = Theme.of(context).textTheme;
    final byLabel = {for (final e in r.evidence) e.label: e};
    final kept = r.checks.where((c) => !c.removed).toList();
    final removed = r.checks.where((c) => c.removed).toList();
    return [
      const SizedBox(height: 16),
      if (r.englishQuestion != null) Text('Question in English: ${r.englishQuestion}', style: t.bodySmall),
      if (r.window != null) Text('Looking at ${fmtDay(r.window!.start)}', style: t.labelLarge),
      if (r.error != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(r.error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      for (final c in kept)
        _SentenceView(
          check: c,
          evidence: byLabel,
          onEvidence: _openEvidence,
          shown: r.translations[r.checks.indexOf(c)],
          note: r.translationNotes[r.checks.indexOf(c)],
        ),
      if (removed.isNotEmpty)
        TextButton(
          onPressed: () => setState(() => _showRemoved = !_showRemoved),
          child: Text('${removed.length} sentence${removed.length == 1 ? '' : 's'} removed (cited nothing)'
              '${_showRemoved ? ' · hide' : ' · show'}'),
        ),
      if (_showRemoved)
        for (final c in removed)
          Text(c.claim, style: t.bodyMedium?.copyWith(decoration: TextDecoration.lineThrough, color: Colors.grey)),
      if (r.timingsMs.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('Measured: ${r.timingsMs.entries.map((e) => '${e.key} ${e.value} ms').join(' · ')}',
              style: t.bodySmall),
        ),
      const SizedBox(height: 16),
      Text('Evidence given to the AI (${r.evidence.length})', style: t.titleSmall),
      for (final e in r.evidence) EvidenceTile(item: e),
    ];
  }
}

/// One answer sentence: coloured by status, with tappable evidence chips and the reasons.
class _SentenceView extends StatelessWidget {
  const _SentenceView(
      {required this.check, required this.evidence, required this.onEvidence, this.shown, this.note});
  final SentenceCheck check;
  final String? shown; // translated text, if any (the English below is what was verified)
  final String? note; // why a translation was rejected
  final Map<String, EvidenceItem> evidence;
  final void Function(EvidenceItem) onEvidence;

  @override
  Widget build(BuildContext context) {
    final status = check.status!;
    final color = statusColor(status);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border(left: BorderSide(color: color, width: 4)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [StatusChip(status), const Spacer()]),
          const SizedBox(height: 6),
          Text(shown ?? check.claim, style: Theme.of(context).textTheme.bodyLarge),
          if (shown != null)
            Text('Verified English: ${check.claim}', style: Theme.of(context).textTheme.bodySmall),
          if (note != null) Text(note!, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final id in check.cited)
              ActionChip(
                label: Text(id),
                onPressed: evidence[id] == null ? null : () => onEvidence(evidence[id]!),
                avatar: Icon(evidence[id] == null ? Icons.help_outline : Icons.photo, size: 16),
              ),
          ]),
          for (final reason in check.reasons)
            Text(reason, style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: status == ClaimStatus.proven ? null : color)),
        ],
      ),
    );
  }
}
