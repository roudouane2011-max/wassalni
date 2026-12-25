import 'package:flutter/material.dart';

/// The golden location pin, bouncing smoothly and continuously - the
/// living "you are here" of the passenger map (owner spec 2026-11-18:
/// the golden symbol, pulsing smoothly without interruption).
class BouncingPin extends StatefulWidget {
  const BouncingPin({super.key});

  @override
  State<BouncingPin> createState() => _BouncingPinState();
}

class _BouncingPinState extends State<BouncingPin>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 950))
    ..repeat(reverse: true);
  late final Animation<double> _t =
      CurvedAnimation(parent: _c, curve: Curves.easeInOut);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final v = _t.value; // 0 = on the ground, 1 = top of the hop
        return Stack(
          alignment: Alignment.bottomCenter,
          children: [
            // Ground shadow: wider/darker on the ground, shrinks as it rises.
            Container(
              width: 24 - 8 * v,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30 - 0.13 * v),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Transform.translate(
                offset: Offset(0, -11 * v),
                child: Image.asset('assets/images/icon-pin.png', height: 42),
              ),
            ),
          ],
        );
      },
    );
  }
}
