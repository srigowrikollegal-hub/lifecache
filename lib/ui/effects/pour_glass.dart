import 'dart:math';

import 'package:flutter/material.dart';

/// Pour fill: a glass whose water level = share of the day's events that are
/// PROVEN. The level "pours" smoothly when it changes and the surface has
/// gentle waves. With [animate] false (Reduce Motion) it is a still glass.
class PourGlass extends StatefulWidget {
  const PourGlass(
      {super.key, required this.level, required this.animate, this.size = const Size(56, 72), this.water, this.outline});
  final double level; // 0..1
  final bool animate;
  final Size size;
  final Color? water, outline; // default: the theme's colours

  @override
  State<PourGlass> createState() => _PourGlassState();
}

class _PourGlassState extends State<PourGlass> with SingleTickerProviderStateMixin {
  // Drives the wave phase: one full wave every 3 seconds.
  late final AnimationController _waves = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _waves.repeat();
  }

  @override
  void didUpdateWidget(PourGlass old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_waves.isAnimating) _waves.repeat();
    if (!widget.animate) _waves.stop();
  }

  @override
  void dispose() {
    _waves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final water = widget.water ?? Theme.of(context).colorScheme.primary;
    final outline = widget.outline ?? Theme.of(context).colorScheme.outline;
    return Semantics(
      label: '${(widget.level * 100).round()} percent of events proven',
      child: TweenAnimationBuilder<double>(
        // The pour: animate from the old level to the new one.
        tween: Tween(end: widget.level.clamp(0, 1)),
        duration: widget.animate ? const Duration(milliseconds: 1200) : Duration.zero,
        curve: Curves.easeOutCubic,
        builder: (context, level, _) => AnimatedBuilder(
          animation: _waves,
          builder: (context, _) => CustomPaint(
            size: widget.size,
            painter: _GlassPainter(
              level: level,
              phase: widget.animate ? _waves.value * 2 * pi : 0,
              waveHeight: widget.animate ? 3 : 0,
              water: water,
              outline: outline,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassPainter extends CustomPainter {
  _GlassPainter({
    required this.level,
    required this.phase,
    required this.waveHeight,
    required this.water,
    required this.outline,
  });
  final double level, phase, waveHeight;
  final Color water, outline;

  /// A tumbler: a little wider at the top than at the bottom.
  Path _glass(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width * 0.86, s.height)
    ..lineTo(s.width * 0.14, s.height)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final glass = _glass(size);
    canvas.save();
    canvas.clipPath(glass);

    // Water: a sine-wave surface at the fill height, filled to the bottom.
    final surface = size.height * (1 - level);
    final waterPath = Path()..moveTo(0, size.height);
    for (double x = 0; x <= size.width; x += 2) {
      final y = surface + sin(phase + x / size.width * 2 * pi) * waveHeight;
      waterPath.lineTo(x, y);
    }
    waterPath
      ..lineTo(size.width, size.height)
      ..close();
    if (level > 0) {
      canvas.drawPath(
        waterPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [water.withValues(alpha: 0.55), water],
          ).createShader(Offset.zero & size),
      );
    }
    canvas.restore();

    // Glass outline on top.
    canvas.drawPath(
      glass,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_GlassPainter old) =>
      old.level != level || old.phase != phase || old.waveHeight != waveHeight || old.water != water;
}
