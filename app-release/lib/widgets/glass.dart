import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/theme_mode.dart';
import '../core/tokens.dart';

/// The floating-glass kit (owner-approved visual model, 2026-11-30):
/// circular buttons that float over the map, a lighter glass menu,
/// floating title pills on inner pages, and glass cards - one visual
/// language for the passenger AND driver surfaces and every inner
/// page. Light neumorphism throughout: a deep drop shadow separates
/// the element from what is under it, a lighter top gradient stop
/// reads as the top sheen, and a darker bottom stop as the inner
/// shade. Values come from the approved model: menu darkening ~40%
/// with an 18px backdrop blur; buttons blur 10px.
List<BoxShadow> get floatShadow => S.dark
    ? const [
        BoxShadow(
            color: Color(0x8C000000), blurRadius: 22, offset: Offset(0, 12)),
        BoxShadow(
            color: Color(0x59000000), blurRadius: 6, offset: Offset(0, 2)),
      ]
    : const [
        BoxShadow(
            color: Color(0x2E000000), blurRadius: 18, offset: Offset(0, 10)),
        BoxShadow(color: Color(0xFFC9CEDA), blurRadius: 12, offset: Offset(0, 4)),
      ];

BoxDecoration floatDeco({double radius = 999}) {
  return BoxDecoration(
    borderRadius: radius >= 999 ? null : BorderRadius.circular(radius),
    shape: radius >= 999 ? BoxShape.circle : BoxShape.rectangle,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [S.floatHi, S.floatLo],
    ),
    border: Border.all(
        color: S.dark
            ? Colors.white.withValues(alpha: 0.20)
            : const Color(0xFFD8DCE6)),
    boxShadow: floatShadow,
  );
}

/// A circular button that floats over the map / page: blurred glass
/// fill, light border, deep separation shadow.
class FloatBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const FloatBtn({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 50,
    this.iconSize = 21,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: floatDeco(),
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPressed,
              child: Icon(icon,
                  color: iconColor ?? S.text, size: iconSize),
            ),
          ),
        ),
      ),
    );
  }
}

/// The dropdown-menu glass: lighter than the sheet glass (owner:
/// "خفف الشفافية"), blur 18 behind it, a light border and a deep
/// shadow. Wrap the panel in ClipRRect + BackdropFilter(blur 18).
BoxDecoration menuGlassDeco({double radius = 22}) {
  return BoxDecoration(
    color: S.menuGlass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
        color: S.dark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0xFFD8DCE6)),
    boxShadow: const [
      BoxShadow(color: Color(0x73000000), blurRadius: 26, offset: Offset(0, 12)),
      BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 3)),
    ],
  );
}

/// Inner-page card glass: translucent lift + light border + the
/// shared soft (neumorphic) shadows.
BoxDecoration glassCardDeco({double radius = 20}) {
  return BoxDecoration(
    color: S.cardGlass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: S.border),
    boxShadow: S.shadow,
  );
}

/// A card with the glass treatment; drop-in for the prominent
/// surfaces of inner pages.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;

  const GlassCard({super.key, required this.child, this.padding, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: glassCardDeco(radius: radius),
      child: child,
    );
  }
}

/// The deliberate dark hero cards (wallet balance, earnings,
/// active plan): glass in dark mode like model frame ج; in light
/// mode they keep their ink identity, lifted by the float shadows
/// and a soft top-down sheen - their white/gold texts stay readable
/// in both modes.
BoxDecoration glassHeroDeco({double radius = 24}) {
  if (S.dark) return glassCardDeco(radius: radius);
  return BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [T.inkSoft, T.ink],
    ),
    borderRadius: BorderRadius.circular(radius),
    boxShadow: floatShadow,
  );
}

/// The floating header for inner pages (model frame ج): NO stretched
/// bar - a circular glass back button and the title inside a glass
/// pill, both floating over the page background. Drop-in replacement
/// for the uniform AppBar(...) the screens used before.
AppBar glassBar(BuildContext context, String title, {List<Widget>? actions}) {
  final canPop = Navigator.of(context).canPop();
  return AppBar(
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    leadingWidth: canPop ? 66 : 14,
    leading: canPop
        ? Padding(
            padding: const EdgeInsetsDirectional.only(start: 14, top: 5, bottom: 5),
            child: FloatBtn(
              icon: Icons.arrow_back,
              size: 46,
              iconSize: 20,
              onPressed: () => Navigator.of(context).pop(),
            ),
          )
        : const SizedBox.shrink(),
    title: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [S.floatHi, S.floatLo],
        ),
        border: Border.all(
            color: S.dark
                ? Colors.white.withValues(alpha: 0.18)
                : const Color(0xFFD8DCE6)),
        boxShadow: floatShadow,
      ),
      child: Text(title,
          style: TextStyle(
              color: S.text, fontSize: 16.5, fontWeight: FontWeight.w800)),
    ),
    actions: actions,
    iconTheme: IconThemeData(color: S.text),
  );
}

/// Recenter button, two states (owner-approved VIP model,
/// 2026-12-19): QUIET glass while the follow camera is engaged
/// (a gold icon alone marks a live orbit offset), PROMINENT gold
/// once the user has panned away and follow is paused - the
/// Google Maps Re-centre affordance from his RN49 video. Same
/// 46dp circle as the my-location FloatBtn it replaces while
/// features.map_orbit is on, so the map furniture never moves.
class RecenterBtn extends StatelessWidget {
  /// Follow paused by a user pan: prominent gold state.
  final bool paused;

  /// Follow engaged but an orbit offset is live: gold icon.
  final bool orbitActive;
  final VoidCallback? onPressed;
  const RecenterBtn({
    super.key,
    required this.paused,
    this.orbitActive = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    if (!paused) {
      return FloatBtn(
        icon: Icons.my_location,
        size: 46,
        iconSize: 20,
        iconColor: orbitActive ? T.goldDeep : null,
        onPressed: onPressed,
      );
    }
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: T.goldGradient,
        border: Border.all(color: T.goldDeep, width: 1.2),
        boxShadow: floatShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: const Icon(Icons.my_location, color: T.ink, size: 21),
        ),
      ),
    );
  }
}
