import 'package:flutter/material.dart';

import '../engine/evidence.dart';
import '../engine/life_event.dart';
import '../engine/scenes.dart';
import 'event_sheet.dart';
import 'format.dart';

/// Fixed card height, so the sunset sky can tell which card is on screen.
const double cardExtent = 236;


/// One event on the timeline, styled like a page in an evidence journal:
/// a time rail on the left, the photos as a collage, and a rubber stamp with the label.
/// PROVEN = solid border, GUESSED = dashed border, CONTRADICTED = red border + reason.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event, required this.onTap});
  final LifeEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(event.status);
    final theme = Theme.of(context);
    final contradicted = event.status == ClaimStatus.contradicted;
    final photos = _photosOf(event);
    final scene = photos.isEmpty ? null : sceneOf(photos);
    final caption = photos.where((p) => p.caption.isNotEmpty).map((p) => 'AI: ${p.caption}').firstOrNull;
    final sceneId = _sceneIdFor(event, scene?.scene.id);
    final accent = sceneColor(sceneId); // one colour per kind of event (meal, work...)

    final body = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Photos with the stamp on top.
          SizedBox(
            height: 96,
            child: Stack(children: [
              Positioned.fill(child: _Collage(event: event)),
              Positioned(top: 6, right: 6, child: _Stamp(event: event)),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              child: Icon(event.isTravel ? Icons.route : sceneIcon(sceneId), size: 15, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(event.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontFamily: serifFont, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 2),
          Text(
            contradicted
                ? event.why.contradictions.first
                : event.isTravel
                    ? 'Inferred from a gap. No direct evidence.'
                    : [
                        _whatsInside(event.items),
                        // Why it got this name: what the photos showed.
                        if (scene != null) 'seen: ${scene.reasons.take(3).join(', ')}',
                      ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: contradicted ? color : theme.colorScheme.onSurfaceVariant),
          ),
          // The AI's one-line description, when Gemma has written one.
          if (caption != null)
            Text(caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
          const Spacer(),
          // The evidence IDs the AI must cite, like case file numbers.
          Text(
            event.items.map((e) => e.label).take(6).join('  ') + (event.items.length > 6 ? '  ...' : ''),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(fontFamily: monoFont, color: theme.colorScheme.outline),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Rail(event: event),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              label: '${statusLabel(event.status)} event ${event.title}',
              button: true,
              child: Material(
                // White card with a faint tint of the event's scene colour.
                color: Color.alphaBlend(accent.withValues(alpha: 0.06), Colors.white).withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(14),
                elevation: 1,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onTap,
                  child: CustomPaint(
                    painter: _BorderPainter(
                        color: color, dashed: event.status == ClaimStatus.guessed, width: contradicted ? 2.5 : 1.5),
                    child: body,
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Left rail: start time, a dot in the status colour, and the line joining events.
/// Filled dot = proven, hollow = guessed, cross = contradicted.
class _Rail extends StatelessWidget {
  const _Rail({required this.event});
  final LifeEvent event;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(event.status);
    final line = Theme.of(context).colorScheme.outlineVariant;
    final t = Theme.of(context).textTheme.labelMedium?.copyWith(fontFamily: monoFont, fontWeight: FontWeight.w700);
    return SizedBox(
      width: 64,
      child: Stack(alignment: Alignment.topCenter, children: [
        Positioned(top: 0, bottom: 0, child: Container(width: 2, color: line)),
        Positioned(
          top: 18,
          child: Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFFFCF5), borderRadius: BorderRadius.circular(4)),
                child: Text(fmtTime(event.start), style: t),
              ),
              const SizedBox(height: 6),
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: event.status == ClaimStatus.proven ? color : const Color(0xFFFFFCF5),
                  border: Border.all(color: color, width: 2.5),
                ),
                child: event.status == ClaimStatus.contradicted ? Icon(Icons.close, size: 10, color: color) : null,
              ),
          ]),
        ),
      ]),
    );
  }
}

