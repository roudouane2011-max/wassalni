import 'dart:async';
import 'package:flutter/material.dart';
import '../core/ambience.dart';
import '../core/theme_mode.dart';
import '../core/tokens.dart';
import 'glass.dart';

/// The ambience pill as a living TICKER (owner, 2026-11-18): the words
/// scroll continuously from LEFT to RIGHT inside the capsule -
/// greeting, city, date, time, then the real weather: condition,
/// temperature, feels-like, wind, humidity. Only segments with real
/// data are shown; without weather the ticker still carries the
/// greeting/date/time.
///
/// Implementation note: the scroll is driven by a plain 50 ms timer
/// advancing the offset (the first version used an AnimationController
/// created after a post-frame measure and froze on-device), and the
/// track sits in an OverflowBox so the copies lay out at their true
/// intrinsic width.
class TickerPill extends StatefulWidget {
  final DayPhase phase;
  final WeatherNow? weather;
  const TickerPill({super.key, required this.phase, required this.weather});

  @override
  State<TickerPill> createState() => _TickerPillState();
}

class _TickerPillState extends State<TickerPill> {
  final _copyKey = GlobalKey();
  double _w = 0; // one copy's width (the loop distance)
  double _dx = 0; // 0.._w, grows => content travels left -> right
  Timer? _scroll;
  Timer? _minute;

  List<String> get _segments {
    final now = DateTime.now();
    final segs = <String>[
      greetingFor(widget.phase),
      'المنيعة',
      dateLabelAr(now),
      timeLabel(now),
    ];
    final w = widget.weather;
    if (w != null) {
      final label = (widget.phase == DayPhase.night &&
              w.kind == WeatherKind.clear)
          ? 'صافي'
          : weatherLabelAr(w.kind);
      if (label.isNotEmpty) segs.add('الجو $label');
      segs.add('الحرارة ${w.tempC.round()}°');
      segs.add('الإحساس ${w.feelsC.round()}°');
      segs.add('الرياح ${w.windKmh.round()} كم/س');
      segs.add('الرطوبة ${w.humidity}%');
    }
    return segs;
  }

  @override
  void initState() {
    super.initState();
    _scroll = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted || _w <= 0) return;
      setState(() {
        _dx += 0.9; // ~18 logical px per second (slowed again 2026-11-30)
        if (_dx >= _w) _dx -= _w;
      });
    });
    // Refresh the clock segment every minute.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(TickerPill old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final box = _copyKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !mounted) return;
    final w = box.size.width;
    if (w > 0 && (w - _w).abs() >= 1) setState(() => _w = w);
  }

  @override
  void dispose() {
    _scroll?.cancel();
    _minute?.cancel();
    super.dispose();
  }

  Widget _copy({Key? key}) {
    final segs = _segments;
    // Colours follow the APP THEME, not the clock (owner fog fix,
    // 2026-11-30): at dawn the phase already flips while the theme
    // is still night, and the white pill glowed over the dark map.
    final fg = S.dark ? Colors.white : T.ink;
    return Row(
      key: key,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < segs.length; i++) ...[
          Text(segs[i],
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(Icons.circle, size: 4, color: T.gold),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.weather;
    final icon = w != null
        ? (widget.phase == DayPhase.night && w.kind == WeatherKind.clear
            ? Icons.nightlight_round
            : weatherIcon(w.kind))
        : phaseIcon(widget.phase);
    final iconColor =
        w != null ? const Color(0xFFF7B500) : phaseIconColor(widget.phase);
    return Container(
      height: 44,
      padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      decoration: BoxDecoration(
        color: S.dark
            ? T.ink.withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        // The neumorphic light shadow becomes a white halo on the
        // dark theme - use the dark float shadow there.
        boxShadow: S.dark ? floatShadow : T.neuShadow,
      ),
      child: Row(
        children: [
          Icon(icon, size: 19, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            // Soft fade at both edges (owner video, 2026-11-30):
            // words used to be sliced mid-letter at the pill's
            // borders («حساس» for «الإحساس»); now they dissolve.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0.0, 0.10, 0.90, 1.0],
              ).createShader(rect),
              child: ClipRect(
                child: Directionality(
                // Physical LTR track: the words travel left -> right.
                textDirection: TextDirection.ltr,
                child: OverflowBox(
                  maxWidth: double.infinity,
                  alignment: Alignment.centerLeft,
                  child: Transform.translate(
                    offset: Offset(_w == 0 ? 0 : -_w + _dx, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _copy(key: _copyKey),
                        _copy(),
                      ],
                    ),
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
