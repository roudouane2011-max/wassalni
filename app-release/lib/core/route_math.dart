import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Polyline geometry shared by the passenger and driver maps:
/// projecting a GPS point onto a route line gives the snapped
/// on-road position (the car rides the street, not the rooftops),
/// the distance travelled along the route (live ETA + turn banner),
/// and the off-route distance (instant reroute when a driver
/// leaves the corridor).

class RouteProjection {
  final LatLng point; // closest point on the polyline
  final double distAlongM; // metres from the route start to that point
  final double offRouteM; // metres from the GPS point to the line
  final int segIndex;
  const RouteProjection(this.point, this.distAlongM, this.offRouteM, this.segIndex);
}

/// The point [meters] away from [a] along [bearingDeg] (0 = north,
/// clockwise) - used to push the navigation camera target ahead of
/// the car so the car sits in the lower third of the screen.
LatLng destinationPoint(LatLng a, double bearingDeg, double meters) {
  const r = 6371000.0;
  final d = meters / r;
  final br = bearingDeg * math.pi / 180;
  final lat1 = a.latitude * math.pi / 180;
  final lng1 = a.longitude * math.pi / 180;
  final lat2 = math.asin(math.sin(lat1) * math.cos(d) +
      math.cos(lat1) * math.sin(d) * math.cos(br));
  final lng2 = lng1 +
      math.atan2(math.sin(br) * math.sin(d) * math.cos(lat1),
          math.cos(d) - math.sin(lat1) * math.sin(lat2));
  return LatLng(lat2 * 180 / math.pi, lng2 * 180 / math.pi);
}

double haversineM(LatLng a, LatLng b) {
  const r = 6371000.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final s = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(a.latitude * math.pi / 180) *
          math.cos(b.latitude * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(s));
}

RouteProjection projectOnRoute(List<LatLng> route, LatLng p) {
  if (route.isEmpty) return RouteProjection(p, 0, 0, 0);
  if (route.length == 1) {
    return RouteProjection(route.first, 0, haversineM(route.first, p), 0);
  }
  // Flat-earth frame around p (accurate at city scale).
  final cosLat = math.cos(p.latitude * math.pi / 180);
  double x(LatLng q) => (q.longitude - p.longitude) * 111320.0 * cosLat;
  double y(LatLng q) => (q.latitude - p.latitude) * 110540.0;
  var bestPoint = route.first;
  var bestAlong = 0.0;
  var bestOff = double.infinity;
  var bestSeg = 0;
  var along = 0.0;
  for (var i = 0; i + 1 < route.length; i++) {
    final a = route[i];
    final b = route[i + 1];
    final ax = x(a), ay = y(a);
    final dx = x(b) - ax, dy = y(b) - ay;
    final len2 = dx * dx + dy * dy;
    var t = 0.0;
    if (len2 > 0) {
      // p is the frame origin: project (p - a) onto (b - a)
      t = (-(ax * dx + ay * dy)) / len2;
      if (t < 0) t = 0;
      if (t > 1) t = 1;
    }
    final px = ax + dx * t;
    final py = ay + dy * t;
    final off = math.sqrt(px * px + py * py);
    final segLen = haversineM(a, b);
    if (off < bestOff) {
      bestOff = off;
      bestAlong = along + segLen * t;
      bestSeg = i;
      bestPoint = LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
    }
    along += segLen;
  }
  return RouteProjection(bestPoint, bestAlong, bestOff, bestSeg);
}

/// The point [meters] along [route] from its start (clamped to
/// the route's ends) - the dead-reckoning / look-ahead walker.
LatLng pointAtDistance(List<LatLng> route, double meters) {
  if (route.isEmpty) return const LatLng(0, 0);
  if (route.length == 1 || meters <= 0) return route.first;
  var left = meters;
  for (var i = 0; i + 1 < route.length; i++) {
    final seg = haversineM(route[i], route[i + 1]);
    if (seg <= 0) continue;
    if (left <= seg) {
      final t = left / seg;
      return LatLng(
        route[i].latitude + (route[i + 1].latitude - route[i].latitude) * t,
        route[i].longitude +
            (route[i + 1].longitude - route[i].longitude) * t,
      );
    }
    left -= seg;
  }
  return route.last;
}

/// Compass bearing from [a] to [b] in degrees (0 = north).
double bearingDeg(LatLng a, LatLng b) {
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final y = math.sin(dLng) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
  var brg = math.atan2(y, x) * 180 / math.pi;
  if (brg < 0) brg += 360;
  return brg;
}

/// The route's direction at [meters] along it (tangent over the
/// next metres) - the stable camera bearing while navigating.
double bearingAtDistance(List<LatLng> route, double meters) {
  final a = pointAtDistance(route, meters);
  final b = pointAtDistance(route, meters + 15);
  return bearingDeg(a, b);
}
