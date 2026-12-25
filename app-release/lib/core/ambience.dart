import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// Living-app ambience: the app breathes with El Menia's real sky.
// - Day phase from the clock (dawn / day / dusk / night) drives the map
//   tint, street lights, greeting and sky icon.
// - Weather from Open-Meteo (free, no key) for El Menia; any failure
//   falls back to phase-only ambience - never an error on screen.

enum DayPhase { dawn, day, dusk, night }

enum WeatherKind { unknown, clear, partlyCloudy, cloudy, fog, rain, storm }

DayPhase phaseFor(DateTime t) {
  final h = t.hour + t.minute / 60.0;
  if (h >= 6.0 && h < 8.0) return DayPhase.dawn;
  if (h >= 8.0 && h < 17.0) return DayPhase.day;
  if (h >= 17.0 && h < 19.0) return DayPhase.dusk;
  return DayPhase.night;
}

String greetingFor(DayPhase p) => switch (p) {
      DayPhase.dawn || DayPhase.day => 'صباح الخير',
      DayPhase.dusk || DayPhase.night => 'مساء الخير',
    };

IconData phaseIcon(DayPhase p) => switch (p) {
      DayPhase.dawn => Icons.wb_twilight,
      DayPhase.day => Icons.wb_sunny,
      DayPhase.dusk => Icons.wb_twilight,
      DayPhase.night => Icons.nightlight_round,
    };

Color phaseIconColor(DayPhase p) => switch (p) {
      DayPhase.dawn => const Color(0xFFE8873A),
      DayPhase.day => const Color(0xFFD99A00),
      DayPhase.dusk => const Color(0xFFD96C2C),
      DayPhase.night => const Color(0xFF5B7DB1),
    };

/// Colour matrix per phase, applied to the map only (ColorFiltered).
List<double> tintFor(DayPhase p) => switch (p) {
      DayPhase.day => const [
          1.04, 0, 0, 0, 4, //
          0, 1.02, 0, 0, 2,
          0, 0, 0.98, 0, 0,
          0, 0, 0, 1, 0,
        ],
      DayPhase.dawn => const [
          1.07, 0, 0, 0, 12, //
          0, 0.99, 0, 0, 5,
          0, 0, 0.90, 0, 2,
          0, 0, 0, 1, 0,
        ],
      DayPhase.dusk => const [
          1.09, 0, 0, 0, 14, //
          0, 0.94, 0, 0, 2,
          0, 0, 0.80, 0, -6,
          0, 0, 0, 1, 0,
        ],
      DayPhase.night => const [
          0.42, 0, 0, 0, 8, //
          0, 0.50, 0, 0, 16,
          0, 0, 0.78, 0, 48,
          0, 0, 0, 1, 0,
        ],
    };

WeatherKind weatherFromCode(int code) {
  if (code == 0) return WeatherKind.clear;
  if (code == 1 || code == 2) return WeatherKind.partlyCloudy;
  if (code == 3 || code == 71 || code == 73 || code == 75 || code == 77) {
    return WeatherKind.cloudy;
  }
  if (code == 45 || code == 48) return WeatherKind.fog;
  if (code == 95 || code == 96 || code == 99) return WeatherKind.storm;
  return WeatherKind.rain; // drizzle / rain / showers / snow showers
}

String weatherLabelAr(WeatherKind w) => switch (w) {
      WeatherKind.clear => 'مشمس',
      WeatherKind.partlyCloudy => 'غائم جزئياً',
      WeatherKind.cloudy => 'غائم',
      WeatherKind.fog => 'ضباب',
      WeatherKind.rain => 'مطر',
      WeatherKind.storm => 'عاصفة',
      WeatherKind.unknown => '',
    };

IconData weatherIcon(WeatherKind w) => switch (w) {
      WeatherKind.clear => Icons.wb_sunny,
      WeatherKind.partlyCloudy => Icons.wb_cloudy,
      WeatherKind.cloudy => Icons.cloud,
      WeatherKind.fog => Icons.cloud,
      WeatherKind.rain => Icons.grain,
      WeatherKind.storm => Icons.thunderstorm,
      WeatherKind.unknown => Icons.wb_sunny,
    };

class WeatherNow {
  final WeatherKind kind;
  final double tempC;
  final double feelsC;
  final double windKmh;
  final int humidity;
  const WeatherNow(
      this.kind, this.tempC, this.feelsC, this.windKmh, this.humidity);
}

/// El Menia current weather via Open-Meteo. Null on any failure.
Future<WeatherNow?> fetchWeather() async {
  try {
    final uri = Uri.parse(
      'https://api.open-meteo.com/v1/forecast?latitude=30.5755&longitude=2.8833'
      '&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code&timezone=Africa%2FAlgiers',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final cur = body['current'] as Map<String, dynamic>?;
    if (cur == null) return null;
    return WeatherNow(
      weatherFromCode((cur['weather_code'] as num).toInt()),
      (cur['temperature_2m'] as num).toDouble(),
      (cur['apparent_temperature'] as num).toDouble(),
      (cur['wind_speed_10m'] as num).toDouble(),
      (cur['relative_humidity_2m'] as num).toInt(),
    );
  } catch (_) {
    return null;
  }
}

// Algerian Arabic calendar names for the ambience ticker.
const _weekdaysAr = [
  'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'
];
const _monthsAr = [
  'جانفي', 'فيفري', 'مارس', 'أفريل', 'ماي', 'جوان',
  'جويلية', 'أوت', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
];

String dateLabelAr(DateTime t) =>
    '${_weekdaysAr[t.weekday - 1]} ${t.day} ${_monthsAr[t.month - 1]}';

String timeLabel(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
