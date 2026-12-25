import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;

/// Unified marker scaling (owner-approved 2026-11-19, after the
/// zoom-scaling research report): ONE rule for every marker on both
/// maps — scale = 2^(0.3 × (zoom − 15.5)), clamped per marker kind.
/// Google keeps markers screen-constant and ground-true scaling
/// would shrink a real car to ~1.5 px at the working zoom, so 0.3
/// is the hybrid middle; the clamps keep markers sane at extremes.
const double kRefZoom = 15.5;

double markerScale(double zoom) =>
    math.pow(2, 0.3 * (zoom - kRefZoom)).toDouble();

/// Quantize a scale to 0.05 steps so bitmap sets stay few + cached.
double quantScale(double s) => (s / 0.05).round() * 0.05;

double pinScaleFor(double zoom) =>
    // Top clamp tightened 1.9 -> 1.25 (owner, 2026-11-19: at ride
    // request the quote camera fit zooms in hard and the pin
    // ballooned). The pin may shrink when zooming out, but it grows
    // at most +25% above its reference size, ever.
    quantScale(markerScale(zoom).clamp(0.55, 1.25).toDouble());

/// Live (assigned) car body height in dp for a zoom: ref 104.
double liveCarHFor(double zoom) =>
    quantScale((104 * markerScale(zoom)).clamp(56, 120).toDouble());

/// Other online drivers' cars: ref 64, band 40–84.
double greyCarHFor(double zoom) =>
    quantScale((64 * markerScale(zoom)).clamp(40, 84).toDouble());

/// The driver's own car on his map: ref 92, band 56–120.
double ownCarHFor(double zoom) =>
    quantScale((92 * markerScale(zoom)).clamp(56, 120).toDouble());

/// Bitmap icons for Google Maps markers, rendered at runtime from the
/// approved clay assets (Google markers are bitmaps, not widgets - so
/// the bouncing pin is pre-rendered as animation frames and cycled).

Future<ui.Image> _loadAssetImage(String path) async {
  final data = await rootBundle.load(path);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  return frame.image;
}

/// Rendered at 3x and declared with imagePixelRatio so edges stay
/// smooth on high-density screens (owner: the pin's edges looked cut).
const double _pr = 3.0;

Future<gmaps.BitmapDescriptor> _toDescriptor(
    void Function(ui.Canvas) draw, double w, double h,
    {double pr = _pr}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.scale(pr);
  draw(canvas);
  final pic = recorder.endRecording();
  final img = await pic.toImage((w * pr).ceil(), (h * pr).ceil());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return gmaps.BitmapDescriptor.bytes(bytes!.buffer.asUint8List(),
      imagePixelRatio: pr, width: w, height: h);
}

Paint _hqPaint() => Paint()..filterQuality = FilterQuality.high;

