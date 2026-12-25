import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';

import '../core/route_math.dart';

/// A snapshot of everything the floating car needs, published by
/// the driver home on every GPS fix, navigation update and camera
/// move. The car is NOT a map marker: it is a widget floating above
/// the map, projected from its geographic position on every change,
/// so it can never be dropped by a marker refresh or a map touch.
///
/// Style (owner, 2026-11-20): ONE drawing from the first moment to
/// the last - the symmetric gold rear sedan, standing upright on
/// the map. (The white rear-3/4 photo-view of his reference
/// composite was tried first and rejected in the field: drawn from
/// the rear-left, it leans at every rotation.) No top view, no
/// morph, no zoom lean, no in-plane rotation: in bearing-up follow
/// the world rotates around the car exactly like Google Maps, and
/// on the flat overview the car simply stands pointing up-screen.
/// Movement between GPS fixes is a geographic glide, like the
/// passenger side has always done.
class CarPose {
  final LatLng? at;
  final double cameraZoom;
  const CarPose({this.at, this.cameraZoom = 15.5});
}

class CarOverlay extends StatefulWidget {
  final ValueNotifier<CarPose> pose;
  final Future<gmaps.ScreenCoordinate> Function(LatLng at) project;
  const CarOverlay({super.key, required this.pose, required this.project});

  @override
  State<CarOverlay> createState() => _CarOverlayState();
}

class _CarOverlayState extends State<CarOverlay>
    with SingleTickerProviderStateMixin {
  // The SYMMETRIC rear drawing on the shared canvas (480x1136)
  // with its ground point at (0.5, _anchorY). Owner, 2026-11-20:
  // the asymmetric white 3/4 photo-view could never sit straight
  // on the map; the symmetric gold frame (accepted in the morph
  // tests, and on-brand) is the adopted shape - easiest correct
  // solution, zero new assets.
  static const _img = 'assets/images/car-morph-4.png';
  static const _anchorY = 0.5898;
  static const _aspect = 1136 / 480;

  late final AnimationController _glide; // geographic glide
  Offset? _pos;
  int _seq = 0;
  bool _precached = false;
  LatLng? _dispAt; // displayed (gliding) position
  LatLng? _fromAt;
  LatLng? _toAt;

  @override
  void initState() {
    super.initState();
    _glide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..addListener(_onGlideTick);
    _dispAt = widget.pose.value.at;
    _toAt = _dispAt;
    widget.pose.addListener(_onPose);
    _reproject();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    precacheImage(const AssetImage(_img), context);
  }

  @override
  void dispose() {
    widget.pose.removeListener(_onPose);
    _glide.dispose();
    super.dispose();
  }

  void _onPose() {
    final at = widget.pose.value.at;
    if (at != null && (_toAt == null || haversineM(_toAt!, at) > 1)) {
      if (_dispAt == null || haversineM(_dispAt!, at) > 300) {
        // First fix or a teleport: snap, never glide across town.
        _dispAt = at;
        _fromAt = at;
        _toAt = at;
        _glide.stop();
      } else {
        _fromAt = _dispAt;
        _toAt = at;
        _glide.forward(from: 0);
      }
    }
    _reproject();
  }

  void _onGlideTick() {
    if (_fromAt == null || _toAt == null) return;
    final t = Curves.easeOut.transform(_glide.value);
    _dispAt = LatLng(
      _fromAt!.latitude + (_toAt!.latitude - _fromAt!.latitude) * t,
      _fromAt!.longitude + (_toAt!.longitude - _fromAt!.longitude) * t,
    );
    _reproject();
  }

  Future<void> _reproject() async {
    final at = _dispAt;
    if (at == null) {
      if (_pos != null && mounted) setState(() => _pos = null);
      return;
    }
    final seq = ++_seq;
    try {
      final sc = await widget.project(at);
      if (!mounted || seq != _seq) return;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      setState(() => _pos = Offset(sc.x / dpr, sc.y / dpr));
    } catch (_) {
      // Map not created yet - the next pose update retries.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.pose,
      builder: (context, _) {
        final pose = widget.pose.value;
        final pos = _pos;
        if (pos == null || pose.at == null) {
          return const SizedBox.shrink();
        }
        // Gentle zoom scaling: the big rear drawing must not
        // balloon at high zoom the way the small top-view markers
        // may (owner's field verdict, 2026-11-20: oversized at
        // street zoom). Base 74 dp, soft growth, hard cap 88.
        final soft = math.pow(2, 0.12 * (pose.cameraZoom - 15.5));
        final w = (74.0 * soft).clamp(52.0, 88.0);
        final h = w * _aspect;
        return Positioned(
          left: pos.dx - w / 2,
          top: pos.dy - h * _anchorY,
          width: w,
          height: h,
          child: IgnorePointer(
            child: Stack(
              children: [
                // Soft ground shadow at the ground point.
                Positioned(
                  left: w * 0.09,
                  top: h * _anchorY - w * 0.10,
                  width: w * 0.82,
                  height: w * 0.20,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(w),
                      gradient: RadialGradient(
                        colors: [
                          Colors.black.withValues(alpha: 0.30),
                          Colors.black.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(child: Image(image: AssetImage(_img))),
              ],
            ),
          ),
        );
      },
    );
  }
}
