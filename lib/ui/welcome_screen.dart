import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../engine/evidence.dart';
import '../engine/life_event.dart';
import 'ask_screen.dart';
import 'effects/pour_glass.dart';
import 'format.dart';
import 'guide_screen.dart';
import 'home_screen.dart';

/// The first screen after opening the app: what LifeCache is, totals across
/// all days (computed from the real timeline), and big buttons to start.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final events = appState.events.where((e) => !e.isTravel).toList();
        final proven = events.where((e) => e.status == ClaimStatus.proven).length;
        final share = events.isEmpty ? 0.0 : proven / events.length;
        // Every piece of evidence, counted once (an item can only belong to one event).
        final items = {
          for (final e in appState.events)
            for (final i in e.items) i.id: i,
        }.values;
        int count(bool Function(EvidenceSource) test) => items.where((i) => test(i.source)).length;
        final photos = count((s) => s == EvidenceSource.photo || s == EvidenceSource.gpsPhoto);
        final shots = count((s) => s == EvidenceSource.screenshot);
        final plans = count((s) => s == EvidenceSource.calendar);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light, // white status bar icons on the gradient
          child: Scaffold(
            body: Container(
              decoration: const BoxDecoration(gradient: brandGradient),
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  children: [
                    // Logo and name.
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
                          child: const Icon(Icons.history_edu, color: Colors.white, size: 30),
                        ),
                        const SizedBox(width: 12),
                        const Text(
                          'LifeCache',
                          style: TextStyle(
                            fontFamily: serifFont,
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Your days, rebuilt from proof.',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'AI writes, maths checks. Every event is labelled PROVEN, GUESSED or CONTRADICTED, '
                      'with the photos behind it.',
                      style: TextStyle(fontSize: 15, color: Colors.white70, height: 1.4),
                    ),
                    const SizedBox(height: 24),
                    // Totals across all days, with the proof glass.
                    _Frosted(
                      child: Row(
                        children: [
                          PourGlass(
                            level: share,
                            animate: !appState.reduceMotion,
                            size: const Size(56, 72),
                            water: const Color(0xFF5EEAD4),
                            outline: Colors.white,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pct(share),
                                  style: const TextStyle(
                                    fontSize: 34,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  'of ${events.length} events proven across ${appState.days.length} days',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _Number(icon: Icons.photo_camera, value: photos, label: 'photos'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Number(icon: Icons.screenshot, value: shots, label: 'screenshots'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Number(icon: Icons.event, value: plans, label: 'plans'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // What makes it different, in three short lines.
                    const _Point(icon: Icons.airplanemode_active, text: '100% on this phone. Works in airplane mode.'),
                    const _Point(icon: Icons.verified, text: 'Labels come from maths, never from the AI.'),
                    const _Point(icon: Icons.touch_app, text: 'Tap any claim to see the photo that proves it.'),
                    if (appState.busy) ...[
                      const SizedBox(height: 8),
                      Text(
                        appState.status,
                        style: const TextStyle(color: Colors.white, fontStyle: FontStyle.italic, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF4F46E5),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () => _open(context, const HomeScreen()),
                      icon: const Icon(Icons.timeline),
                      label: const Text('Open my timeline'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white70),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () => _open(context, const AskScreen()),
                      icon: const Icon(Icons.question_answer),
                      label: const Text('Ask about a day'),
                    ),
                    TextButton(
                      onPressed: () => _open(context, const GuideScreen()),
                      child: const Text('How it works', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A see-through white panel on the gradient.
class _Frosted extends StatelessWidget {
  const _Frosted({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
    ),
    child: child,
  );
}

/// One total, e.g. "184 photos".
class _Number extends StatelessWidget {
  const _Number({required this.icon, required this.value, required this.label});
  final IconData icon;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => _Frosted(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Colors.white, size: 18),
        const SizedBox(height: 4),
        Text(
          '$value',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
        ),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    ),
  );
}

/// One selling point with an icon.
class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Icon(icon, color: Colors.white, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 14)),
        ),
      ],
    ),
  );
}
