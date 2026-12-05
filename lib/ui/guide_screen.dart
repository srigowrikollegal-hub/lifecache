import 'package:flutter/material.dart';

import '../app_state.dart';
import '../engine/life_event.dart';
import 'format.dart';

/// A 4-page welcome guide: what the app does and how to read it.
/// Shown once after setup, and any time from the "?" button.
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _count = 4;

  void _next() {
    if (_page < _count - 1) {
      _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _close();
    }
  }

  void _close() {
    appState.markGuideSeen();
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('How LifeCache works'),
        actions: [TextButton(onPressed: _close, child: const Text('Skip'))],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _page = i),
              children: const [
                _Page(
                  icon: Icons.history_edu,
                  title: 'Your day, rebuilt from proof',
                  lines: [
                    'LifeCache looks at your photos, screenshots and calendar, and builds a timeline of what you did each day.',
                    'Everything happens on this phone. Nothing is uploaded.',
                  ],
                ),
                _Page(
                  icon: Icons.document_scanner_outlined,
                  title: 'What the AI does with your photos',
                  lines: [
                    'Reads any text in them (slides, tickets, screenshots).',
                    'Spots what is in them (food, people, screens).',
                    'Writes a one-line description of your newest photos.',
                    'Photos taken close together in time and place become one event card.',
                  ],
                ),
                _StatusPage(),
                _Page(
                  icon: Icons.touch_app_outlined,
                  title: 'What to tap',
                  lines: [
                    'Tap a card to see its photos and why it got its label.',
                    'Use < and > at the top to change day.',
                    'Tap Ask to ask "What did I do today?". Every sentence shows its proof.',
                    'Tap ? at the top to see this guide again.',
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              for (var i = 0; i < _count; i++)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _page ? Theme.of(context).colorScheme.primary : Colors.grey.shade400,
                  ),
                ),
              const Spacer(),
              FilledButton(onPressed: _next, child: Text(_page == _count - 1 ? 'Start' : 'Next')),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// One guide page: a big icon, a title and a few short lines.
class _Page extends StatelessWidget {
  const _Page({required this.icon, required this.title, required this.lines});
  final IconData icon;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(28), children: [
      Icon(icon, size: 72, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 20),
      Text(title, style: t.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 20),
      for (final l in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('•  '),
            Expanded(child: Text(l, style: t.bodyLarge)),
          ]),
        ),
    ]);
  }
}

/// Explains the three labels with a coloured example of each.
class _StatusPage extends StatelessWidget {
  const _StatusPage();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget row(ClaimStatus s, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Align(alignment: Alignment.centerLeft, child: StatusChip(s))),
            Expanded(child: Text(text, style: t.bodyLarge)),
          ]),
        );
    return ListView(padding: const EdgeInsets.all(28), children: [
      Icon(Icons.rule, size: 72, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 20),
      Text('Every card has a label', style: t.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text('The AI never decides this. A maths rule counts the evidence.',
          style: t.bodyMedium, textAlign: TextAlign.center),
      const SizedBox(height: 20),
      row(ClaimStatus.proven, 'Enough evidence, for example a photo with location. Solid border.'),
      row(ClaimStatus.guessed, 'Not enough evidence, for example only a calendar plan. Dashed border.'),
      row(ClaimStatus.contradicted, 'The evidence disagrees, for example two places too far apart at the same time. Red border.'),
      Text('A calendar entry only counts as proven if a photo or screenshot actually mentions it.', style: t.bodyMedium),
    ]);
  }
}
