import 'package:flutter/material.dart';

import '../engine/life_event.dart';
import 'format.dart';

/// Fixed card height, so the sunset sky can tell which card is on screen.
const double cardExtent = 128;

/// One event on the timeline.
/// PROVEN = solid border, GUESSED = dashed border, CONTRADICTED = red border + reason.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event, required this.onTap});
  final LifeEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(event.status);
    final theme = Theme.of(context);
    final belief = event.why.belief;

    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(event.isTravel ? Icons.directions_walk : Icons.event_note, size: 18, color: color),
            const SizedBox(width: 6),
            Text('${fmtTime(event.start)} - ${fmtTime(event.end)}', style: theme.textTheme.labelMedium),
            const Spacer(),
            StatusChip(event.status),
          ]),
          const SizedBox(height: 6),
          Text(event.title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            event.status == ClaimStatus.contradicted
                ? event.why.contradictions.first
                : event.isTravel
                    ? 'Inferred from a gap. No direct evidence.'
                    : '${event.items.length} evidence item${event.items.length == 1 ? '' : 's'} · belief ${pct(belief)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
                color: event.status == ClaimStatus.contradicted ? color : theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Semantics(
        label: '${statusLabel(event.status)} event ${event.title}',
        button: true,
        child: Material(
          color: theme.colorScheme.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: CustomPaint(
              painter: _BorderPainter(color: color, dashed: event.status == ClaimStatus.guessed,
                  width: event.status == ClaimStatus.contradicted ? 2.5 : 1.5),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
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