/// The map pin after the Dribbble "Map Pin Jump" reference the owner
/// picked (2026-11-18): a FLAT coral-red teardrop (#ED5664) with a
/// large clean white hole, no gradient, no outline - and a JUMP
/// cycle with squash & stretch instead of a plain bounce: rest pause
/// on the ground, anticipatory stretch, ease-out rise (stretched
/// tall/narrow), brief hang, gravity fall, squash on landing. The
/// ground shadow is a flat grey-blue ellipse that shrinks ~23% and
/// fades at the jump's peak. 21 frames x 60 ms = ~1.26 s per cycle.
/// [scale] grows/shrinks with the map zoom.
Future<List<gmaps.BitmapDescriptor>> bouncingPinFrames(
    {int frames = 21, double scale = 1}) async {
  final w = 76.0 * scale, h = 108.0 * scale;
  final pinW = 46.0 * scale;
  final pinH = 62.0 * scale; // reference ratio ~1.35:1
  final maxLift = 13.0 * scale; // ~21% of the pin height
  final groundY = h - 5.0 * scale;
  // Keyframed timeline: (lift01, scaleX, scaleY) per frame.
  final keys = <List<double>>[
    for (var i = 0; i < 8; i++) [0, 1, 1], // rest pause
    [0, 0.97, 1.04], [0, 0.95, 1.06], // anticipation stretch
    [0.18, 0.93, 1.08], [0.45, 0.90, 1.10], [0.72, 0.90, 1.10],
    [0.90, 0.94, 1.06], [1, 0.97, 1.04], // rise, ease-out
    [1, 0.98, 1.03], [1, 0.98, 1.03], // hang
    [0.82, 0.99, 1.02], [0.45, 0.99, 1.02], [0.10, 1.0, 1.01], // fall
    [0, 1.06, 0.94], // landing squash
  ];
  final out = <gmaps.BitmapDescriptor>[];
  for (final k in keys) {
    final lift = maxLift * k[0];
    final sx = k[1], sy = k[2];
    out.add(await _toDescriptor((canvas) {
      // ground shadow: flat grey-blue, shrinks/fades with height
      final shW = 32.0 * scale * (1 - 0.23 * k[0]);
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w / 2, groundY),
            width: shW,
            height: 7 * scale),
        Paint()
          ..color = const Color(0xFF657080)
              .withValues(alpha: 0.50 - 0.20 * k[0]),
      );
      // teardrop: circle head + tapering tip, scaled around the tip
      final cx = w / 2;
      final pw = pinW * sx, ph = pinH * sy;
      final tipY = groundY - lift;
      final top = tipY - ph;
      final r = pw / 2;
      final cy = top + r;
      final body = Paint()..color = const Color(0xFFED5664);
      canvas.drawPath(
          Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
          body);
      final tip = Path()
        ..moveTo(cx - r * 0.78, cy + r * 0.55)
        ..quadraticBezierTo(cx, cy + r * 0.95, cx + r * 0.78, cy + r * 0.55)
        ..lineTo(cx, tipY)
        ..close();
      canvas.drawPath(tip, body);
      // the big clean white hole (half the pin width)
      canvas.drawCircle(Offset(cx, cy), r * 0.52, Paint()..color = Colors.white);
    }, w, h, pr: 1.5)); // lighter sets: many zoom steps are kept cached
  }
  return out;
}

/// Top-view car for map markers (gold = assigned driver, grey = other
/// online drivers). [h] is the on-screen height in dp — callers pass
/// the unified-policy height for the current zoom.
Future<gmaps.BitmapDescriptor> carMarkerIcon(
    [String asset = 'assets/images/car-marker-gold.png',
    double h = 92.0]) async {
  final car = await _loadAssetImage(asset);
  final w = h * car.width / car.height;
  return _toDescriptor((canvas) {
    canvas.drawImageRect(
        car,
        Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
        Rect.fromLTWH(0, 0, w, h),
        _hqPaint());
  }, w, h);
}

/// The driver's own car while NAVIGATING (Google-pattern, owner
/// 2026-11-20): a rear three-quarter clay sprite that stands
/// upright on screen - in bearing-up follow the world rotates
/// around the car, so the sprite never needs to spin, exactly like
/// Google Maps' 3D car. A soft ground shadow is baked under it.
/// The canvas ground point (under the car's middle) sits at
/// (0.5, 0.82) - callers anchor the marker there.
Future<gmaps.BitmapDescriptor> navCarIcon({double h = 118.0}) async {
  final car = await _loadAssetImage('assets/images/car-nav-34.png');
  final w = h * car.width / car.height;
  final pad = h * 0.16; // shadow room under the car
  final totalH = h + pad;
  return _toDescriptor((canvas) {
    // soft ground shadow (flat ellipse under the car)
    canvas.save();
    canvas.translate(w / 2, h * 0.90);
    canvas.scale(1.0, 0.30);
    canvas.drawCircle(
        Offset.zero,
        w * 0.42,
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, w * 0.42, [
            Colors.black.withValues(alpha: 0.32),
            Colors.black.withValues(alpha: 0),
          ]));
    canvas.restore();
    canvas.drawImageRect(
        car,
        Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
        Rect.fromLTWH(0, 0, w, h),
        _hqPaint());
  }, w, totalH);
}

