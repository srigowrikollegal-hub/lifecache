import 'package:flutter/material.dart';

import '../engine/life_event.dart';

// Small display helpers shared by all screens.

String two(int n) => n.toString().padLeft(2, '0');

String fmtTime(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String fmtDay(DateTime t) => '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';

String fmtDateTime(DateTime t) => '${fmtDay(t)}, ${fmtTime(t)}';

String pct(double v) => '${(v * 100).round()}%';

/// One colour per status, used everywhere.
Color statusColor(ClaimStatus s) => switch (s) {
      ClaimStatus.proven => const Color(0xFF1B8A5A),
      ClaimStatus.guessed => const Color(0xFFB7791F),
      ClaimStatus.contradicted => const Color(0xFFC53030),
    };

/// A small coloured label like "PROVEN".
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final ClaimStatus status;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(statusLabel(status),
          style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
    );
  }
}

/// One icon per scene ("meal", "work"...), used on cards and the day strip.
IconData sceneIcon(String? sceneId) => switch (sceneId) {
      'meal' => Icons.restaurant,
      'work' => Icons.laptop_mac,
      'exercise' => Icons.fitness_center,
      'travel' => Icons.flight_takeoff,
      'payment' => Icons.payments_outlined,
      'people' => Icons.groups_outlined,
      'outdoors' => Icons.park_outlined,
      'plan' => Icons.event_note,
      _ => Icons.photo_outlined,
    };

// Brand colours. Teal = the fact engine (maths), violet = the on-device AI.
const engineColor = Color(0xFF0F9F9A);
const aiColor = Color(0xFF7C4DFF);
const inkColor = Color(0xFF1E1B4B);

/// The app's dawn-to-dusk gradient, used on headers and the Ask button.
const brandGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF4F46E5), Color(0xFF9333EA), Color(0xFFEC4899), Color(0xFFF97316)],
  stops: [0, 0.4, 0.75, 1],
);

/// One accent colour per scene, so cards and icons are easy to tell apart.
Color sceneColor(String? sceneId) => switch (sceneId) {
      'meal' => const Color(0xFFF97316),
      'work' => const Color(0xFF4F46E5),
      'exercise' => const Color(0xFF16A34A),
      'travel' => const Color(0xFF0EA5E9),
      'payment' => const Color(0xFFDB2777),
      'people' => const Color(0xFFE11D48),
      'outdoors' => const Color(0xFF65A30D),
      'plan' => const Color(0xFF9333EA),
      _ => const Color(0xFF64748B),
    };

// Fonts built into Android: monospace for numbers and IDs, serif for headings.
const monoFont = 'monospace';
const serifFont = 'serif';
