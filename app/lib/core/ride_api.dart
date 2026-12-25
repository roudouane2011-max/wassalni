import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'api_client.dart';

/// One OSRM maneuver step: the turn instruction sits at [at], and
/// [distanceM] is the length of this step (to the next maneuver).
class RouteStep {
  final LatLng at;
  final String type;
  final String? modifier;
  final int? exit;
  final String name;
  final double distanceM;
  const RouteStep(this.at, this.type, this.modifier, this.exit, this.name, this.distanceM);
}

class RouteResult {
  final List<LatLng> points;
  final int distanceM;
  final int durationS;
  final bool approximate;
  final List<RouteStep> steps;
  RouteResult(this.points, this.distanceM, this.durationS, this.approximate,
      [this.steps = const []]);
}

/// Road route via the public OSRM demo server; falls back to a straight
/// line (haversine x 1.25, the server's own fallback) when it cannot be
/// reached. The fallback is flagged, never silent.
///
/// Route choice (owner complaint 2026-11-29: «اختيار الطريق الطويل مع
/// توفر طريق أقصر»): OSRM ranks its first route by DURATION, and in a
/// small town the fastest line often runs along the main roads - more
/// kilometres, and the fare is per-km. So we now ask for alternatives
/// and prefer a clearly SHORTER route when its time penalty is small
/// (at least 8% shorter, at most 25% and at most 120 s slower). The
/// chosen route's distance is what gets priced and sent to the server,
/// so display, quote and charge all stay on the same line.
Future<RouteResult> fetchRoute(LatLng from, LatLng to) async {
  try {
    final uri = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson&steps=true&alternatives=3',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final routes = json['routes'] as List;
      if (routes.isNotEmpty) {
        var route = routes[0] as Map<String, dynamic>;
        final fastDist = (route['distance'] as num).toDouble();
        final fastDur = (route['duration'] as num).toDouble();
        for (final alt in routes.skip(1)) {
          final a = alt as Map<String, dynamic>;
          final aDist = (a['distance'] as num).toDouble();
          final aDur = (a['duration'] as num).toDouble();
          final shorter = aDist <= fastDist * 0.92;
          final penaltyOk =
              aDur <= fastDur * 1.25 && aDur - fastDur <= 120;
          if (shorter && penaltyOk && aDist < (route['distance'] as num).toDouble()) {
            route = a;
          }
        }
        final coords = (route['geometry']['coordinates'] as List)
            .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
            .toList();
        final steps = <RouteStep>[];
        try {
          final legs = route['legs'] as List;
          if (legs.isNotEmpty) {
            for (final s in (legs[0]['steps'] as List)) {
              final m = s['maneuver'] as Map<String, dynamic>;
              final loc = m['location'] as List;
              steps.add(RouteStep(
                LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
                (m['type'] ?? '').toString(),
                m['modifier']?.toString(),
                (m['exit'] as num?)?.toInt(),
                (s['name'] ?? '').toString(),
                (s['distance'] as num).toDouble(),
              ));
            }
          }
        } catch (_) {
          // steps are an enhancement; the line alone still navigates
        }
        return RouteResult(coords, (route['distance'] as num).round(),
            (route['duration'] as num).round(), false, steps);
      }
    }
  } catch (_) {
    // fall through to the straight-line estimate
  }
  final straight = _haversineM(from, to);
  final distM = (straight * 1.25).round();
  // ~30 km/h urban estimate for the fallback duration.
  return RouteResult([from, to], distM, (distM / 8.33).round(), true);
}

double _haversineM(LatLng a, LatLng b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.latitude - a.latitude);
  final dLng = rad(b.longitude - a.longitude);
  final s = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(a.latitude)) *
          math.cos(rad(b.latitude)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(s));
}

/// Display-quote pricing, fed from GET /me/config at home load so the
/// estimate follows the admin panel (owner, 2026-11-20: the panel set
/// 200 DZD / 10% while a hard-coded copy here still showed 150). The
/// fallbacks below are the current panel values; the server's snapshot
/// at creation stays authoritative for the actual charge.
int quoteOpeningCentimes = 20000;
int quotePerKmCentimes = 6000;
int quoteApproachFeeCentimes = 5000;
String? quoteSurgeName;
int quoteSurgePercent = 0;

void setQuotePricing(Map<String, dynamic> pricing) {
  final opening = (pricing['opening_centimes'] as num?)?.toInt() ??
      (pricing['min_fare_centimes'] as num?)?.toInt();
  final perKm = (pricing['per_km_centimes'] as num?)?.toInt();
  final approach = (pricing['approach_fee_centimes'] as num?)?.toInt();
  if (opening != null && opening > 0) quoteOpeningCentimes = opening;
  if (perKm != null && perKm > 0) quotePerKmCentimes = perKm;
  if (approach != null && approach >= 0) quoteApproachFeeCentimes = approach;
}

