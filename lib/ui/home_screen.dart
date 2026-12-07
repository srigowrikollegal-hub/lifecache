import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../app_state.dart';
import '../engine/life_event.dart';
import 'ask_screen.dart';
import 'benchmark_screen.dart';
import 'caregiver_screen.dart';
import 'evaluation_screen.dart';
import 'quiz_screen.dart';
import 'effects/pour_glass.dart';
import 'effects/sunset_sky.dart';
import 'event_card.dart';
import 'event_sheet.dart';
import 'format.dart';
import 'guide_screen.dart';
import 'setup_screen.dart';

/// The main screen: one day's timeline of event cards.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  final _skyHour = ValueNotifier<double>(12); // time of day shown by the sky

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateSky);
    // First time on this screen: show the welcome guide.
    if (!appState.seenGuide) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(const GuideScreen()));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _skyHour.dispose();
    super.dispose();
  }

  /// Sunset scroll: find the card at the top (cards have a fixed height) and
  /// blend its start time with the next card's, so the sky moves smoothly.
  void _updateSky() {
    final events = appState.dayEvents;
    if (events.isEmpty) return;
    final pos = _scroll.hasClients ? _scroll.offset / cardExtent : 0.0;
    final i = pos.floor().clamp(0, events.length - 1);
    final next = (i + 1).clamp(0, events.length - 1);
    final f = (pos - i).clamp(0.0, 1.0);
    double hourOf(DateTime t) => t.hour + t.minute / 60;
    final a = hourOf(events[i].start), b = hourOf(events[next].start);
    _skyHour.value = a + (b - a) * f;
  }

  /// Scroll the timeline so event [i] is at the top (cards have a fixed height).
  void _jumpTo(int i) {
    if (!_scroll.hasClients) return;
    final target = (i * cardExtent).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
  }

  Future<void> _scan() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await appState.scan();
      if (r == null) return;
      final notes = [
        '${r.newPhotos} new photos, ${r.newCalendar} new calendar entries',
        if (appState.ingest.skippedReceived > 0)
          '${appState.ingest.skippedReceived} received pictures skipped (chats, downloads)',
        if (!r.photoPermission) 'no photo permission',
        if (!r.calendarPermission) 'no calendar permission',
      ];
      messenger.showSnackBar(SnackBar(content: Text(notes.join(' · '))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Scan failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final events = appState.dayEvents;
        // After a day change, point the sky at the first visible event.
        WidgetsBinding.instance.addPostFrameCallback((_) => _updateSky());
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light, // white status bar icons on the gradient
          child: Scaffold(
            body: Column(
              children: [
                _Hero(events: events, onJump: _jumpTo, toolbar: _toolbar()),
                _QuickActions(open: _open),
                if (appState.photoLimited)
                  MaterialBanner(
                    content: const Text(
                      'LifeCache can only see the photos you picked, so new photos are missed. '
                      'Choose Permissions > Photos and videos > Allow all, then tap refresh.',
                    ),
                    actions: const [TextButton(onPressed: PhotoManager.openSetting, child: Text('Open settings'))],
                  ),
                if (appState.busy) _AiProgress(),
                if (!appState.busy && appState.ai.lastError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(
                      appState.ai.lastError!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                Expanded(
                  child: events.isEmpty
                      ? _EmptyState(onScan: appState.busy ? null : _scan)
                      : _withSky(
                          ListView.builder(
                            controller: _scroll,
                            itemExtent: cardExtent,
                            padding: const EdgeInsets.only(top: 4, bottom: 96),
                            itemCount: events.length,
                            itemBuilder: (context, i) =>
                                EventCard(event: events[i], onTap: () => showEventSheet(context, events[i])),
                          ),
                        ),
                ),
              ],
            ),
            floatingActionButton: _GradientButton(
              icon: Icons.question_answer,
              label: 'Ask',
              onTap: () => _open(const AskScreen()),
            ),
          ),
        );
      },
    );
  }

  /// Title and buttons at the top of the hero (white on the gradient).
  Widget _toolbar() {
    return Row(
      children: [
        const SizedBox(width: 16),
        const Expanded(
          child: Text(
            'LifeCache',
            style: TextStyle(fontFamily: serifFont, fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white),
          ),
        ),
        IconButton(
          tooltip: 'How LifeCache works',
          onPressed: () => _open(const GuideScreen()),
          icon: const Icon(Icons.help_outline, color: Colors.white),
        ),
        IconButton(
          tooltip: 'Scan phone for new photos and calendar',
          onPressed: appState.busy ? null : _scan,
          icon: Icon(Icons.refresh, color: appState.busy ? Colors.white38 : Colors.white),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: Colors.white),
          onSelected: (v) {
            if (v == 'motion') appState.setReduceMotion(!appState.reduceMotion);
            if (v == 'lock') _toggleLock();
            if (v == 'nightly') _toggleNightly();
            if (v == 'ai') appState.runAi();
            if (v == 'models') _open(const SetupScreen(fromMenu: true));
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'ai', child: Text('Run AI on new photos')),
            const PopupMenuItem(value: 'models', child: Text('AI models')),
            CheckedPopupMenuItem(value: 'motion', checked: appState.reduceMotion, child: const Text('Reduce motion')),
            CheckedPopupMenuItem(
              value: 'nightly',
              checked: appState.nightlyEnabled,
              child: const Text('Nightly summary (9 pm)'),
            ),
            CheckedPopupMenuItem(value: 'lock', checked: appState.lockEnabled, child: const Text('Fingerprint lock')),
          ],
        ),
      ],
    );
  }

  Future<void> _toggleLock() async {
    await appState.setLock(!appState.lockEnabled);
    if (!mounted) return;
    final msg = appState.lockError.isNotEmpty
        ? appState.lockError
        : appState.lockEnabled
        ? 'Fingerprint lock is on'
        : 'Fingerprint lock is off';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _toggleNightly() async {
    final msg = await appState.setNightly(!appState.nightlyEnabled);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  /// Put the sunset sky behind the timeline, unless Reduce Motion is on.
  Widget _withSky(Widget list) {
    if (appState.reduceMotion) return list;
    return ValueListenableBuilder<double>(
      valueListenable: _skyHour,
      builder: (context, hour, child) => SunsetSky(hour: hour, child: child!),
      child: list,
    );
  }
}

/// The colourful top of the home screen: day picker, proof glass, three
/// status counters and the 24-hour day strip, all on the brand gradient.
class _Hero extends StatelessWidget {
  const _Hero({required this.events, required this.onJump, required this.toolbar});
  final List<LifeEvent> events;
  final void Function(int index) onJump;
  final Widget toolbar;

  static const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _monthNames = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  /// "Good morning" etc., from the phone's clock.
  static String _greeting() {
    final h = DateTime.now().hour;
    return h < 12
        ? 'Good morning'
        : h < 17
        ? 'Good afternoon'
        : 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final real = events.where((e) => !e.isTravel).toList();
    int count(ClaimStatus s) => real.where((e) => e.status == s).length;
    final d = appState.selectedDay;
    const white70 = TextStyle(color: Colors.white70, fontSize: 12);
    return Container(
      decoration: const BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: 12),
      child: Column(
        children: [
          toolbar,
          // Day picker with the proof glass.
          Row(
            children: [
              IconButton(
                tooltip: 'Previous day',
                onPressed: () => appState.stepDay(-1),
                icon: const Icon(Icons.chevron_left, color: Colors.white),
              ),
              // Pour fill: the glass level is the share of PROVEN events this day.
              PourGlass(
                level: appState.provenShare,
                animate: !appState.reduceMotion,
                size: const Size(40, 52),
                water: const Color(0xFF5EEAD4),
                outline: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_greeting()} · ${two(d.day)} ${_monthNames[d.month - 1]} ${d.year}',
                      style: white70.copyWith(fontFamily: monoFont, letterSpacing: 0.5),
                    ),
                    Text(
                      _weekdayNames[d.weekday - 1],
                      style: const TextStyle(
                        fontFamily: serifFont,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      real.isEmpty ? 'No events on this day' : '${pct(appState.provenShare)} of this day is proven',
                      style: white70,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: () => appState.stepDay(1),
                icon: const Icon(Icons.chevron_right, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Three counters, one per label.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final s in ClaimStatus.values) ...[
                  Expanded(
                    child: _StatTile(status: s, count: count(s)),
                  ),
                  if (s != ClaimStatus.values.last) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (events.isNotEmpty) _DayStrip(events: events, onTap: onJump),
        ],
      ),
    );
  }
}

/// A frosted-glass counter: big number, coloured dot, label.
class _StatTile extends StatelessWidget {
  const _StatTile({required this.status, required this.count});
  final ClaimStatus status;
  final int count;

  // Brighter versions of the status colours, readable on the gradient.
  static Color _bright(ClaimStatus s) => switch (s) {
    ClaimStatus.proven => const Color(0xFF4ADE80),
    ClaimStatus.guessed => const Color(0xFFFCD34D),
    ClaimStatus.contradicted => const Color(0xFFFCA5A5),
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$count',
            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, height: 1.1),
          ),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: _bright(status), shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  statusLabel(status),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The whole day on one 24-hour line: a coloured block per event (green proven,
/// amber guessed, red contradicted, grey travel). Tap a block to jump to its card.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.events, required this.onTap});
  final List<LifeEvent> events;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final day = appState.selectedDay;
    const small = TextStyle(fontFamily: monoFont, fontSize: 10, color: Colors.white70);
    // Position in the day from 0 (midnight) to 1 (next midnight).
    double at(DateTime t) => (t.difference(day).inMinutes / (24 * 60)).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return Column(
            children: [
              Container(
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Stack(
                  children: [
                    for (var i = 0; i < events.length; i++)
                      Positioned(
                        left: (at(events[i].start) * w).clamp(0.0, w - 8),
                        top: 3,
                        child: GestureDetector(
                          onTap: () => onTap(i),
                          child: Tooltip(
                            message: '${fmtTime(events[i].start)} ${events[i].title}',
                            child: Container(
                              // At least 8 px wide so short events are still tappable.
                              width: ((at(events[i].end) - at(events[i].start)) * w).clamp(8.0, w),
                              height: 18,
                              decoration: BoxDecoration(
                                color: events[i].isTravel ? Colors.white54 : _StatTile._bright(events[i].status),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: Colors.white, width: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              // Hour marks.
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final h in ['00', '06', '12', '18', '24']) Text(h, style: small),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A row of colourful shortcuts so every feature is one tap away.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.open});
  final void Function(Widget screen) open;

  @override
  Widget build(BuildContext context) {
    final actions = [
      (Icons.question_answer, 'Ask', const [Color(0xFF7C3AED), Color(0xFFDB2777)], const AskScreen()),
      (Icons.psychology, 'Memory quiz', const [Color(0xFF0D9488), Color(0xFF22C55E)], const QuizScreen()),
      (Icons.picture_as_pdf, 'Caregiver PDF', const [Color(0xFF0284C7), Color(0xFF6366F1)], const CaregiverScreen()),
      (Icons.fact_check, 'Evaluate', const [Color(0xFFEA580C), Color(0xFFF59E0B)], const EvaluationScreen()),
      (Icons.speed, 'Benchmark', const [Color(0xFFE11D48), Color(0xFFF472B6)], const BenchmarkScreen()),
    ];
    return SizedBox(
      height: 80,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
        children: [
          for (final (icon, label, colors, screen) in actions)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Ink(
                  width: 104,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
                  child: InkWell(
                    onTap: () => open(screen),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, color: Colors.white, size: 22),
                          const Spacer(),
                          Text(
                            label,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A pill-shaped button filled with the brand gradient (the Ask button).
class _GradientButton extends StatelessWidget {
  const _GradientButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      elevation: 6,
      shadowColor: const Color(0xFF9333EA),
      child: Ink(
        decoration: const BoxDecoration(gradient: brandGradient),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows what the app is doing right now, in plain words, with a progress bar.
class _AiProgress extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final reading = appState.progress != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: aiColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(gradient: brandGradient, shape: BoxShape.circle),
                child: const Icon(Icons.auto_awesome, size: 14, color: Colors.white),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(appState.status.isEmpty ? 'Working...' : appState.status, style: t.titleSmall)),
              TextButton(onPressed: appState.stopAi, child: const Text('Pause')),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: appState.progress,
              color: aiColor,
              minHeight: 6,
              semanticsLabel: appState.status,
            ),
          ),
          if (reading) ...[
            const SizedBox(height: 6),
            Text(
              'On-device AI, nothing is uploaded. Keep the app open; cards update as photos are read.',
              style: t.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onScan});
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(gradient: brandGradient, shape: BoxShape.circle),
              child: const Icon(Icons.photo_library_outlined, size: 40, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text(
              'LifeCache rebuilds your days from photos, screenshots and calendar entries. '
              'Everything stays on this phone.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: onScan, icon: const Icon(Icons.search), label: const Text('Scan my phone')),
          ],
        ),
      ),
    );
  }
}
