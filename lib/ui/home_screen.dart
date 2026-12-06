import 'package:flutter/material.dart';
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
        return Scaffold(
          appBar: AppBar(
            title: const Text('LifeCache'),
            centerTitle: false,
            actions: [
              IconButton(
                tooltip: 'How LifeCache works',
                onPressed: () => _open(const GuideScreen()),
                icon: const Icon(Icons.help_outline),
              ),
              IconButton(
                tooltip: 'Scan phone for new photos and calendar',
                onPressed: appState.busy ? null : _scan,
                icon: const Icon(Icons.refresh),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'motion') appState.setReduceMotion(!appState.reduceMotion);
                  if (v == 'lock') _toggleLock();
                  if (v == 'nightly') _toggleNightly();
                  if (v == 'ai') appState.runAi();
                  if (v == 'models') _open(const SetupScreen(fromMenu: true));
                  if (v == 'eval') _open(const EvaluationScreen());
                  if (v == 'quiz') _open(const QuizScreen());
                  if (v == 'pdf') _open(const CaregiverScreen());
                  if (v == 'bench') _open(const BenchmarkScreen());
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'quiz', child: Text('Memory practice')),
                  const PopupMenuItem(value: 'pdf', child: Text('Caregiver PDF (this day)')),
                  const PopupMenuItem(value: 'eval', child: Text('Evaluation')),
                  const PopupMenuItem(value: 'bench', child: Text('Benchmark')),
                  const PopupMenuItem(value: 'ai', child: Text('Run AI on new photos')),
                  const PopupMenuItem(value: 'models', child: Text('AI models')),
                  CheckedPopupMenuItem(value: 'motion', checked: appState.reduceMotion, child: const Text('Reduce motion')),
                  CheckedPopupMenuItem(
                      value: 'nightly', checked: appState.nightlyEnabled, child: const Text('Nightly summary (9 pm)')),
                  CheckedPopupMenuItem(value: 'lock', checked: appState.lockEnabled, child: const Text('Fingerprint lock')),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              _DayHeader(events: events),
              if (events.isNotEmpty) _DayStrip(events: events, onTap: _jumpTo),
              if (appState.photoLimited)
                MaterialBanner(
                  content: const Text('LifeCache can only see the photos you picked, so new photos are missed. '
                      'Choose Permissions > Photos and videos > Allow all, then tap refresh.'),
                  actions: const [TextButton(onPressed: PhotoManager.openSetting, child: Text('Open settings'))],
                ),
              if (appState.busy) _AiProgress(),
              if (!appState.busy && events.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Tap a card to see its photos and why it got its label.',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              if (!appState.busy && appState.ai.lastError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text(appState.ai.lastError!,
                      maxLines: 3, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              Expanded(
                child: events.isEmpty
                    ? _EmptyState(onScan: appState.busy ? null : _scan)
                    : _withSky(ListView.builder(
                        controller: _scroll,
                        itemExtent: cardExtent,
                        padding: const EdgeInsets.only(top: 8, bottom: 96),
                        itemCount: events.length,
                        itemBuilder: (context, i) =>
                            EventCard(event: events[i], onTap: () => showEventSheet(context, events[i])),
                      )),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _open(const AskScreen()),
            icon: const Icon(Icons.question_answer),
            label: const Text('Ask'),
          ),
        );
      },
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

/// Day picker plus how much of the day is proven: the "cover" of the day's page.
class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.events});
  final List<LifeEvent> events;

  static const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _monthNames = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final real = events.where((e) => !e.isTravel).toList();
    int count(ClaimStatus s) => real.where((e) => e.status == s).length;
    final d = appState.selectedDay;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          IconButton(
              tooltip: 'Previous day', onPressed: () => appState.stepDay(-1), icon: const Icon(Icons.chevron_left)),
          // Pour fill: the glass level is the share of PROVEN events today.
          PourGlass(level: appState.provenShare, animate: !appState.reduceMotion, size: const Size(44, 58)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_weekdayNames[d.weekday - 1],
                  style: t.headlineSmall?.copyWith(fontFamily: serifFont, fontWeight: FontWeight.w700)),
              Text('${two(d.day)} ${_monthNames[d.month - 1]} ${d.year}  ·  ${pct(appState.provenShare)} proven',
                  style: t.labelMedium?.copyWith(fontFamily: monoFont, letterSpacing: 1)),
              const SizedBox(height: 4),
              if (real.isEmpty)
                Text('No events', style: t.bodySmall)
              else
                Wrap(spacing: 6, children: [
                  for (final s in ClaimStatus.values)
                    if (count(s) > 0) _CountPill(status: s, count: count(s)),
                ]),
            ]),
          ),
          IconButton(tooltip: 'Next day', onPressed: () => appState.stepDay(1), icon: const Icon(Icons.chevron_right)),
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
    final small = Theme.of(context).textTheme.labelSmall?.copyWith(fontFamily: monoFont);
    // Position in the day from 0 (midnight) to 1 (next midnight).
    double at(DateTime t) => (t.difference(day).inMinutes / (24 * 60)).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        return Column(children: [
          SizedBox(
            height: 26,
            child: Stack(children: [
              // The day line.
              Positioned(
                left: 0,
                right: 0,
                top: 12,
                child: Container(height: 2, color: Theme.of(context).colorScheme.outlineVariant),
              ),
              for (var i = 0; i < events.length; i++)
                Positioned(
                  left: at(events[i].start) * w,
                  top: 4,
                  child: GestureDetector(
                    onTap: () => onTap(i),
                    child: Tooltip(
                      message: '${fmtTime(events[i].start)} ${events[i].title}',
                      child: Container(
                        // At least 8 px wide so short events are still tappable.
                        width: ((at(events[i].end) - at(events[i].start)) * w).clamp(8.0, w),
                        height: 18,
                        decoration: BoxDecoration(
                          color: events[i].isTravel
                              ? Colors.grey.withValues(alpha: 0.5)
                              : statusColor(events[i].status).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          // Hour marks.
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final h in ['00', '06', '12', '18', '24']) Text(h, style: small),
          ]),
        ]);
      }),
    );
  }
}

/// "3 proven" in the status colour.
class _CountPill extends StatelessWidget {
  const _CountPill({required this.status, required this.count});
  final ClaimStatus status;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(border: Border.all(color: c), borderRadius: BorderRadius.circular(20)),
      child: Text('$count ${statusLabel(status).toLowerCase()}',
          style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

/// Shows what the app is doing right now, in plain words, with a progress bar.
class _AiProgress extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final reading = appState.progress != null;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.auto_awesome, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(appState.status.isEmpty ? 'Working...' : appState.status, style: t.titleSmall)),
            TextButton(onPressed: appState.stopAi, child: const Text('Pause')),
          ]),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: appState.progress, semanticsLabel: appState.status),
          if (reading) ...[
            const SizedBox(height: 6),
            Text('On-device AI, nothing is uploaded. Cards get names and photos are matched to plans as they are read. '
                'Keep the app open.', style: t.bodySmall),
          ],
        ]),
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
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.photo_library_outlined, size: 56),
          const SizedBox(height: 12),
          const Text('LifeCache rebuilds your days from photos, screenshots and calendar entries. '
              'Everything stays on this phone.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: onScan, icon: const Icon(Icons.search), label: const Text('Scan my phone')),
        ]),
      ),
    );
  }
}
