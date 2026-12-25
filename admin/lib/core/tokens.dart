import 'package:flutter/material.dart';

// Approved V2 design tokens (model sets 1-5, 2026-11-18): Cairo font,
// black & gold brand, neu light surfaces, glass over dark, clay assets.
class T {
  static const gold = Color(0xFFF7B500);
  static const goldLight = Color(0xFFFFCE3D);
  static const goldDeep = Color(0xFFD99A00);
  static const ink = Color(0xFF14171C);
  static const inkSoft = Color(0xFF23272F);
  static const neuBase = Color(0xFFE9ECF1);
  static const cardWhite = Color(0xFFFFFFFF);
  static const textMuted = Color(0xFF6B7280);
  static const emerald = Color(0xFF10B981);
  static const emeraldLight = Color(0xFF34D399);
  static const emeraldDeep = Color(0xFF047857);
  static const danger = Color(0xFFE5484D);
  static const success = Color(0xFF00C853);

  static const goldGradient = LinearGradient(
    colors: [goldLight, goldDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const neuShadow = [
    BoxShadow(color: Color(0xFFC9CEDA), offset: Offset(6, 6), blurRadius: 14),
    BoxShadow(color: Color(0xFFFFFFFF), offset: Offset(-6, -6), blurRadius: 14),
  ];

  static ThemeData theme({bool dark = false}) {
    return ThemeData(
      fontFamily: 'Cairo',
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: dark ? ink : neuBase,
      colorScheme: ColorScheme.fromSeed(
          seedColor: gold,
          primary: gold,
          brightness: dark ? Brightness.dark : Brightness.light),
      useMaterial3: true,
    );
  }
}