/// A slightly tilted rubber stamp: "PROVEN 82%".
class _Stamp extends StatelessWidget {
  const _Stamp({required this.event});
  final LifeEvent event;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(event.status);
    return Transform.rotate(
      angle: -0.12,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFCF5).withValues(alpha: 0.9),
          border: Border.all(color: color, width: 2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          '${statusLabel(event.status)} ${pct(event.why.belief)}',
          style: TextStyle(
              fontFamily: monoFont, color: color, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1.5),
        ),
      ),
    );
  }
}

/// The event's photos as a collage: one big photo plus up to two small ones.
/// Events with no photos show a plan ticket (calendar) or a dotted route (travel).
class _Collage extends StatelessWidget {
  const _Collage({required this.event});
  final LifeEvent event;

  @override
  Widget build(BuildContext context) {
    final photos = event.items
        .where((e) => e.source != EvidenceSource.calendar && e.source != EvidenceSource.userConfirmed)
        .toList();
    final scheme = Theme.of(context).colorScheme;
    if (photos.isEmpty) {
      final travel = event.isTravel;
      // Text sits at the bottom-left, the stamp at the top-right, so they never overlap.
      return Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        alignment: Alignment.bottomLeft,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(travel ? Icons.route : Icons.event_note, size: 22, color: scheme.outline),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              travel ? 'No photos: guessed from a gap between places.' : 'Only a calendar plan, no photo yet.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ]),
      );
    }
    Widget thumb(EvidenceItem p) => PhotoThumb(key: ValueKey(p.id), item: p);
    final extra = photos.length - 3;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 2, child: thumb(photos[photos.length ~/ 2])),
        if (photos.length > 1) ...[
          const SizedBox(width: 3),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: thumb(photos.first)),
              if (photos.length > 2) ...[
                const SizedBox(height: 3),
                Expanded(
                  child: Stack(fit: StackFit.expand, children: [
                    thumb(photos.last),
                    if (extra > 0)
                      ColoredBox(
                        color: Colors.black45,
                        child: Center(
                          child: Text('+$extra',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontFamily: monoFont)),
                        ),
                      ),
                  ]),
                ),
              ],
            ]),
          ),
        ],
      ]),
    );
  }
}

/// Photos and screenshots of an event (not plans or your confirmations).
List<EvidenceItem> _photosOf(LifeEvent e) => e.items
    .where((i) => i.source != EvidenceSource.calendar && i.source != EvidenceSource.userConfirmed)
    .toList();

/// Scene icon from the photos, or from the plan title for calendar-only events.
/// The kind of event: from its photos, else from its calendar title.
String? _sceneIdFor(LifeEvent e, String? sceneId) {
  if (e.isTravel) return 'travel';
  if (sceneId != null) return sceneId;
  final plan = e.items.where((i) => i.source == EvidenceSource.calendar).firstOrNull;
  if (plan != null) return sceneOfPlan(plan.caption)?.id ?? 'plan';
  return null;
}

/// "3 photos · 1 screenshot · 1 calendar entry": what this event is built from.
String _whatsInside(List<EvidenceItem> items) {
  int count(bool Function(EvidenceSource) test) => items.where((e) => test(e.source)).length;
  String part(int n, String word) => n == 1 ? '1 $word' : '$n ${word}s';
  final photos = count((s) => s == EvidenceSource.photo || s == EvidenceSource.gpsPhoto);
  final shots = count((s) => s == EvidenceSource.screenshot);
  final cal = count((s) => s == EvidenceSource.calendar);
  final you = count((s) => s == EvidenceSource.userConfirmed);
  return [
    if (photos > 0) part(photos, 'photo'),
    if (shots > 0) part(shots, 'screenshot'),
    if (cal > 0) part(cal, 'calendar entry').replaceAll('entrys', 'entries'),
    if (you > 0) 'confirmed by you',
  ].join(' · ');
}

/// Draws a rounded border, solid or dashed.
class _BorderPainter extends CustomPainter {
  _BorderPainter({required this.color, required this.dashed, required this.width});
  final Color color;
  final bool dashed;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final rect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)).deflate(width / 2);
    final path = Path()..addRRect(rect);
    if (!dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    // Walk along the border, drawing 6 px on, 4 px off.
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BorderPainter old) => old.color != color || old.dashed != dashed || old.width != width;
}