/// The approved gold morph-set car as an IN-ENGINE map marker
/// (owner's engine-puck order, 2026-11-21): frame 0 (pure top
/// view) in EVERY state - the 3D rear frame was deleted by the
/// owner the same day («نبقي على الشكل الموجود حاليا»). The
/// shared morph canvas is drawn whole; callers anchor at the
/// car's centre (0.5, 0.5) and rotate it flat in the map.
Future<gmaps.BitmapDescriptor> morphCarIcon(String asset, double w) async {
  final car = await _loadAssetImage(asset);
  final h = w * car.height / car.width;
  return _toDescriptor((canvas) {
    canvas.drawImageRect(
        car,
        Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
        Rect.fromLTWH(0, 0, w, h),
        _hqPaint());
  }, w, h);
}

/// The morph puck WITH the night headlight beams the passenger
/// side already shows on the driver's car (owner, 2026-11-28:
/// «عجبتني اضواء السياره في تطبيق الزبون ياليت لو تعملها ايضا في
/// السائق»). Same gold beam language as liveCarFrames, drawn in a
/// taller canvas above the car's nose (the asset faces UP). Returns
/// the descriptor and the anchor Y that keeps the CAR's centre -
/// not the canvas centre - on the marker point.
Future<(gmaps.BitmapDescriptor, double)> morphCarIconBeamed(
    String asset, double w) async {
  final car = await _loadAssetImage(asset);
  final carH = w * car.height / car.width;
  final beamLen = carH * 0.44;
  final totalW = w * 1.5;
  final totalH = carH + beamLen;
  final cx = totalW / 2;
  final carTop = beamLen;
  final desc = await _toDescriptor((canvas) {
    // golden headlight beams: two soft cones ahead of the car
    for (final sgn in [-1.0, 1.0]) {
      final bx = cx + sgn * w * 0.33;
      // The morph asset's nose sits 18.13% below its canvas top
      // (alpha bbox 206/1136, measured) - the beams must start at
      // the NOSE like the passenger view, not at the canvas edge,
      // or they float detached ahead of the car (owner, 2026-11-28).
      final frontY = carTop + carH * 0.1813 + 2;
      final beam = Path()
        ..moveTo(bx - 3, frontY)
        ..lineTo(bx + 3, frontY)
        ..lineTo(bx + sgn * 7 + 8, frontY - beamLen)
        ..lineTo(bx + sgn * 7 - 8, frontY - beamLen)
        ..close();
      canvas.drawPath(
          beam,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(bx, frontY),
              Offset(bx, frontY - beamLen),
              [
                const Color(0xFFFEDC7D).withValues(alpha: 0.38),
                const Color(0xFFF7B500).withValues(alpha: 0),
              ],
            ));
      canvas.drawCircle(
          Offset(bx, frontY),
          4.5,
          Paint()
            ..shader = ui.Gradient.radial(Offset(bx, frontY), 4.5, [
              const Color(0xFFFFF3C4).withValues(alpha: 0.95),
              const Color(0xFFFEDC7D).withValues(alpha: 0),
            ]));
    }
    canvas.drawImageRect(
        car,
        Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
        Rect.fromLTWH(cx - w / 2, carTop, w, carH),
        _hqPaint());
  }, totalW, totalH);
  return (desc, (carTop + carH / 2) / totalH);
}

