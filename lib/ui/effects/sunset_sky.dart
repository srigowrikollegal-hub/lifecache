import 'dart:math';

import 'package:flutter/material.dart';

/// Sky colours through the day: (hour, top colour, bottom colour).
/// The background blends between the two nearest keyframes.
const _keyframes = <(double, Color, Color)>[
  (0, Color(0xFF0B1026), Color(0xFF1C2541)), // night
  (5.5, Color(0xFF2E3A6B), Color(0xFFF2A07B)), // dawn
  (8, Color(0xFF7EC8E3), Color(0xFFFDE9C9)), // morning
  (12, Color(0xFF4FA3E0), Color(0xFFCDEBFA)), // noon
  (16.5, Color(0xFF6FA8DC), Color(0xFFFFE0B2)), // afternoon
  (18.5, Color(0xFF3B3F7A), Color(0xFFFF8C61)), // sunset
  (20, Color(0xFF1E2350), Color(0xFF6B4E7A)), // dusk
  (24, Color(0xFF0B1026), Color(0xFF1C2541)), // night again
];

/// The two sky colours for a time of day (hour 0-24, may have decimals).
(Color, Color) skyColors(double hour) {
  final h = hour.clamp(0.0, 24.0);
  for (var i = 0; i + 1 < _keyframes.length; i++) {
    final (h0, top0, bottom0) = _keyframes[i];
    final (h1, top1, bottom1) = _keyframes[i + 1];
    if (h >= h0 && h <= h1) {
      final t = (h - h0) / (h1 - h0);
      return (Color.lerp(top0, top1, t)!, Color.lerp(bottom0, bottom1, t)!);
    }
  }
  return (_keyframes.first.$2, _keyframes.first.$3);
}

/// Sunset scroll: a sky gradient plus a sun (day) or moon (night) that follows
/// [hour], the time of the event currently at the top of the timeline.
class SunsetSky extends StatelessWidget {
  const SunsetSky({super.key, required this.hour, required this.child});
  final double hour;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final (top, bottom) = skyColors(hour);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]),
      ),
      child: CustomPaint(painter: _SunPainter(hour), child: child),
    );
  }
}

/// Draws the sun on an arc from 6:00 (left) to 18:00 (right); the moon at night.
class _SunPainter extends CustomPainter {
  _SunPainter(this.hour);
  final double hour;

  @override
  void paint(Canvas canvas, Size size) {
    final isDay = hour >= 6 && hour <= 18;
    // Progress across the sky: 0 at rise, 1 at set.
    final p = isDay ? (hour - 6) / 12 : ((hour < 6 ? hour + 24 : hour) - 18) / 12;
    final x = size.width * (0.1 + 0.8 * p);
    final y = size.height * (0.32 - 0.24 * sin(pi * p));
    final color = isDay ? const Color(0xFFFFF3B0) : const Color(0xFFE8ECF5);
    // Soft glow, then the disc.
    canvas.drawCircle(Offset(x, y), 34, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawCircle(Offset(x, y), 18, Paint()..color = color.withValues(alpha: 0.85));
  }

  @override
  bool shouldRepaint(_SunPainter old) => old.hour != hour;
}
