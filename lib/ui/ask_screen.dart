import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/ask_service.dart';
import '../app_state.dart';
import '../engine/date_parser.dart';
import '../engine/evidence.dart';
import '../engine/instant_answer.dart';
import '../engine/life_event.dart';
import '../engine/translation_check.dart';
import 'event_sheet.dart';
import 'format.dart';

/// Ask a question. Two answers appear:
///  1. the fact engine's answer, instantly (no AI, straight from the timeline);
///  2. the on-device AI's answer, streamed word by word, then checked sentence by sentence.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _controller = TextEditingController();
  String? _question; // the question being answered
  DateWindow? _window; // the date it is about
  List<EngineLine> _engine = const []; // instant answer
  AskResult? _result; // AI answer after checking
  String _live = ''; // AI text while it is being written
  bool _thinking = false;
  bool _showRemoved = false;
  int _seconds = 0; // how long the AI has been writing
  Timer? _clock;

  static const _examples = [
    'What did I do today?',
    'What happened yesterday?',
    'When did I have lunch?',
    'What did I do on Saturday?',
  ];

  @override
  void dispose() {
    _clock?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _ask([String? text]) async {
    final q = (text ?? _controller.text).trim();
    if (q.isEmpty || _thinking) return;
    _controller.text = q;
    FocusScope.of(context).unfocus();
    // 1. Instant answer from the fact engine.
    final window = parseDateWindow(q, DateTime.now());
    setState(() {
      _question = q;
      _window = window;
      _engine = engineAnswer(q, appState.events, window);
      _result = null;
      _live = '';
      _thinking = true;
      _seconds = 0;
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _seconds++));
    // 2. The AI's answer, shown while it is written.
    AskResult r;
    try {
      r = await appState.ask(
        q,
        onText: (soFar) {
          if (mounted) setState(() => _live = soFar);
        },
      );
    } catch (e) {
      r = AskResult(
        question: q,
        window: window,
        evidence: const [],
        answer: '',
        checks: const [],
        timingsMs: const {},
        error: 'The AI failed: $e',
      );
    }
    _clock?.cancel();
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
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: EvidenceTile(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ask your memory', style: TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: brandGradient)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _ask(),
            decoration: InputDecoration(
              hintText: 'What happened at my presentation yesterday?',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
              suffixIcon: Padding(
                padding: const EdgeInsets.all(4),
                child: DecoratedBox(
                  decoration: const BoxDecoration(gradient: brandGradient, shape: BoxShape.circle),
                  child: IconButton(
                    onPressed: _ask,
                    icon: const Icon(Icons.arrow_upward, color: Colors.white),
                    tooltip: 'Ask',
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // One-tap example questions.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final q in _examples)
                ActionChip(
                  label: Text(q),
                  avatar: const Icon(Icons.bolt, size: 16, color: aiColor),
                  backgroundColor: aiColor.withValues(alpha: 0.08),
                  side: BorderSide(color: aiColor.withValues(alpha: 0.3)),
                  onPressed: _thinking ? null : () => _ask(q),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Answer language. The check always runs on the English answer first.
          SegmentedButton<AnswerLanguage>(
            segments: [for (final l in AnswerLanguage.values) ButtonSegment(value: l, label: Text(languageName(l)))],
            selected: {appState.answerLanguage},
            onSelectionChanged: (v) {
              appState.setAnswerLanguage(v.first); // saved for next time
              setState(() {});
            },
          ),
          if (_question == null) ...[
            const SizedBox(height: 24),
            Text('AI writes, maths checks.', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              'You get two answers: the fact engine\'s timeline (instant) and the on-device AI\'s words. '
              'Every AI sentence is checked against the evidence it cites.',
              style: t.bodyMedium,
            ),
          ],
          if (_question != null) ...[
            const SizedBox(height: 16),
            if (_window != null) Text('Looking at ${fmtDay(_window!.start)}', style: t.labelLarge),
            _engineCard(),
            _aiCard(),
          ],
        ],
      ),
    );
  }

  /// A rounded card with a coloured title bar.
  Widget _panel({
    required Color color,
    required IconData icon,
    required String title,
    String? badge,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            color: color,
            child: Row(
              children: [
                Icon(icon, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ),
                if (badge != null)
                  Text(
                    badge,
                    style: const TextStyle(color: Colors.white70, fontSize: 12, fontFamily: monoFont),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ],
      ),
    );
  }

  /// Answer 1: straight from the timeline, ready instantly.
  Widget _engineCard() {
    final byLabel = {
      for (final e in appState.events)
        for (final i in e.items) i.label: i,
    };
    return _panel(
      color: engineColor,
      icon: Icons.functions,
      title: 'Fact engine (instant, no AI)',
      badge: '${_engine.length} event${_engine.length == 1 ? '' : 's'}',
      children: [
        if (_engine.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('No events on the timeline match this question yet. Try another day, or scan first.'),
          ),
        for (final line in _engine)
          _ClaimRow(
            status: line.status,
            text: line.text,
            cited: line.cited,
            evidence: byLabel,
            onEvidence: _openEvidence,
            reasons: [if (line.reason != null) line.reason!],
          ),
      ],
    );
  }

  /// Answer 2: the AI's words, live while written, then checked.
  Widget _aiCard() {
    final t = Theme.of(context).textTheme;
    final r = _result;
    if (r == null) {
      return _panel(
        color: aiColor,
        icon: Icons.auto_awesome,
        title: 'On-device AI is writing...',
        badge: '$_seconds s',
        children: [
          const SizedBox(height: 8),
          const LinearProgressIndicator(color: aiColor),
          const SizedBox(height: 10),
          Text(
            _live.isEmpty
                ? 'Reading the evidence. On this phone\'s CPU the first words take about 20-40 s; '
                      'photo descriptions are paused meanwhile.'
                : _live,
            style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic, color: Colors.black54),
          ),
          if (_live.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Not checked yet: each sentence is verified when the AI finishes.', style: t.bodySmall),
            ),
        ],
      );
    }
    final byLabel = {for (final e in r.evidence) e.label: e};
    final kept = r.checks.where((c) => !c.removed).toList();
    final removed = r.checks.where((c) => c.removed).toList();
    final proven = kept.where((c) => c.status == ClaimStatus.proven).length;
    return _panel(
      color: aiColor,
      icon: Icons.auto_awesome,
      title: 'On-device AI, checked by maths',
      badge: kept.isEmpty ? null : '$proven/${kept.length} proven',
      children: [
        if (r.englishQuestion != null) Text('Question in English: ${r.englishQuestion}', style: t.bodySmall),
        if (r.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(r.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        for (final c in kept)
          _ClaimRow(
            status: c.status!,
            text: r.translations[r.checks.indexOf(c)] ?? c.claim,
            subText: r.translations[r.checks.indexOf(c)] != null ? 'Verified English: ${c.claim}' : null,
            note: r.translationNotes[r.checks.indexOf(c)],
            cited: c.cited,
            evidence: byLabel,
            onEvidence: _openEvidence,
            reasons: c.reasons,
          ),
        if (removed.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => _showRemoved = !_showRemoved),
            child: Text(
              '${removed.length} sentence${removed.length == 1 ? '' : 's'} removed (cited nothing)'
              '${_showRemoved ? ' · hide' : ' · show'}',
            ),
          ),
        if (_showRemoved)
          for (final c in removed)
            Text(
              c.claim,
              style: t.bodyMedium?.copyWith(decoration: TextDecoration.lineThrough, color: Colors.grey),
            ),
        if (r.timingsMs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Measured: ${r.timingsMs.entries.map((e) => '${e.key} ${e.value} ms').join(' · ')}',
              style: t.bodySmall?.copyWith(fontFamily: monoFont),
            ),
          ),
        if (r.evidence.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Evidence given to the AI (${r.evidence.length})', style: t.titleSmall),
            children: [for (final e in r.evidence) EvidenceTile(item: e)],
          ),
      ],
    );
  }
}

/// One claim: status chip, the sentence, tappable evidence chips and the reasons.
class _ClaimRow extends StatelessWidget {
  const _ClaimRow({
    required this.status,
    required this.text,
    required this.cited,
    required this.evidence,
    required this.onEvidence,
    this.reasons = const [],
    this.subText,
    this.note,
  });
  final ClaimStatus status;
  final String text;
  final String? subText; // the verified English under a translation
  final String? note; // why a translation was rejected
  final List<String> cited;
  final Map<String, EvidenceItem> evidence;
  final void Function(EvidenceItem) onEvidence;
  final List<String> reasons;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final color = statusColor(status);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border(left: BorderSide(color: color, width: 4)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusChip(status),
          const SizedBox(height: 6),
          Text(text, style: t.bodyLarge),
          if (subText != null) Text(subText!, style: t.bodySmall),
          if (note != null) Text(note!, style: t.bodySmall),
          if (cited.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final id in cited)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(id, style: const TextStyle(fontFamily: monoFont)),
                    onPressed: evidence[id] == null ? null : () => onEvidence(evidence[id]!),
                    avatar: Icon(evidence[id] == null ? Icons.help_outline : Icons.photo, size: 16),
                  ),
              ],
            ),
          ],
          for (final reason in reasons)
            Text(reason, style: t.bodySmall?.copyWith(color: status == ClaimStatus.proven ? null : color)),
        ],
      ),
    );
  }
}
