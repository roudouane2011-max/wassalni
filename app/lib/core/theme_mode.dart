import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ambience.dart';
import 'tokens.dart';

/// Day/night appearance (owner decision 2026-11-19): AUTO by the
/// clock - light surfaces by day, dark at night (19:00-06:00, the
/// same night window the map style uses) - with a MANUAL override
/// in the menus (المظهر). The choice persists across launches.
enum AppThemeMode { auto, light, dark }

final appThemeMode = ValueNotifier<AppThemeMode>(AppThemeMode.auto);
final appDark = ValueNotifier<bool>(false);

bool _autoDark() => phaseFor(DateTime.now()) == DayPhase.night;

void _recompute() {
  appDark.value = switch (appThemeMode.value) {
    AppThemeMode.light => false,
    AppThemeMode.dark => true,
    AppThemeMode.auto => _autoDark(),
  };
}

Future<void> initAppTheme() async {
  final p = await SharedPreferences.getInstance();
  final saved = p.getString('theme_mode');
  appThemeMode.value = AppThemeMode.values
      .firstWhere((m) => m.name == saved, orElse: () => AppThemeMode.auto);
  _recompute();
  Timer.periodic(const Duration(seconds: 60), (_) => _recompute());
}

Future<void> setAppThemeMode(AppThemeMode m) async {
  appThemeMode.value = m;
  _recompute();
  final p = await SharedPreferences.getInstance();
  await p.setString('theme_mode', m.name);
}

/// Adaptive surfaces: screens read background / card / text colours
/// from here, so one flip restyles the whole app. Brand and semantic
/// colours (gold, emerald, danger) never change with the mode.
class S {
  static bool get dark => appDark.value;
  static Color get bg => dark ? T.ink : T.neuBase;
  static Color get card => dark ? T.inkSoft : T.cardWhite;
  static Color get text => dark ? Colors.white : T.ink;
  static Color get muted =>
      dark ? const Color(0xFF9AA1AF) : T.textMuted;
  static Color get softText =>
      dark ? const Color(0xFFB9BEC9) : T.textMuted;
  static Color get field =>
      dark ? Colors.white.withValues(alpha: 0.07) : Colors.white;
  static Color get border => dark
      ? Colors.white.withValues(alpha: 0.16)
      : const Color(0xFFD8DCE6);
  static Color get error =>
      dark ? const Color(0xFFFF8A80) : T.danger;
  static Color get glass => dark
      ? T.ink.withValues(alpha: 0.88)
      : Colors.white.withValues(alpha: 0.78);
  // Menu glass (owner-approved model 2026-11-30): LIGHTER than the
  // sheet glass - about 40% darkening over the map with an 18px
  // backdrop blur, so streets and POIs stay visible underneath.
  static Color get menuGlass => dark
      ? T.ink.withValues(alpha: 0.46)
      // Model ج (owner pick, 2026-11-30): light transparent white —
      // the map stays clearly visible through the menu panel.
      : Colors.white.withValues(alpha: 0.62);
  // Floating-button glass gradient stops (light neumorphism: a
  // lighter top, a deeper bottom, over a 10px backdrop blur).
  static Color get floatHi => dark
      ? const Color(0xFF262D44).withValues(alpha: 0.78)
      : Colors.white.withValues(alpha: 0.85);
  static Color get floatLo => dark
      ? const Color(0xFF0D1118).withValues(alpha: 0.85)
      : Colors.white.withValues(alpha: 0.60);
  // Inner-page card glass: a translucent lift over the page
  // background with the shared soft shadows.
  static Color get cardGlass => dark
      ? Colors.white.withValues(alpha: 0.055)
      : Colors.white.withValues(alpha: 0.65);
  // Deliberate dark hero cards (balance / active plan / WhatsApp):
  // ink on the light page, a lifted surface on the dark page.
  static Color get hero => dark ? T.inkSoft : T.ink;
  static List<BoxShadow> get shadow => dark
      ? const [
          BoxShadow(
              color: Color(0xFF0A0B0E), offset: Offset(6, 6), blurRadius: 14),
          BoxShadow(
              color: Color(0xFF2C3038), offset: Offset(-6, -6), blurRadius: 14),
        ]
      : T.neuShadow;
}

/// The المظهر sheet (automatic / day / night) - used by both menus.
Future<void> showAppearanceSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: S.card,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) {
      Widget row(AppThemeMode m, String label, IconData icon) {
        final sel = appThemeMode.value == m;
        return ListTile(
          leading: Icon(icon, color: sel ? T.goldDeep : S.muted),
          title: Text(label,
              style: TextStyle(
                  color: S.text,
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w600)),
          trailing:
              sel ? const Icon(Icons.check_circle, color: T.goldDeep) : null,
          onTap: () async {
            await setAppThemeMode(m);
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Text('المظهر',
                style: TextStyle(
                    color: S.text, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            row(AppThemeMode.auto, 'تلقائي بالساعة (ليلي 19:00–06:00)',
                Icons.brightness_auto),
            row(AppThemeMode.light, 'نهاري دائماً', Icons.light_mode),
            row(AppThemeMode.dark, 'ليلي دائماً', Icons.dark_mode),
            const SizedBox(height: 10),
          ],
        ),
      );
    },
  );
}
