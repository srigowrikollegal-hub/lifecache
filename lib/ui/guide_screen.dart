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

  // One pair of colours per page, so each page feels different.
  static const _colors = [
    [Color(0xFF4F46E5), Color(0xFF9333EA)],
    [Color(0xFF0D9488), Color(0xFF0284C7)],
    [Color(0xFFEA580C), Color(0xFFDB2777)],
    [Color(0xFF7C3AED), Color(0xFFEC4899)],
  ];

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
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('How LifeCache works'),
        actions: [
          TextButton(
            onPressed: _close,
            child: const Text('Skip', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _colors[_page]),
        ),
        child: SafeArea(
          child: Column(
            children: [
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
                child: Row(
                  children: [
                    for (var i = 0; i < _count; i++)
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i == _page ? Colors.white : Colors.white38,
                        ),
                      ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _colors[_page][0]),
                      onPressed: _next,
                      child: Text(_page == _count - 1 ? 'Start' : 'Next'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page layout: a big icon in a white circle, a white title, then a white card.
Widget _pageLayout(BuildContext context, IconData icon, String title, List<Widget> card) {
  return ListView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    children: [
      Center(
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
          child: Icon(icon, size: 56, color: Colors.white),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(fontFamily: 'serif', fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: card),
      ),
    ],
  );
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
    return _pageLayout(context, icon, title, [
      for (final l in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.check_circle, size: 18, color: Color(0xFF7C3AED)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(l, style: t.bodyLarge)),
            ],
          ),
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Align(alignment: Alignment.centerLeft, child: StatusChip(s)),
          ),
          Expanded(child: Text(text, style: t.bodyLarge)),
        ],
      ),
    );
    return _pageLayout(context, Icons.rule, 'Every card has a label', [
      Text('The AI never decides this. A maths rule counts the evidence.', style: t.bodyMedium),
      const SizedBox(height: 16),
      row(ClaimStatus.proven, 'Enough evidence, for example a photo with location. Solid border.'),
      row(ClaimStatus.guessed, 'Not enough evidence, for example only a calendar plan. Dashed border.'),
      row(
        ClaimStatus.contradicted,
        'The evidence disagrees, for example two places too far apart at the same time. Red border.',
      ),
      Text(
        'A calendar entry only counts as proven if a photo or screenshot actually mentions it.',
        style: t.bodyMedium,
      ),
    ]);
  }
}
