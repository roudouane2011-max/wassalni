import 'package:flutter/material.dart';

/// Splash (owner-approved reference, 2026-11-18; video adopted
/// 2026-11-29): the full brand composition - gold W with the white
/// road and pin, the yellow sedan, WASSALNI58 - on pure black.
/// Since 2026-11-29 the ident plays as his 3-second video (shipped
/// as an animated WebP: no player plugin, no codec risk) over the
/// static composition, which stays underneath so there is never a
/// black wait. Cold start only; a tap skips to the app. The parent
/// gate owns the timing (3 s, or the tap).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.onSkip});

  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSkip,
        child: const SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: AssetImage('assets/images/splash-brand.jpg'),
                fit: BoxFit.contain,
              ),
              Image(
                image: AssetImage('assets/images/splash-ident.webp'),
                fit: BoxFit.contain,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