/// The currently active time-surge window from GET /me/config
/// (الزيادة الوقتية, 2026-11-23), so the display quote matches the
/// server's charge and the passenger sees the surcharge BEFORE
/// requesting, not after.
void setQuoteSurge(Map<String, dynamic>? active) {
  quoteSurgeName = active?['name_ar'] as String?;
  quoteSurgePercent = (active?['percent'] as num?)?.toInt() ?? 0;
}

/// Same quote formula as the server (display only; pricing v3,
/// 2026-11-23): opening + per-km x distance, plus the active surge
/// percent on that subtotal, plus the FLAT approach fee, rounded
/// up to the next 10 DZD. The result is the final price - it never
/// changes at acceptance.
int quoteCentimes(int distanceM) {
  var subtotal =
      quoteOpeningCentimes + (quotePerKmCentimes * distanceM / 1000).round();
  if (quoteSurgePercent > 0) {
    subtotal += (subtotal * quoteSurgePercent / 100).round();
  }
  subtotal += quoteApproachFeeCentimes;
  return (subtotal / 1000).ceil() * 1000;
}

String formatDzd(int centimes) {
  final dzd = centimes / 100;
  return dzd == dzd.roundToDouble()
      ? '${dzd.round()} دج'
      : '${dzd.toStringAsFixed(2)} دج';
}

// ---- ride endpoints ----
Future<Map<String, dynamic>> createRide({
  required LatLng pickup,
  required String pickupLabel,
  required LatLng dropoff,
  required String dropoffLabel,
  required int distanceM,
  String paymentMethod = 'cash',
  String? promoCode,
  int? pointsToUse,
  List<LatLng>? routePoints,
}) {
  return api.request('POST', '/rides', body: {
    'pickup': {'label': pickupLabel, 'lat': pickup.latitude, 'lng': pickup.longitude},
    'dropoff': {'label': dropoffLabel, 'lat': dropoff.latitude, 'lng': dropoff.longitude},
    'distance_m': distanceM,
    'payment_method': paymentMethod,
    if (promoCode != null && promoCode.isNotEmpty) 'promo_code': promoCode,
    if (pointsToUse != null && pointsToUse > 0) 'points_to_use': pointsToUse,
    if (routePoints != null && routePoints.length >= 2)
      'route_points': routePoints
          .take(200)
          .map((p) => [
                double.parse(p.latitude.toStringAsFixed(5)),
                double.parse(p.longitude.toStringAsFixed(5)),
              ])
          .toList(),
  });
}

Future<Map<String, dynamic>> validatePromo(String code, int totalCentimes) =>
    api.request('POST', '/promo/validate', body: {
      'code': code,
      'total_centimes': totalCentimes,
    });

Future<Map<String, dynamic>> getRide(int id) => api.request('GET', '/rides/$id');

/// The caller's currently-active ride, or null (server-first
/// session restore, owner fix 2026-11-29): restore asks the server
/// instead of trusting a locally cached ride id, whose single
/// fetch used to lose live rides on cold starts.
Future<Map<String, dynamic>?> fetchActiveRide({String? as}) async {
  final r = await api.request('GET', '/rides/active${as != null ? '?as=$as' : ''}');
  final ride = r['ride'];
  return ride is Map<String, dynamic> ? ride : null;
}

/// My rides as a passenger, newest first (menu: رحلاتي).
Future<List<dynamic>> myRides() async {
  final j = await api.request('GET', '/rides/mine');
  return (j['rides'] as List?) ?? const [];
}

/// Drivers online + available right now, with live positions
/// (passenger map while searching).
Future<List<dynamic>> fetchOnlineDrivers() async {
  final j = await api.request('GET', '/drivers/online');
  return (j['drivers'] as List?) ?? const [];
}

/// Tip the driver of a completed ride from the passenger wallet.
Future<Map<String, dynamic>> tipRide(int rideId, int amountCentimes) =>
    api.request('POST', '/rides/$rideId/tip',
        body: {'amountCentimes': amountCentimes});

Future<void> cancelRide(int id, String reason) =>
    api.request('POST', '/rides/$id/cancel', body: {'reason': reason});

Future<Map<String, dynamic>> transitionRide(int id, String to) =>
    api.request('POST', '/rides/$id/transition', body: {'to': to});

/// Complete a ride; the driver app attaches its recorded GPS [trail]
/// (simplified, capped) so the driven path is stored with the ride.
Future<Map<String, dynamic>> completeRide(int id, {List<LatLng>? trail}) =>
    api.request('POST', '/rides/$id/complete', body: {
      if (trail != null && trail.length >= 2)
        'trail': trail
            .take(500)
            .map((p) => [
                  double.parse(p.latitude.toStringAsFixed(5)),
                  double.parse(p.longitude.toStringAsFixed(5)),
                ])
            .toList(),
    });