/// Animated live-navigation frames for the assigned driver's car
/// (photorealistic top-down sedan): an expanding gold ping ring behind
/// the car, a soft ground shadow, and at night two golden headlight
/// beams ahead of the car. The car faces UP in the canvas; the map
/// rotates the marker by the driving bearing, so the beams and the
/// ping stay glued to the car in its direction of travel.
Future<List<gmaps.BitmapDescriptor>> liveCarFrames(
    {required bool night, int frames = 12, double carH = 104.0}) async {
  final car = await _loadAssetImage('assets/images/car-marker-real.png');
  // The whole composition (ping, shadow, beams, car) is drawn in the
  // reference 168x224 space and scaled by k, so every part keeps its
  // proportion when the unified zoom policy resizes the car.
  final k = carH / 104.0;
  const w0 = 168.0, h0 = 224.0;
  final w = w0 * k, h = h0 * k;
  const carH0 = 104.0;
  final carW = carH0 * car.width / car.height;
  const cx = w0 / 2;
  const cy = h0 / 2;
  final out = <gmaps.BitmapDescriptor>[];
  for (var i = 0; i < frames; i++) {
    final t = i / frames;
    out.add(await _toDescriptor((canvas) {
      canvas.scale(k);
      // ambient navigation ping: expanding ring + fading disc
      final ringR = 30 + 54 * t;
      canvas.drawCircle(
          Offset(cx, cy),
          ringR,
          Paint()
            ..color = const Color(0xFFF7B500).withValues(alpha: 0.10 * (1 - t)));
      canvas.drawCircle(
          Offset(cx, cy),
          ringR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFFF7B500).withValues(alpha: 0.55 * (1 - t)));
      // soft ground shadow (the car's footprint, slightly larger)
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(0.42, 1.0);
      canvas.drawCircle(
          Offset.zero,
          carH0 * 0.52,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, carH0 * 0.52, [
              Colors.black.withValues(alpha: 0.30),
              Colors.black.withValues(alpha: 0),
            ]));
      canvas.restore();
      // golden headlight beams (night): two soft cones ahead
      if (night) {
        final frontY = cy - carH0 / 2;
        for (final sgn in [-1.0, 1.0]) {
          final bx = cx + sgn * carW * 0.33;
          final beam = Path()
            ..moveTo(bx - 5, frontY + 4)
            ..lineTo(bx + 5, frontY + 4)
            ..lineTo(bx + sgn * 15 + 13, frontY - 56)
            ..lineTo(bx + sgn * 15 - 13, frontY - 56)
            ..close();
          canvas.drawPath(
              beam,
              Paint()
                ..shader = ui.Gradient.linear(
                  Offset(bx, frontY + 4),
                  Offset(bx, frontY - 56),
                  [
                    const Color(0xFFFEDC7D).withValues(alpha: 0.40),
                    const Color(0xFFF7B500).withValues(alpha: 0),
                  ],
                ));
          canvas.drawCircle(
              Offset(bx, frontY + 2),
              9,
              Paint()
                ..shader = ui.Gradient.radial(Offset(bx, frontY + 2), 9, [
                  const Color(0xFFFFF3C4).withValues(alpha: 0.95),
                  const Color(0xFFFEDC7D).withValues(alpha: 0),
                ]));
        }
      }
      // the car itself
      canvas.drawImageRect(
          car,
          Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
          Rect.fromLTWH(cx - carW / 2, cy - carH0 / 2, carW, carH0),
          _hqPaint());
    }, w, h));
  }
  return out;
}

/// Soft radial glow (street lights at night, headlight halo).
Future<gmaps.BitmapDescriptor> glowIcon({double size = 110}) async {
  return _toDescriptor((canvas) {
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size / 2, size / 2),
        size / 2,
        [
          const Color(0xFFFFD98A).withValues(alpha: 0.85),
          const Color(0xFFFFD98A).withValues(alpha: 0),
        ],
      );
    canvas.drawCircle(Offset(size / 2, size / 2), size / 2, paint);
    final core = Paint()..color = const Color(0xFFFFE9B8);
    canvas.drawCircle(Offset(size / 2, size / 2), size * 0.07, core);
  }, size, size);
}

/// Ink flag for the destination marker.
Future<gmaps.BitmapDescriptor> flagIcon() async {
  const w = 96.0, h = 96.0;
  return _toDescriptor((canvas) {
    final ink = Paint()..color = const Color(0xFF14171C);
    canvas.drawCircle(const Offset(w / 2, h / 2), 40, ink);
    final pole = Paint()
      ..color = Colors.white
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(40, 26), const Offset(40, 72), pole);
    final flag = Path()
      ..moveTo(40, 28)
      ..lineTo(66, 36)
      ..lineTo(40, 46)
      ..close();
    canvas.drawPath(flag, Paint()..color = const Color(0xFFF7B500));
  }, w, h);
}

