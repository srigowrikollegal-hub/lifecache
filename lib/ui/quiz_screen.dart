import 'package:flutter/material.dart';

import '../app_state.dart';
import '../engine/quiz.dart';
import 'format.dart';

/// Memory practice: a short quiz built only from PROVEN events, with score history.
class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key});

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  List<QuizQuestion> _quiz = [];
  int _index = 0; // current question
  int _score = 0;
  int? _picked; // option tapped for the current question
  List<(DateTime, int, int)> _history = [];

  @override
  void initState() {
    super.initState();
    _newQuiz();
  }

  @override
  void setState(VoidCallback fn) {
    if (mounted) super.setState(fn);
  }

  Future<void> _newQuiz() async {
    final history = await appState.db.quizScores();
    setState(() {
      _quiz = makeQuiz(appState.events);
      _index = 0;
      _score = 0;
      _picked = null;
      _history = history;
    });
  }

  void _pick(int i) {
    if (_picked != null) return;
    setState(() {
      _picked = i;
      if (i == _quiz[_index].correct) _score++;
    });
  }

  Future<void> _next() async {
    if (_index + 1 < _quiz.length) {
      setState(() {
        _index++;
        _picked = null;
      });
      return;
    }
    // Finished: save the score and show the result.
    await appState.db.saveQuizScore(_score, _quiz.length);
    final history = await appState.db.quizScores();
    setState(() {
      _index = _quiz.length;
      _history = history;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Memory practice')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Questions come only from PROVEN events, so every right answer is backed by evidence.'),
          const SizedBox(height: 16),
          if (_quiz.isEmpty)
            const Text('No quiz yet: you need at least one PROVEN event with a caption or calendar title. '
                'Scan your phone and run the AI first.')
          else if (_index >= _quiz.length) ...[
            Text('Score: $_score / ${_quiz.length}', style: t.headlineSmall),
            const SizedBox(height: 8),
            FilledButton(onPressed: _newQuiz, child: const Text('New quiz')),
          ] else
            _questionView(_quiz[_index], t),
          const SizedBox(height: 24),
          Text('Score history', style: t.titleMedium),
          if (_history.isEmpty) const Text('No quizzes finished yet.'),
          for (final (time, score, total) in _history)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('$score / $total'),
              subtitle: Text(fmtDateTime(time)),
              trailing: Text(pct(total == 0 ? 0 : score / total)),
            ),
        ],
      ),
    );
  }

  Widget _questionView(QuizQuestion q, TextTheme t) {
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Question ${_index + 1} of ${_quiz.length}', style: t.labelLarge),
      const SizedBox(height: 6),
      Text(q.prompt, style: t.titleLarge),
      const SizedBox(height: 12),
      for (var i = 0; i < q.options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              // After answering: right answer green, wrong pick red.
              backgroundColor: _picked == null
                  ? null
                  : i == q.correct
                      ? Colors.green.withValues(alpha: 0.15)
                      : i == _picked
                          ? colors.error.withValues(alpha: 0.12)
                          : null,
            ),
            onPressed: () => _pick(i),
            child: Text(q.options[i]),
          ),
        ),
      if (_picked != null) ...[
        Text(_picked == q.correct ? 'Right!' : 'Not quite. The answer is "${q.options[q.correct]}".',
            style: t.titleSmall),
        Text('Proof: ${q.evidence.join(', ')}', style: t.bodySmall),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _next,
          child: Text(_index + 1 < _quiz.length ? 'Next' : 'Finish'),
        ),
      ],
    ]);
  }
}
