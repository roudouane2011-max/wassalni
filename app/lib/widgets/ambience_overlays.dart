import 'package:flutter/material.dart';
import '../core/ambience.dart';
import '../core/theme_mode.dart';

/// Screen-space sky over the map: drifting clouds by day, twinkling
/// stars by night. Pure decoration - IgnorePointer, cheap painter,
/// one shared 90-second loop.
class SkyOverlay extends StatefulWidget {
  final DayPhase phase;
  final WeatherKind weather;
  const SkyOverlay({super.key, required this.phase, required this.weather});

  @override
  State<SkyOverlay> createState() => _SkyOverlayState();
}

class _SkyOverlayState extends State<SkyOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 90),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double get _cloudAlpha {
    // The overlay follows the APP THEME like everything else
    // (owner fog fix, 2026-11-30): on the dark theme the clouds
    // stay at the faint night level whatever the clock phase is -
    // white dawn clouds over the dark map read as white fog.
    if (S.dark || widget.phase == DayPhase.night) return 0.05;
    return switch (widget.weather) {
      WeatherKind.cloudy => 0.42,
      WeatherKind.partlyCloudy => 0.30,
      WeatherKind.rain || WeatherKind.storm => 0.45,
      WeatherKind.fog => 0.35,
      _ => 0.16,
    };
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _SkyPainter(
            t: _ctrl.value,
            phase: widget.phase,
            cloudAlpha: _cloudAlpha,
            darkClouds: S.dark ||
                widget.phase == DayPhase.night ||
                widget.weather == WeatherKind.rain ||
                widget.weather == WeatherKind.storm,
          ),
        ),
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  final double t;
  final DayPhase phase;
  final double cloudAlpha;
  final bool darkClouds;
  _SkyPainter({
    required this.t,
    required this.phase,
    required this.cloudAlpha,
    required this.darkClouds,
  });

  static const _clouds = [
    // [seedX, y (of top 40%), scale, speed]
    [0.05, 0.06, 1.15, 0.9],
    [0.38, 0.16, 0.8, 0.6],
    [0.62, 0.03, 1.35, 1.15],
    [0.85, 0.22, 0.65, 0.5],
    [0.22, 0.30, 0.95, 0.75],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Stars are NOT painted here anymore (owner, 2026-11-18): they are
    // geographic markers on the map itself so they move with it.
    // drifting clouds across the top band
    final base = darkClouds ? const Color(0xFF8E99A8) : Colors.white;
    for (final c in _clouds) {
      final span = size.width * 1.45;
      final x = ((c[0] + t * 0.14 * c[3]) % 1.3) * span - size.width * 0.22;
      final y = c[1] * size.height;
      final w = 130.0 * c[2];
      final h = 34.0 * c[2];
      final paint = Paint()
        ..color = base.withValues(alpha: cloudAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: w, height: h), paint);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + w * 0.28, y + 5), width: w * 0.7, height: h * 0.8),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x - w * 0.26, y + 6), width: w * 0.62, height: h * 0.72),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) =>
      old.t != t ||
      old.phase != phase ||
      old.cloudAlpha != cloudAlpha ||
      old.darkClouds != darkClouds;
}

/// One amber street-light glow (night layer on the map).
class StreetLightGlow extends StatelessWidget {
  const StreetLightGlow({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                const Color(0xFFFFD98A).withValues(alpha: 0.55),
                const Color(0xFFFFB84D).withValues(alpha: 0.18),
                const Color(0xFFFFB84D).withValues(alpha: 0),
              ],
            ),
          ),
        ),
        Container(
          width: 5,
          height: 5,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFFFE9B0),
          ),
        ),
      ],
    );
  }
}
