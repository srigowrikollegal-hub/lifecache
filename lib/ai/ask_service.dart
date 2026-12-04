import '../data/database.dart';
import '../engine/claim_verifier.dart';
import '../engine/date_parser.dart';
import '../engine/evidence.dart';
import '../engine/geo.dart';
import 'ai_service.dart';

/// Everything the Ask screen shows for one question.
class AskResult {
  final String question;
  final DateWindow? window; // the date the question was about, if any
  final List<EvidenceItem> evidence; // what was retrieved and shown to the AI
  final String answer; // the AI's raw answer
  final List<SentenceCheck> checks; // verifier verdict per sentence
  final Map<String, int> timingsMs; // retrieval, generation, verification
  final String? error;

  const AskResult({
    required this.question,
    required this.window,
    required this.evidence,
    required this.answer,
    required this.checks,
    required this.timingsMs,
    this.error,
  });
}

/// "Ask": retrieve evidence (RAG), let the LLM write a cited answer, then let
/// the deterministic verifier check every sentence.
class AskService {
  AskService(this.db, this.ai);
  final AppDatabase db;
  final AiService ai;

  Future<AskResult> ask(String question, {DateTime? now}) async {
    final timings = <String, int>{};
    final sw = Stopwatch()..start();

    // 1. Date filter: "yesterday", "on Monday", "3 Dec"...
    final window = parseDateWindow(question, now ?? DateTime.now());
    final candidates =
        window == null ? await db.allEvidence() : await db.evidenceBetween(window.start, window.end);

    // 2. Retrieve the most relevant items: by meaning if we can, else by shared words.
    final topK = (ai.llmChoice?.maxTokens ?? 4096) >= 4096 ? 12 : 6;
    final evidence = await _retrieve(question, candidates, topK);
    evidence.sort((a, b) => a.time.compareTo(b.time));
    timings['retrieval'] = sw.elapsedMilliseconds;

    if (evidence.isEmpty) {
      return AskResult(
          question: question, window: window, evidence: const [], answer: '', checks: const [], timingsMs: timings,
          error: 'No evidence found${window == null ? '' : ' for that date'}. Try scanning your phone first.');
    }
    if (!ai.hasLlm) {
      return AskResult(
          question: question, window: window, evidence: evidence, answer: '', checks: const [], timingsMs: timings,
          error: 'No language model installed. Open "AI models" to download one. The evidence found is listed below.');
    }

    // 3. The LLM writes an answer that must cite evidence IDs.
    sw.reset();
    final answer = await ai.generate(buildPrompt(question, evidence)) ?? '';
    timings['generation'] = sw.elapsedMilliseconds;
    if (answer.isEmpty) {
      return AskResult(
          question: question, window: window, evidence: evidence, answer: '', checks: const [], timingsMs: timings,
          error: ai.lastError ?? 'The model returned no answer.');
    }

    // 4. Maths checks: verify each sentence against the evidence it cites.
    sw.reset();
    final byLabel = {for (final e in evidence) e.label: e};
    final checks = await verifyAnswer(answer, byLabel, ai.hasEmbedder ? ai.embedDocument : null);
    timings['verification'] = sw.elapsedMilliseconds;
    await db.saveVerifierResults(question, checks);

    return AskResult(
        question: question, window: window, evidence: evidence, answer: answer, checks: checks, timingsMs: timings);
  }

  Future<List<EvidenceItem>> _retrieve(String question, List<EvidenceItem> items, int k) async {
    if (items.length <= k) return List.of(items);
    final query = ai.hasEmbedder ? await ai.embedQuery(question) : null;
    final scored = <(double, EvidenceItem)>[];
    final qWords = _words(question);
    for (final e in items) {
      final score = (query != null && e.embedding != null)
          ? cosineSimilarity(query, e.embedding!)
          : _words(e.searchableText).intersection(qWords).length.toDouble();
      scored.add((score, e));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final s in scored.take(k)) s.$2];
  }

  static Set<String> _words(String s) =>
      s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 2).toSet();
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// One line per evidence item, the only facts the LLM is allowed to use.
String describeEvidence(EvidenceItem e) {
  final day = '${_days[e.time.weekday - 1]} ${e.time.day} ${_months[e.time.month - 1]}';
  final when = e.source == EvidenceSource.calendar ? '$day ${_hm(e.time)}-${_hm(e.end)}' : '$day ${_hm(e.time)}';
  final parts = [
    '[${e.label}] $when',
    sourceLabel(e.source),
    if (e.caption.isNotEmpty) (e.source == EvidenceSource.calendar ? 'Title: ' : 'Photo shows: ') + e.caption,
    if (e.labels.isNotEmpty) 'Objects: ${e.labels.join(', ')}',
    if (e.text.isNotEmpty) 'Text: ${e.text.length > 200 ? '${e.text.substring(0, 200)}...' : e.text}',
  ];
  return parts.join(' | ');
}

/// The instruction given to the LLM.
String buildPrompt(String question, List<EvidenceItem> evidence) => '''
You help a person remember what happened, using ONLY the evidence below.
Rules:
- Write 2 to 5 short sentences.
- End EVERY sentence with the IDs of the evidence it is based on, in square brackets, like [E12] or [E3, E7].
- Only state times, names and places that appear in the evidence. Never guess.
- If the evidence does not answer the question, write: I could not find evidence for that.

Evidence:
${evidence.map(describeEvidence).join('\n')}

Question: $question
Answer:''';