/// Round badge with a number (heat-map counts).
Future<gmaps.BitmapDescriptor> countBadgeIcon(String text) async {
  const s = 84.0;
  return _toDescriptor((canvas) {
    canvas.drawCircle(const Offset(s / 2, s / 2), 38,
        Paint()..color = const Color(0xFFF7B500));
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: const TextStyle(
              fontSize: 34, fontWeight: FontWeight.w800, color: Color(0xFF14171C))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((s - tp.width) / 2, (s - tp.height) / 2));
  }, s, s);
}

/// Multi-angle VIP car (Stage B, 2026-12-19; twelve frames since
/// 554): the owner's approved realistic gold sedan, pre-rendered
/// every 30 degrees around the car (assets/images/car-vip-NNN.png,
/// AI-cutout sprites) and swapped by relative-bearing sector while
/// the camera orbits - the bitmap stand-in for Google Maps' 3D
/// car. [frame] is 0..11 (0 rear, 3 side, 6 front, 9 side).
/// [lengthDp] is the car's on-screen LENGTH from the unified zoom
/// policy (ownCarHFor / liveCarHFor scaled by the caller); each
/// frame's width is the projected footprint of that length at its
/// angle (full length side-on, 0.78 foreshortened rear/front), so
/// the car neither grows nor shrinks as frames swap. The ground
/// shadow is a separate flat marker (vipCarShadowIcon), not baked
/// in. Returns the descriptor and the marker anchor (ground point
/// under the car's centre). There is no top-view face: since 555
/// the angled frame stands at every camera tilt.
Future<(gmaps.BitmapDescriptor, Offset)> vipCarIcon(
    int frame, double lengthDp) async {
  final asset =
      'assets/images/car-vip-${(frame * 30).toString().padLeft(3, '0')}.png';
  final car = await _loadAssetImage(asset);
  final aspect = car.width / car.height;
  final rel = frame * 30 * math.pi / 180;
  final widthFactor = math.sqrt(
      math.pow(0.78 * math.cos(rel), 2) + math.pow(math.sin(rel), 2));
  final w = lengthDp * widthFactor;
  final h = w / aspect;
  final desc = await _toDescriptor((canvas) {
    canvas.drawImageRect(
        car,
        Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()),
        Rect.fromLTWH(0, 0, w, h),
        _hqPaint());
  }, w, h);
  // Anchor at the ground point under the car's middle so the car
  // stands ON its map position at every frame.
  return (desc, const Offset(0.5, 0.94));
}

/// Soft ground shadow for the VIP car (554, strengthened 555):
/// a feathered ellipse drawn as its own FLAT marker on the map
/// plane under the car, rotated with the heading by the caller,
/// so it stays glued to the road while the billboard car turns
/// above it. The asset peaks at alpha 149 with a faint skirt;
/// on the dark night map that vanished under the car (owner
/// screenshot, 2026-12-19), so the ellipse is drawn twice -
/// source-over compositing lifts the skirt while the feathered
/// edge stays soft - and sized a touch wider ([lengthDp] as in
/// vipCarIcon). The asset's long axis is horizontal, hence the
/// caller's +90.
Future<gmaps.BitmapDescriptor> vipCarShadowIcon(double lengthDp) async {
  final shadow = await _loadAssetImage('assets/images/car-vip-shadow.png');
  final w = lengthDp * 1.2;
  final h = w * shadow.height / shadow.width;
  return _toDescriptor((canvas) {
    for (var i = 0; i < 2; i++) {
      canvas.drawImageRect(
          shadow,
          Rect.fromLTWH(
              0, 0, shadow.width.toDouble(), shadow.height.toDouble()),
          Rect.fromLTWH(0, 0, w, h),
          _hqPaint());
    }
  }, w, h);
}
