import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'route_math.dart';

/// Shared math for the Stage-B map pack (owner board decision,
/// 2026-12-19, behind features.map_orbit): free orbit around the
/// car, pause-on-pan + recenter, wider speed zoom, multi-angle
/// VIP car. The camera engines themselves are untouched - this
/// file only computes the offsets the orbit layer adds on top.

/// Shortest signed arc from [from] to [to] in degrees, (-180, 180].
double arcDelta(double from, double to) {
  var d = (to - from) % 360;
  if (d > 180) d -= 360;
  if (d < -180) d += 360;
  return d;
}

double norm360(double b) {
  final r = b % 360;
  return r < 0 ? r + 360 : r;
}

/// The user's camera offset relative to the follow camera's
/// desired state, captured when a two-finger rotate / tilt /
/// pinch gesture ends around the car. It persists during follow
/// (the Google Maps behaviour in the owner's RN49 video) until
/// the recenter button resets it.
class OrbitOffset {
  double bearing = 0; // degrees added to the travel heading
  double tilt = 0; // degrees added to the desired tilt
  double zoom = 0; // levels added to the desired zoom

  bool get active =>
      bearing.abs() > 1 || tilt.abs() > 1 || zoom.abs() > 0.05;

  void reset() {
    bearing = 0;
    tilt = 0;
    zoom = 0;
  }
}

/// Wider speed-based zoom (Stage B): the old ride follow floored
/// at 16.8 even at highway speed, so the road ahead was cropped.
/// The curve keeps today's close view in town and opens up with
/// speed - at the video's ~110 km/h it lands near 16.1.
/// [still] is the caller's standstill calm state.
double orbitSpeedZoom(double speedMps, {required bool still}) {
  if (still) return 17.6;
  final z = 17.6 - math.max(0.0, speedMps - 6) * 0.06;
  return z.clamp(15.0, 17.6).toDouble();
}

/// Which of the twelve VIP-car frames the camera sees, from the
/// relative bearing (car heading minus camera bearing): frame 0 =
/// camera behind the car (rear), frame 3 = car heading
/// screen-right (side), frame 6 = car coming toward the camera
/// (front), frame 9 = heading screen-left. Frames sit every 30
/// degrees (owner field verdict on 553's four 90-degree faces:
/// beautiful but flat - the sprite jumped instead of turning).
/// The nearest frame wins, with 3 degrees of hysteresis past a
/// sector border so the sprite cannot flicker while the heading
/// eases across it.
int carFrameFor(double relBearing, int current) {
  final rel = norm360(relBearing);
  if (arcDelta(current * 30.0, rel).abs() <= 18) return current;
  return (rel / 30).round() % 12;
}

/// Gesture classification at camera idle: how far the camera
/// target moved DURING the gesture beyond the car's own movement
/// over the same span. A rotate/tilt/pinch around the car keeps
/// the target glued to it (delta near zero); a pan drags the
/// target away from the car. Above [panThresholdM] the gesture
/// was a pan and follow pauses; below it, it was an orbit.
const double panThresholdM = 50;

double gesturePanDeltaM({
  required LatLng startTarget,
  required LatLng endTarget,
  required LatLng startCar,
  required LatLng endCar,
}) {
  // Where the target would sit if it had ridden with the car.
  final carBearing = bearingDeg(startCar, endCar);
  final carMoved = haversineM(startCar, endCar);
  final ridden = destinationPoint(startTarget, carBearing, carMoved);
  return haversineM(ridden, endTarget);
}

/// Passenger forward offset (Stage B): the camera target sits
/// ahead of the car along the CAMERA bearing so the car renders
/// in the lower third with the road ahead open, like the video.
/// Driver side never uses this - his car stays pinned at the
/// exact screen centre (owner order, 2026-11-23).
LatLng forwardOffsetTarget({
  required LatLng car,
  required double camBearing,
  required double zoom,
  required double tilt,
  required double screenHeightDp,
}) {
  // Ground metres per screen dp at this zoom/latitude, stretched
  // by the tilt foreshortening of the ground plane.
  final mpp = 156543.03392 *
      math.cos(car.latitude * math.pi / 180) /
      math.pow(2, zoom);
  final tiltRad = tilt.clamp(0, 60) * math.pi / 180;
  final groundHeight = screenHeightDp * mpp / math.cos(tiltRad);
  // Car at 2/3 height instead of 1/2: shift the target ahead by
  // the difference, 1/6 of the visible ground height.
  return destinationPoint(car, camBearing, groundHeight / 6);
}
