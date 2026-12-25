import 'dart:math';

// Prayer times for El Menia, computed locally on the phone (solar
// astronomy - no network, no server). Algerian ministry convention:
// Fajr with the sun 18° below the horizon, Isha at 17°, Asr at shadow
// factor 1 (Maliki). Precision is a minute or two; the city page
// presents the times as guidance, not as an official calendar.

const double _lat = 30.5755;
const double _lng = 2.8833;
const double _tzHours = 1.0; // Africa/Algiers - no DST.

double _dtr(double d) => d * pi / 180;
double _rtd(double r) => r * 180 / pi;
double _fix360(double a) {
  a = a % 360;
  return a < 0 ? a + 360 : a;
}

double _fix24(double h) {
  h = h % 24;
  return h < 0 ? h + 24 : h;
}

double _julian(int y, int m, int d) {
  var yy = y;
  var mm = m;
  if (mm <= 2) {
    yy -= 1;
    mm += 12;
  }
  final a = yy ~/ 100;
  final b = 2 - a + a ~/ 4;
  return (365.25 * (yy + 4716)).floorToDouble() +
      (30.6001 * (mm + 1)).floorToDouble() +
      d +
      b -
      1524.5;
}

/// [declination degrees, equation of time in hours] for a julian day.
List<double> _sunPosition(double jd) {
  final d = jd - 2451545.0;
  final g = _fix360(357.529 + 0.98560028 * d);
  final q = _fix360(280.459 + 0.98564736 * d);
  final l = _fix360(q + 1.915 * sin(_dtr(g)) + 0.020 * sin(_dtr(2 * g)));
  final e = 23.439 - 0.00000036 * d;
  final ra = _fix24(_rtd(atan2(cos(_dtr(e)) * sin(_dtr(l)), cos(_dtr(l)))) / 15);
  final decl = _rtd(asin(sin(_dtr(e)) * sin(_dtr(l))));
  return [decl, q / 15 - ra];
}

double _hourAngleHours(double jd, double decl, double cosH) =>
    _rtd(acos(cosH.clamp(-1.0, 1.0))) / 15;

/// Clock time (fractional hours) when the sun is [depression] degrees
/// below the horizon, before noon when [before] is true.
double _depressionTime(double jd, double depression, bool before) {
  final sp = _sunPosition(jd);
  final decl = sp[0];
  final cosH = (sin(_dtr(-depression)) - sin(_dtr(_lat)) * sin(_dtr(decl))) /
      (cos(_dtr(_lat)) * cos(_dtr(decl)));
  final h = _hourAngleHours(jd, decl, cosH);
  final mid = 12 - sp[1];
  return before ? mid - h : mid + h;
}

double _asrTime(double jd, int factor) {
  final sp = _sunPosition(jd);
  final decl = sp[0];
  final altitude =
      _rtd(atan(1 / (factor + tan(_dtr((_lat - decl).abs())))));
  final cosH = (sin(_dtr(altitude)) - sin(_dtr(_lat)) * sin(_dtr(decl))) /
      (cos(_dtr(_lat)) * cos(_dtr(decl)));
  return (12 - sp[1]) + _hourAngleHours(jd, decl, cosH);
}

class PrayerTime {
  final String nameAr;
  final DateTime at;
  const PrayerTime(this.nameAr, this.at);
}

/// The six times of [day] (local Africa/Algiers clock).
List<PrayerTime> prayerTimesFor(DateTime day) {
  final jd = _julian(day.year, day.month, day.day) - _lng / (15 * 24);
  final base = DateTime(day.year, day.month, day.day);
  DateTime at(double solarHours) {
    final clock = _fix24(solarHours + _tzHours - _lng / 15);
    return base.add(Duration(minutes: (clock * 60).round()));
  }

  return [
    PrayerTime('الفجر', at(_depressionTime(jd, 18, true))),
    PrayerTime('الشروق', at(_depressionTime(jd, 0.833, true))),
    PrayerTime('الظهر', at(12 - _sunPosition(jd)[1])),
    PrayerTime('العصر', at(_asrTime(jd, 1))),
    PrayerTime('المغرب', at(_depressionTime(jd, 0.833, false))),
    PrayerTime('العشاء', at(_depressionTime(jd, 17, false))),
  ];
}

/// The next prayer from [now]: today's remaining one, else tomorrow's
/// Fajr. Sunrise is skipped - it ends Fajr, it is not a prayer call.
PrayerTime nextPrayer(DateTime now) {
  final todays = prayerTimesFor(now)
      .where((p) => p.nameAr != 'الشروق')
      .toList();
  for (final p in todays) {
    if (p.at.isAfter(now)) return p;
  }
  final tomorrow = prayerTimesFor(now.add(const Duration(days: 1)));
  return tomorrow.first; // Fajr
}
