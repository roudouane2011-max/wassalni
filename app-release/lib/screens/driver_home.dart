import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/sound.dart';
import '../core/push.dart';
import '../core/app_info.dart';
import 'package:geolocator/geolocator.dart';
import '../core/driver_api.dart';
import '../core/ride_api.dart';
import 'notifications_screen.dart';
import 'ride_chat_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/extras_api.dart';
import '../core/driverx_api.dart';
import '../core/fgs.dart';
import '../core/gazetteer.dart';
import '../core/route_math.dart';
import '../core/live_ws.dart';
import '../core/ambience.dart';
import '../core/map_icons.dart';
import '../core/app_features.dart';
import '../core/map_orbit.dart';
import '../widgets/ticker_pill.dart';
import '../widgets/champion_strip.dart';
import '../widgets/demand_strip.dart';
import '../widgets/benefits_dialog.dart';
import '../widgets/version_label.dart';
import '../widgets/media_bar.dart';
import '../widgets/glass.dart';
import 'driver_profile_edit_screen.dart';
import 'earnings_screen.dart';
import 'heatmap_screen.dart';
import 'driver_wallet_screen.dart';
import 'driver_docs_screen.dart';
import 'driver_dest_screen.dart';
import 'driver_rides_screen.dart';
import 'driver_bookings_screen.dart';
import 'open_rides_screen.dart';
import 'driver_offers_screen.dart';
import 'directory_screen.dart';
import 'city_screen.dart';
import 'radio_screen.dart';
import 'mp3_screen.dart';

import '../core/radio_player.dart';
import '../core/mp3_player.dart';
import 'partners_screen.dart';
import 'quiz_screen.dart';
import 'drive_game_screen.dart';
import 'delete_account_screen.dart';


/// Driver surface: registration -> pending -> approved (online toggle,
/// offer cards, active-ride transitions, wallet + topups + ledger).
class DriverHome extends StatefulWidget {
  final Map<String, dynamic> user;
  final VoidCallback onLogout;
  const DriverHome({
    super.key,
    required this.user,
    required this.onLogout,
  });

  @override
  State<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends State<DriverHome>
    with TickerProviderStateMixin {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  Timer? _noticeTimer;
  Timer? _errorTimer;
  Map<String, dynamic>? _status;
  Map<String, dynamic>? _wallet;
  List<dynamic> _offers = [];
  Map<String, dynamic>? _activeRide;
  Map<String, dynamic>? _rating;
  List<String> _hotZones = [];
  LiveWs? _live;
  // Map layout for the approved driver (owner, 2026-11-18): full-screen
  // Google map, pages under the hamburger, slide-only online toggle.
  gmaps.GoogleMapController? _gmap;
  String? _warmStyle;
  String? _nightStyle;
  DayPhase _skyPhase = phaseFor(DateTime.now());
  WeatherNow? _weather;
  Timer? _ambTimer;
  Timer? _navKick; // one-shot: engage follow after the phase-fit hold
  LatLng? _myPos;
  double _myAcc = 9999; // accuracy of the accepted fix (staged guard)
  // The driver's own car is an IN-ENGINE map marker (owner's
  // engine-puck order, 2026-11-21 - the floating overlay
  // experiment ended: an async-projected widget swims against the
  // map and clips at the edges, while a marker shares the map's
  // own render loop). ONE shape in every state (owner, 2026-11-21:
  // the 3D rear frame is deleted, the current shape stays): the
  // gold top view (morph frame 0) lies flat in the map and
  // rotates with the fused heading - in bearing-up follow the
  // camera carries the same heading, so the car points up-screen
  // while the world turns around it.
  gmaps.BitmapDescriptor? _puckTop;
  // Night headlight beams on the driver's own puck (owner,
  // 2026-11-28: the passenger-side live car has them - «ياليت لو
  // تعملها ايضا في السائق»). _puckAnchor rises when the beamed
  // icon is in use so the car's centre stays the anchor point.
  Offset _puckAnchor = const Offset(0.5, 0.5);
  bool _puckNight = false;
  // Compact active-ride card (owner fix list, 2026-11-28).
  bool _rideCardExpanded = false;
  int? _rideCardForId;
  // Display state driven by the frame ticker: the gliding
  // position (snapped to the route while navigating, dead-
  // reckoned along it between fixes) and the fused heading (GPS
  // course only at speed, route tangent below it, held at a
  // standstill - the car never spins in place).
  LatLng? _dispPos;
  double _dispBearing = 0;
  LatLng? _glideFrom;
  LatLng? _glideTo;
  DateTime? _glideT0;
  DateTime? _lastFixAt;
  double _lastSpeedMps = 0;
  // The GPS provider's OWN speed reading - the only speed the
  // online ahead-offset trusts (owner video, 2026-11-22: the
  // derived speed spikes on indoor jitter and dragged the
  // camera target up to 140 m away from a stationary car).
  double _gpsSpeedMps = 0;
  DateTime _lastGuardAt = DateTime.fromMillisecondsSinceEpoch(0);
  // Lite mode (owner, 2026-11-22): set from the OS low-RAM flag -
  // flat follow tilt, lighter glass blur, ~30 fps camera applies.
  bool _lite = false;
  DateTime _lastCamApplyAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _puckOutSince;
  double _alongM = 0; // the car's distance along the active route
  // ROAD-LOCK state (owner rule, 2026-11-21): while a ride route
  // is active and the car is on it, the puck's displayed position
  // lives ON the route line in route space (_dispAlongM) and its
  // icon rotation is the road's tangent there (_markerBearing) -
  // never a free GPS heading, never a chord across a bend, so the
  // car can never sit crooked across the road or split it.
  double _dispAlongM = 0;
  double _glideAlongFrom = 0;
  double _glideAlongTo = 0;
  double _markerBearing = 0;
  double _markerBearingPrev = 0;
  bool _routeJustChanged = false;
  DateTime? _stillSince;
  DateTime? _lastNavAt;
  // Virtual camera: the follow camera eases toward its desired
  // state every frame instead of jumping between animateCamera
  // calls (the global-apps pattern). _camNow* mirrors the real
  // camera (kept current by onCameraMove) so the ease can seed
  // from wherever the camera actually is.
  Ticker? _ticker;
  DateTime? _tickLast;
  LatLng? _camNowTarget;
  double _camNowBearing = 0;
  double _camNowTilt = 0;
  double _camNowZoom = 15.5;
  LatLng? _vcTarget;
  double _vcBearing = 0;
  double _vcTilt = 0;
  double _vcZoom = 15.5;
  bool _vcSeeded = false;
  LatLng? _appliedTarget;
  double _appliedBearing = -999;
  double _appliedTilt = -1;
  double _appliedZoom = -1;
  double _camBearing = 0;
  // Heading of the route at the car's snapped position - stable
  // even at a standstill, unlike the jittery GPS bearing.
  double? _routeHeading;
  // Marker sizes follow the UNIFIED zoom policy (owner-approved
  // 2026-11-19): scale = 2^(0.3 x (zoom - 15.5)), clamped per kind
  // (map_icons.dart). Icons re-render on camera idle per step.
  double _zoom = 15.5;
  double _iconStep = 0;
  bool _iconLoading = false;
  final Map<double, gmaps.BitmapDescriptor> _pinIconSets = {};
  // Active-ride route on the driver map (owner, 2026-11-19: route +
  // zoom were missing). Refetched on phase change / 80 m / 25 s.
  gmaps.BitmapDescriptor? _targetIcon;
  List<LatLng> _rideRoute = [];
  LatLng? _rideTarget;
  // Offer-phase approach route (owner, 2026-11-23): while an offer
  // is on screen, the map draws the way from the driver to the
  // PICKUP so he can judge the approach before accepting - until
  // now the offer only described the passenger's own trip
  // (pickup -> dropoff) and the driver's way to the passenger
  // never appeared. After acceptance _syncRideRoute takes over
  // with the same target.
  List<LatLng> _offerRoute = [];
  LatLng? _offerTarget;
  int? _offerRouteFor;
  int? _offerApproachM;

  // What the map draws: the active ride's route, or - while an
  // offer waits - the approach route to its pickup.
  List<LatLng> get _shownRoute =>
      _activeRide != null ? _rideRoute : _offerRoute;
  LatLng? get _shownTarget =>
      _activeRide != null ? _rideTarget : _offerTarget;
  String? _routePhase;
  // Last route target the camera was fitted to ('<rideId>:pickup' /
  // '<rideId>:dropoff'): _fitRoute fires only when this changes, so
  // arriving/arrived on the same pickup no longer yank the camera.
  String? _lastFitKey;
  LatLng? _routeFrom;
  DateTime? _routeAt;
  // Turn-by-turn + snap + deviation + trail (route development,
  // owner order 2026-11-19): maneuvers from OSRM steps, the own car
  // snapped onto the route line, an instant refetch when the driver
  // leaves the corridor, and the driven trail stored with the ride.
  List<RouteStep> _routeSteps = [];
  RouteStep? _nextStep;
  double _distToStepM = 0;
  bool _offRoute = false;
  LatLng? _navPos;
  // Navigation movement pattern (owner, 2026-11-20, from his
  // reference video): while a ride is active the camera follows
  // tilted + bearing-up and his car rotates with the travel
  // direction. _carBearing comes from consecutive snapped positions
  // (same pattern as the passenger side's _driverBearing).
  double _carBearing = 0;
  LatLng? _lastNavPt;
  bool _navFollow = false;
  // Heading-up while online (owner, 2026-11-21, from his driving
  // video): whenever the driver is online - searching or on a ride -
  // the map rotates so the car always travels toward the TOP of the
  // screen; a manual pan pauses it, the my-location button resumes.
  bool _headingUpPaused = false;
  DateTime? _camHoldUntil; // phase-change route fit holds the camera
  // True while a camera animation WE triggered is running, so its
  // onCameraMoveStarted is not mistaken for a manual pan.
  bool _camSelf = false;
  // When our last programmatic camera apply happened. The
  // moveStarted guard trusts this timestamp over the flag: the
  // platform can deliver our own move's callback after
  // onCameraIdle already cleared the flag (the mid-drive follow
  // death fixed 2026-11-23). Set via _markSelfCam() everywhere
  // _camSelf is set.
  DateTime? _lastSelfCamAt;

  void _markSelfCam() {
    _camSelf = true;
    _lastSelfCamAt = DateTime.now();
  }

  // Orbit layer (Stage B, 2026-12-19, behind features.map_orbit):
  // the user's rotate/tilt/pinch offset around the car, captured
  // at gesture end and added on top of the untouched virtual
  // camera. Flag OFF none of this runs - the follow, the pause
  // and the puck are exactly the pre-553 behaviour.
  final OrbitOffset _orbit = OrbitOffset();
  bool _orbitCapturing = false;
  LatLng? _gestureStartTarget;
  LatLng? _gestureStartCar;
  Timer? _flagTimer;
  // Twelve-frame VIP car + sprite cache (flag ON only).
  int _carFrame = 0;
  double _vipStep = 0;
  bool _vipLoading = false;
  final Map<String, (gmaps.BitmapDescriptor, Offset)> _vipIcons = {};
  gmaps.BitmapDescriptor? _vipShadowIcon;

  bool get _followPaused =>
      (_activeRide != null || _online) &&
      (_activeRide != null ? !_navFollow : _headingUpPaused);

  /// The heading the follow camera wants before any orbit offset:
  /// the road's direction ahead while navigating, the fused
  /// marker bearing while searching online.
  double _followHeading(bool rideFollow) => rideFollow
      ? (_rideRoute.length >= 2
          ? bearingAtDistance(_rideRoute, _dispAlongM + 20)
          : _dispBearing)
      : _markerBearing;

  /// Desired camera tilt before the user's orbit offset. Ride
  /// follow always tilts; online/idle follow joins it only behind
  /// map_orbit (555), so the angled VIP car is what the driver
  /// sees while waiting too. Flag OFF online stays flat exactly
  /// as before.
  double _desiredTiltBase(bool rideFollow, bool still) =>
      (rideFollow || mapOrbitEnabled)
          ? (_lite ? 0.0 : (still ? 35.0 : 45.0))
          : 0.0;

  /// Gesture end (flag ON): a pan pauses follow and the recenter
  /// button goes prominent gold; a rotate/tilt/pinch around the
  /// car becomes the persistent orbit offset instead.
  void _finishOrbitGesture() {
    final startT = _gestureStartTarget;
    final startC = _gestureStartCar;
    _gestureStartTarget = null;
    _gestureStartCar = null;
    if (!mapOrbitEnabled ||
        startT == null ||
        startC == null ||
        _dispPos == null ||
        _camNowTarget == null) {
      return;
    }
    final pan = gesturePanDeltaM(
      startTarget: startT,
      endTarget: _camNowTarget!,
      startCar: startC,
      endCar: _dispPos!,
    );
    if (pan > panThresholdM) {
      if (mounted) {
        setState(() {
          _navFollow = false;
          _headingUpPaused = true;
        });
      }
      return;
    }
    final rideFollow = _navFollow && _activeRide != null;
    _orbit.bearing = arcDelta(_followHeading(rideFollow), _camNowBearing);
    final still = _stillSince != null &&
        DateTime.now().difference(_stillSince!).inSeconds >= 3;
    _orbit.tilt = _camNowTilt - _desiredTiltBase(rideFollow, still);
    if (rideFollow) {
      _orbit.zoom =
          _camNowZoom - orbitSpeedZoom(_lastSpeedMps, still: still);
    }
    _vcSeeded = false; // ease on from where the user left it
    if (mounted) setState(() {});
  }

  /// Recenter (flag ON): reset the orbit offset and ease back
  /// into follow. From a pan-pause the camera first animates
  /// home under a short hold so the pinned target never snaps.
  void _recenter() {
    if (_myPos == null) return;
    final wasPaused = _followPaused;
    _orbit.reset();
    if (_activeRide != null) {
      setState(() => _navFollow = true);
      if (wasPaused && _dispPos != null) {
        _markSelfCam();
        _camHoldUntil =
            DateTime.now().add(const Duration(milliseconds: 750));
        _gmap?.animateCamera(gmaps.CameraUpdate.newCameraPosition(
          gmaps.CameraPosition(
            target: gmaps.LatLng(_dispPos!.latitude, _dispPos!.longitude),
            bearing: _followHeading(true),
            tilt: _desiredTiltBase(true, false),
            zoom: orbitSpeedZoom(_lastSpeedMps, still: false),
          ),
        ));
        _vcSeeded = false;
      } else {
        _camHoldUntil = null;
        _driveNavCamera(force: true);
      }
    } else if (_online) {
      _headingUpPaused = false;
      if (wasPaused && _dispPos != null) {
        _markSelfCam();
        _camHoldUntil =
            DateTime.now().add(const Duration(milliseconds: 750));
        _gmap?.animateCamera(gmaps.CameraUpdate.newCameraPosition(
          gmaps.CameraPosition(
            target: gmaps.LatLng(_dispPos!.latitude, _dispPos!.longitude),
            bearing: _followHeading(false),
            tilt: _desiredTiltBase(false, _lastSpeedMps < 0.5),
            zoom: _camNowZoom,
          ),
        ));
      }
      _vcSeeded = false;
      if (mounted) setState(() {});
    } else {
      _gmap?.animateCamera(gmaps.CameraUpdate.newLatLngZoom(
          gmaps.LatLng(_myPos!.latitude, _myPos!.longitude), 16.5));
    }
  }

  /// Load the twelve VIP frames + shadow for the current
  /// zoom step (flag ON).
  /// Length from the unified zoom policy (ownCarHFor), scaled so
  /// the standing car reads like Google's without covering the
  /// road the way the first engine puck did.
  Future<void> _ensureVipIcons(double step) async {
    if (!mapOrbitEnabled || _vipStep == step || _vipLoading) return;
    _vipLoading = true;
    try {
    final length = ownCarHFor(_zoom) * 0.75;
    final loaded = <String, (gmaps.BitmapDescriptor, Offset)>{};
    for (var frame = 0; frame < 12; frame++) {
      loaded['$frame'] = await vipCarIcon(frame, length);
    }
    final shadow = await vipCarShadowIcon(length);
    _vipIcons
      ..clear()
      ..addAll(loaded);
    _vipShadowIcon = shadow;
    _vipStep = step;
    if (mounted) setState(() {});
    } catch (_) {
      // Sprites not in this build's assets yet: the puck/frames
      // stand in and the next idle retries - never a crash.
    } finally {
      _vipLoading = false;
    }
  }

  String get _vipKey => '$_carFrame';
  final List<LatLng> _trail = [];

  // Completion prompts (owner redesign, 2026-11-29): rides already
  // nudged at arrival / warned on departure, so each fires once.
  final Set<int> _arrivalPrompted = {};
  final Set<int> _departureWarned = {};
  // Offer-ring tracking (551): ids already seen this online session.
  // The old gate (_offers.isNotEmpty && any unseen) silenced the very
  // FIRST offer whenever the list had been empty - no tone, and the
  // radio/MP3 kept playing over it. Now the first fetch of a session
  // only SEEDS the set silently (offers already waiting when the
  // driver comes online never ring); anything new after that rings.
  final Set<int> _seenOfferIds = {};
  bool _offerSeeded = false;
  DateTime? _lastForcedRouteAt;
  bool _menuOpen = false;
  double? _dragP;
  StreamSubscription<Position>? _posWatch;
  StreamSubscription<Position>? _posSub;
  // Stream-error recovery (2026-11-24): a dead GPS stream used
  // to stay dead until the app was restarted.
  Timer? _pubRetry;
  Timer? _watchRetry;
  // Heartbeat state (2026-11-22): the last fix actually published, so a
  // parked driver can republish it instead of going stale on the
  // passenger map after 30 s.
  Timer? _heartbeat;
  double? _lastPubLat, _lastPubLng, _lastPubSpeed;
  // Open-rides board badge (551): real count from the server,
  // polled lightly (20 s) alongside the offers tick - never faked.
  int _openCount = 0;
  DateTime? _lastOpenFetch;

  // Daily-goal bar state (glass bar under the ticker, 2026-11-22).
  int _goalToday = 0, _goalTarget = 0, _goalBonusCentimes = 0;
  bool _goalReached = false, _goalLoaded = false;
  Timer? _timer;

  final _plate = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _year = TextEditingController();

  // Administration phone from /me/config (settings key 'contact'),
  // shown on the pending-approval card so a waiting driver can
  // call and speed up his activation (owner, 2026-11-23).
  String? _adminPhone;

  bool get _registered => _status?['registered'] == true;
  bool get _approved => _status?['approvalStatus'] == 'approved';
  bool get _online => _status?['isOnline'] == true;

  @override
  void initState() {
    super.initState();
    PushService.onOpenMessage =
        (data) => _navFromNotification('${data['kind'] ?? ''}', data);
    PushService.onForegroundMessage = (title, body, data) {
      if (!mounted) return;
      // A foreground ride_offer push must fetch the offer NOW, not at
      // the next fallback poll (551).
      if (data['kind'] == 'ride_offer') _tick();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(body.isEmpty ? title : '$title — $body'),
        duration: const Duration(seconds: 6),
        action: data['rideId'] != null
            ? SnackBarAction(
                label: 'فتح',
                onPressed: () =>
                    _navFromNotification('${data['kind'] ?? ''}', data))
            : null,
      ));
    };
    PushService.register(api);
    AppInfo.lowRam().then((v) {
      if (mounted) setState(() => _lite = v);
    });
    _loadAll();
    // Benefits popup at first use (owner, 2026-11-28).
    BenefitsDialog.showIfFirstTime(context, 'driver');
    _loadGoal();
    _loadMapAssets();
    _initMyPos();
    // Offers now arrive instantly via WS new_offer + foreground FCM;
    // this poll is only the fallback (551: was 2500 ms).
    _timer = Timer.periodic(const Duration(milliseconds: 5000), (_) => _tick());
    _ambTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _skyPhase = phaseFor(DateTime.now()));
    });
    _ticker = createTicker(_onTick)..start();
    // Map-pack kill switch (Stage B): read now, re-read every
    // minute so an admin flip reaches a running app.
    refreshMapOrbitFlag().then((_) {
      if (mounted) {
        _ensureDriverIcons();
        setState(() {});
      }
    });
    _flagTimer = Timer.periodic(const Duration(minutes: 1), (_) async {
      final changed = await refreshMapOrbitFlag();
      if (!changed || !mounted) return;
      if (!mapOrbitEnabled) {
        _orbit.reset();
        _orbitCapturing = false;
      }
      _ensureDriverIcons();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ambTimer?.cancel();
    _flagTimer?.cancel();
    _navKick?.cancel();
    _noticeTimer?.cancel();
    _errorTimer?.cancel();
    _ticker?.dispose();
    _posWatch?.cancel();
    _watchRetry?.cancel();
    _stopPublishing();
    for (final c in [_plate, _make, _model, _color, _year]) {
      c.dispose();
    }
    super.dispose();
  }

  // Daily-goal summary for the glass bar (driverx getEarnings goal
  // block). A failure just hides the bar - numbers are never faked.
  Future<void> _loadGoal() async {
    try {
      final j = await getEarnings();
      final g = (j['goal'] as Map?)?.cast<String, dynamic>();
      if (!mounted || g == null) return;
      setState(() {
        _goalToday = (g['todayRides'] as num?)?.toInt() ?? 0;
        _goalTarget = (g['target'] as num?)?.toInt() ?? 0;
        _goalBonusCentimes = (g['bonusCentimes'] as num?)?.toInt() ?? 0;
        _goalReached = g['reached'] == true;
        _goalLoaded = true;
      });
    } catch (_) {}
  }

  // Open-rides board count for the badge, throttled to one fetch
  // per 20 s (the offers tick runs every 2.5 s - the board does
  // not need that cadence). Only while online with no active ride,
  // which is exactly when the server returns a non-empty board.
  Future<void> _loadOpenCount({bool force = false}) async {
    if (!_online || _activeRide != null) {
      if (_openCount != 0 && mounted) setState(() => _openCount = 0);
      return;
    }
    final now = DateTime.now();
    if (!force &&
        _lastOpenFetch != null &&
        now.difference(_lastOpenFetch!) < const Duration(seconds: 20)) {
      return;
    }
    _lastOpenFetch = now;
    try {
      final rides = await listOpenRides();
      if (mounted) setState(() => _openCount = rides.length);
    } catch (_) {
      // badge is an extra; a failure just leaves the last count
    }
  }

  // Opens the open-rides board. Owner, 2026-11-30 evening (his
  // 19:09 screenshot): the separate dark «البحث عن رحلات» bar
  // above the goal bar is gone - the original «متصل — أبحث عن
  // رحلات» searching card itself is the board button now.
  Future<void> _openBoard() async {
    final claimed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const OpenRidesScreen()),
    );
    if (!mounted) return;
    if (claimed == true) {
      // Same landing as a normal offer accept: the server is
      // the source of truth for the now-active ride.
      await _restoreActiveRide();
      _syncRideRoute();
    }
    _loadOpenCount(force: true);
  }

  // The glass daily-goal bar under the ticker - the driver's twin of
  // the passenger points bar (owner-chosen model 1, applied to the
  // driver 2026-11-22): flag disc, «هدف اليوم» + progress, today's
  // count big at the end; emerald once the goal is reached. Tap
  // opens the earnings screen.
  Widget _goalBar() {
    final frac = _goalTarget > 0
        ? (_goalToday / _goalTarget).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final left = _goalTarget - _goalToday;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: _lite ? 5 : 14, sigmaY: _lite ? 5 : 14),
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const EarningsScreen()),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: S.glass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: S.border),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 14,
                    offset: Offset(0, 6)),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: _goalReached ? null : T.goldGradient,
                    color: _goalReached ? T.emerald : null,
                  ),
                  child: Icon(Icons.flag,
                      size: 17,
                      color: _goalReached ? Colors.white : T.ink),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('هدف اليوم',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: frac,
                          minHeight: 7,
                          backgroundColor: S.field,
                          color: _goalReached ? T.emerald : T.goldDeep,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$_goalToday',
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: S.text)),
                    Text(
                        _goalReached
                            ? 'حققت الهدف: +${formatDzd(_goalBonusCentimes)}'
                            : 'باقي $left لمكافأة ${formatDzd(_goalBonusCentimes)}',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: _goalReached ? T.emeraldDeep : S.muted)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Live GPS publishing while online (passengers watch their ride).
  Future<void> _startPublishing() async {
    if (_live != null) return;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return; // offers still work; positions just stay unpublished
      }
      final live = LiveWs();
      _live = live;
      // Republish the last real fix the moment a (re)connection is
      // authed - a revived socket must not wait for the next GPS fix
      // or heartbeat to make the driver visible again (2026-11-25).
      live.onReady = () {
        final lat = _lastPubLat, lng = _lastPubLng;
        if (lat != null && lng != null) {
          live.publish(lat, lng, speedMs: _lastPubSpeed);
        }
      };
      // Instant offer push (551): fetch offers the moment the server
      // signals a new one, instead of waiting for the fallback poll.
      live.onNewOffer = () {
        if (mounted) _tick();
      };
      live.connect();
      _subscribePublish();
      // Heartbeat: the GPS stream only fires on movement (>=15 m), so
      // a parked driver went stale after 30 s and vanished from the
      // passenger map. Republish the last REAL fix every 15 s while
      // online - fresh, and still his own measured position.
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
        final lat = _lastPubLat, lng = _lastPubLng;
        if (lat != null && lng != null) {
          _live?.publish(lat, lng, speedMs: _lastPubSpeed);
        }
      });
      // Keep GPS + socket alive when the app leaves the foreground.
      Fgs.start();
      _maybeAskBatteryExemption();
    } catch (_) {
      // publishing is best-effort; the ride flow never depends on it
    }
  }

  // The publishing stream. An error used to end publishing
  // silently - the driver vanished from the passenger map until
  // he restarted the app (owner field report 2026-11-24). Now
  // the error schedules a resubscribe while he stays online.
  void _subscribePublish() {
    _posSub?.cancel();
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 15,
      ),
    ).listen((pos) {
      // Never publish a stale or very coarse fix as his position
      // (2026-11-21: the flat >30 m rule also froze publishing
      // indoors; the hard line is now >300 m or >30 s old).
      if (pos.accuracy > 300) return;
      if (DateTime.now().difference(pos.timestamp).inSeconds > 30) {
        return;
      }
      _lastPubLat = pos.latitude;
      _lastPubLng = pos.longitude;
      _lastPubSpeed = pos.speed >= 0 ? pos.speed : null;
      _live?.publish(pos.latitude, pos.longitude,
          speedMs: _lastPubSpeed);
    }, onError: (_) {
      _pubRetry?.cancel();
      _pubRetry = Timer(const Duration(seconds: 5), () {
        if (_live != null) _subscribePublish();
      });
    });
  }

  /// Battery-optimization exemption, asked ONCE per install at the
  /// moment he goes online (owner add-on 2026-11-22): without it,
  /// Doze and Honor/MagicOS freeze the GPS stream and the socket in
  /// the background and he vanishes from the passenger map.
  Future<void> _maybeAskBatteryExemption() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('fgs_battery_asked') == true) return;
      if (await Fgs.batteryExempt()) return;
      await prefs.setBool('fgs_battery_asked', true);
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('العمل في الخلفية'),
          content: const Text(
              'باش يبقى وصلني يبثّ موقعك ويستقبل الطلبات وانت خارج التطبيق، '
              'اسمح ليه بتجاوز توفير البطارية. بلا بيه الهاتف يجمّد التطبيق '
              'في الخلفية وتختفي من خريطة الزبائن.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لاحقًا'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('اسمح'),
            ),
          ],
        ),
      );
      if (go == true) await Fgs.requestBatteryExemption();
    } catch (_) {}
  }

  void _stopPublishing() {
    _pubRetry?.cancel();
    _posSub?.cancel();
    _posSub = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    _lastPubLat = null;
    _lastPubLng = null;
    _lastPubSpeed = null;
    Fgs.stop();
    _live?.close();
    _live = null;
  }

  /// High-demand zones for the status card: top heat cells named by
  /// their nearest landmark (real demand data, no invented surge).
  Future<void> _loadHotZones() async {
    try {
      final cells = await getHeatmap();
      if (!mounted) return;
      final names = <String>[];
      for (final c in cells) {
        final m = (c as Map).cast<String, dynamic>();
        final lat = (m['lat'] as num).toDouble();
        final lng = (m['lng'] as num).toDouble();
        String? best;
        var bestD = 1500.0;
        for (final lm in Gazetteer.places) {
          final d = Geolocator.distanceBetween(
              lat, lng, lm.point.latitude, lm.point.longitude);
          if (d < bestD) {
            bestD = d;
            best = lm.name;
          }
        }
        if (best != null && !names.contains(best)) names.add(best);
        if (names.length >= 3) break;
      }
      setState(() => _hotZones = names);
    } catch (_) {
      // demand chips are an extra; absence never blocks the driver home
    }
  }

  Future<void> _loadAll() async {
    if (_adminPhone == null) _loadContact();
    _loadChampion();
    _loadDemand();
    try {
      final st = await getDriverStatus();
      if (!mounted) return;
      setState(() => _status = st);
      if (st['approvalStatus'] == 'approved') {
        fetchWeather().then((w) {
          if (w != null && mounted) setState(() => _weather = w);
        });
        await _loadWallet();
        _loadHotZones();
        if (st['isOnline'] == true) _startPublishing();
        await _restoreActiveRide();
        try {
          final r = await getMyRating();
          if (mounted) setState(() => _rating = r);
        } catch (_) {
          // rating is a display extra; absence never blocks the driver home
        }
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static const _docLabels = {
    'license': 'رخصة السياقة',
    'grey_card': 'البطاقة الرمادية',
    'insurance': 'التأمين',
  };

  List<Widget> _docAlertCards() {
    final alerts = ((_status?['documentAlerts'] as List?) ?? []);
    return [
      for (final a in alerts)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3D6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: T.gold),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_amber, color: T.goldDeep, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  (a['daysLeft'] as num) < 0
                      ? '${_docLabels[a['docType']] ?? 'وثيقة'} انتهت صلاحيتها!'
                      : '${_docLabels[a['docType']] ?? 'وثيقة'} تنتهي خلال ${a['daysLeft']} يوماً — جدّدها في الوقت',
                  style:  TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700, color: S.text),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Future<void> _loadWallet() async {
    try {
      final w = await getWallet();
      if (!mounted) return;
      setState(() => _wallet = w);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    }
  }

  Future<void> _restoreActiveRide() async {
    final p = await SharedPreferences.getInstance();
    // Server-first restore (owner fix, 2026-11-29): same repair as
    // the passenger side - ask the server for the active ride (one
    // retry) before trusting the cached id, whose single swallowed
    // fetch could lose a live ride on a cold start.
    Map<String, dynamic>? ride;
    var serverAnswered = false;
    for (var attempt = 0; attempt < 2 && !serverAnswered; attempt++) {
      try {
        ride = await fetchActiveRide(as: 'driver');
        serverAnswered = true;
      } catch (_) {
        if (attempt == 0) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
    if (!serverAnswered) {
      final id = p.getInt('active_ride_id');
      if (id == null) return;
      try {
        ride = await getRide(id);
      } catch (_) {
        // surfaced on the next manual refresh; never crash the home
        return;
      }
    }
    if (!mounted) return;
    if (ride != null &&
        ['accepted', 'arriving', 'arrived', 'started'].contains(ride['status'])) {
      await p.setInt('active_ride_id', ride['id'] as int);
      setState(() => _activeRide = ride);
    } else if (serverAnswered) {
      await p.remove('active_ride_id');
    }
  }

  Future<void> _tick() async {
    if (!_approved || _busy) return;
    _loadOpenCount();
    if (_activeRide != null) {
      try {
        final ride = await getRide(_activeRide!['id'] as int);
        if (!mounted) return;
        if (['completed', 'cancelled', 'expired'].contains(ride['status'])) {
          final p = await SharedPreferences.getInstance();
          await p.remove('active_ride_id');
          setState(() {
            _activeRide = null;
            _notice = ride['status'] == 'cancelled'
                ? 'الرحلة تلغات من الراكب'
                : _notice;
          });
          if (ride['status'] == 'cancelled') _armNoticeTimer();
          _loadWallet();
        } else {
          setState(() => _activeRide = ride);
        }
      } catch (_) {}
    } else if (_online) {
      try {
        final offers = await getOffers();
        if (mounted) {
          final ids = offers.map((o) => (o['offerId'] as num).toInt()).toSet();
          if (!_offerSeeded) {
            // First fetch of this online session: seed silently.
            _seenOfferIds
              ..clear()
              ..addAll(ids);
            _offerSeeded = true;
          } else {
            if (ids.difference(_seenOfferIds).isNotEmpty) {
              // The radio and the MP3 must never mask the offer tone.
              RadioPlayer.instance.pauseForPriority();
              Mp3Player.instance.pauseForPriority();
              SoundService.offer();
              _seenOfferIds.addAll(ids);
            }
            // Prune ids that left the list so the set stays bounded.
            _seenOfferIds.retainAll(ids);
          }
          setState(() => _offers = offers);
        }
      } catch (_) {}
    }
    _syncRideRoute();
    _syncOfferRoute();
  }

  Future<void> _toggleOnline(bool value) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await setOnline(value);
      if (!mounted) return;
      setState(() {
        _status = {...?_status, 'isOnline': r['isOnline'], 'isAvailable': r['isAvailable']};
        if (!value) {
          _offers = [];
          // Next online session re-seeds the ring set silently.
          _seenOfferIds.clear();
          _offerSeeded = false;
        }
      });
      if (value) {
        _startPublishing();
        _tick();
      } else {
        _stopPublishing();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respond(Map<String, dynamic> offer, bool accept) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await respondOffer(offer['offerId'] as int, accept);
      if (!mounted) return;
      setState(() => _offers = _offers.where((o) => o['offerId'] != offer['offerId']).toList());
      if (accept) {
        final rideId = r['rideId'] as int;
        final p = await SharedPreferences.getInstance();
        await p.setInt('active_ride_id', rideId);
        final ride = await getRide(rideId);
        if (mounted) {
          setState(() {
            _activeRide = ride;
            _notice = null; // a new ride clears the last completion banner
          });
        }
        _syncRideRoute();
      } else {
        // Undo window (owner, 2026-11-30, 551): an inattentive
        // reject can be taken back for 10 s - the server restores
        // his offer to pending and the offers poll surfaces it
        // again; the ride also stays claimable on the open board.
        final offerId = offer['offerId'] as int;
        final rideMap = (offer['ride'] as Map?)?.cast<String, dynamic>();
        final total = ((rideMap?['price'] as Map?)?['total'] as num?)
            ?.toInt();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 10),
            content: Text(total != null
                ? 'تم رفض الرحلة (${formatDzd(total)})'
                : 'تم رفض الرحلة'),
            action: SnackBarAction(
              label: 'تراجع',
              textColor: T.gold,
              onPressed: () async {
                try {
                  await unrejectOffer(offerId);
                } on ApiException catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(e.messageAr)),
                    );
                  }
                }
              },
            ),
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Prevention half of the completion redesign (owner, 2026-11-29):
  /// the server completes within 400 m, or beyond it on trail proof -
  /// but the cheapest fix for a forgotten completion is needing
  /// neither. Near the dropoff and stopped: one loud nudge (arrival
  /// tone + vibration + banner). Driving away past the 400 m zone
  /// with the ride still open: one warning. Each fires once per ride.
  void _completionPrompts() {
    final ride = _activeRide;
    if (ride == null || ride['status'] != 'started' || _myPos == null) return;
    final drop = ride['dropoff'] as Map<String, dynamic>?;
    final tLat = (drop?['lat'] as num?)?.toDouble();
    final tLng = (drop?['lng'] as num?)?.toDouble();
    if (tLat == null || tLng == null) return;
    final id = ride['id'] as int;
    final d = Geolocator.distanceBetween(
        _myPos!.latitude, _myPos!.longitude, tLat, tLng);
    if (d <= 100 &&
        (_lastSpeedMps ?? 99) < 1 &&
        !_arrivalPrompted.contains(id)) {
      _arrivalPrompted.add(id);
      SoundService.arrival();
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        backgroundColor: T.gold,
        content: const Text('وصلت لجهة الزبون — ما تنساش تضغط «إنهاء الرحلة»',
            style: TextStyle(
                color: Colors.black, fontWeight: FontWeight.w800)),
      ));
    } else if (d > 400 && !_departureWarned.contains(id)) {
      _departureWarned.add(id);
      SoundService.general();
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        backgroundColor: S.error,
        content: const Text(
            'ابتعدت عن وجهة الزبون والرحلة مازالت جارية — أنهِها الآن بإثبات المسار إذا مررت بها',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
      ));
    }
  }

  Future<void> _advance(String to) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = _activeRide!['id'] as int;
      if (to == 'complete') {
        final r = await completeRide(id, trail: List<LatLng>.of(_trail));
        _arrivalPrompted.remove(id);
        _departureWarned.remove(id);
        final p = await SharedPreferences.getInstance();
        await p.remove('active_ride_id');
        if (!mounted) return;
        final totalC = r['totalCentimes'] as int;
        final chargedC = (r['chargedCentimes'] as num?)?.toInt() ?? totalC;
        setState(() {
          _activeRide = null;
          _notice =
              'اكتملت الرحلة: الأجرة ${formatDzd(totalC)} — العمولة ${formatDzd(r['commissionCentimes'] as int)} — رصيدك ولّى ${formatDzd(r['driverBalanceCentimes'] as int)}${chargedC > 0 && chargedC < totalC ? ' — النقد المطلوب من الراكب: ${formatDzd(chargedC)} (دعم وصلني ${formatDzd(totalC - chargedC)} يصلك في محفظتك)' : ''}${r['completionProof'] == true ? ' — تم الإنهاء بإثبات المسار' : ''}';
        });
        _armNoticeTimer();
        _loadWallet();
        _loadGoal();
        _syncRideRoute();
      } else {
        await transitionRide(id, to);
        final ride = await getRide(id);
        if (mounted) setState(() => _activeRide = ride);
        _syncRideRoute();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Driver-side cancellation BEFORE the ride starts (owner,
  /// 2026-11-23). The server already refuses from 'started' on
  /// (RIDE_NOT_CANCELLABLE), frees the driver instantly, releases
  /// the passenger's pledged points and notifies him; here it is
  /// a confirmed tap, never a silent one - a stray touch must not
  /// kill a ride a passenger is waiting on.
  Future<void> _cancelActiveRide() async {
    final ride = _activeRide;
    if (ride == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إلغاء الرحلة؟'),
        content: const Text(
            'الزبون يوصلو إشعار بالإلغاء، ونقاطو المحجوزة ترجعلو، وترجع متاح لرحلات أخرى.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لا، خليها'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('نعم، ألغي الرحلة',
                style:
                    TextStyle(color: T.danger, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await cancelRide(ride['id'] as int, 'ألغاها السائق قبل بدء الرحلة');
      final p = await SharedPreferences.getInstance();
      await p.remove('active_ride_id');
      if (!mounted) return;
      setState(() {
        _activeRide = null;
        _notice = 'ألغيت الرحلة — راك متاح لرحلات أخرى';
      });
      _armNoticeTimer();
      _loadWallet();
      _syncRideRoute();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (_plate.text.trim().isEmpty) {
      setState(() => _error = 'رقم اللوحة مطلوب');
      _armErrorTimer();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await registerDriver(
        plate: _plate.text.trim(),
        make: _make.text.trim().isEmpty ? null : _make.text.trim(),
        model: _model.text.trim().isEmpty ? null : _model.text.trim(),
        color: _color.text.trim().isEmpty ? null : _color.text.trim(),
        year: int.tryParse(_year.text.trim()),
      );
      await _loadAll();
      if (mounted) setState(() => _notice = 'طلبك وصل، الإدارة تراجعو وتأكدك توصلك');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      _armErrorTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _netTodayCentimes {
    // Server-computed over the FULL day (audit fix, 2026-11-20):
    // summing the 20-entry wallet page dropped the morning's rides
    // once a driver passed 20 ledger rows in a day. The local sum
    // stays only as a fallback for an older server.
    final server = _wallet?['todayNetCentimes'];
    if (server is num) return server.toInt();
    final entries = (_wallet?['entries'] as List?) ?? [];
    final now = DateTime.now();
    var sum = 0;
    for (final e in entries) {
      final type = e['entry_type']?.toString() ?? '';
      if (type != 'ride_fare' && type != 'commission') continue;
      final at = DateTime.tryParse(e['created_at']?.toString() ?? '')?.toLocal();
      if (at != null && at.year == now.year && at.month == now.month && at.day == now.day) {
        sum += (e['amount_centimes'] as num).toInt();
      }
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return  Scaffold(
        backgroundColor: S.bg,
        body: Center(child: CircularProgressIndicator(color: T.goldDeep)),
      );
    }
    if (!_approved) {
      // Registration / pending / rejected keep the classic scroll page.
      return Scaffold(
        backgroundColor: S.bg,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
            children: [
              _header(),
              if (_error != null) _banner(_error!, T.danger),
              if (_notice != null) _banner(_notice!, T.emeraldDeep),
              const SizedBox(height: 14),
              if (!_registered)
                _registerCard()
              else if (_status?['approvalStatus'] == 'pending')
                _pendingCard()
              else if (_status?['approvalStatus'] == 'rejected')
                _rejectedCard(),
            ],
          ),
        ),
      );
    }
    if (_puckNight != S.dark) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _ensureDriverIcons());
    }
    return Scaffold(
      body: Stack(
        children: [
          // Back press closes the menu before it can exit the app
          // (owner, 2026-11-28 - same trap as the passenger home).
          PopScope(
            canPop: !_menuOpen,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _menuOpen) {
                setState(() => _menuOpen = false);
              }
            },
            child: const SizedBox.shrink(),
          ),
          gmaps.GoogleMap(
            initialCameraPosition: gmaps.CameraPosition(
              target: _myPos != null
                  ? gmaps.LatLng(_myPos!.latitude, _myPos!.longitude)
                  : const gmaps.LatLng(30.5755, 2.8833),
              zoom: 15.5,
            ),
            // Map style follows the APPEARANCE (owner, 2026-11-28):
            // choosing الليل in المظهر makes the map night too, not
            // just the clock. In auto mode S.dark IS the clock phase,
            // so night still falls at 19:00 on its own.
            style: S.dark ? _nightStyle : _warmStyle,
            // Screen pin (owner, 2026-11-23, restating the
            // 2026-11-22 agreement): the puck - the camera target
            // itself - stays at the EXACT centre of the screen and
            // the map moves and rotates beneath it. No padding
            // offset at all: the first pin build's 28% top padding
            // put the car in the lower third, which is not what
            // he asked for («تبقي ثابثه في وسط الشاشه»).
            padding: EdgeInsets.zero,
            onMapCreated: (c) {
              _gmap = c;
              _syncRideRoute();
            },
            onCameraMove: (pos) {
              _zoom = pos.zoom;
              _camBearing = pos.bearing;
              _camNowTarget =
                  LatLng(pos.target.latitude, pos.target.longitude);
              _camNowBearing = pos.bearing;
              _camNowTilt = pos.tilt;
              _camNowZoom = pos.zoom;
            },
            onCameraMoveStarted: () {
              // A manual pan pauses the navigation follow; the
              // my-location button resumes it. Our own camera moves
              // do not count as pans - and the platform ALSO fires
              // this callback for programmatic moves, sometimes
              // after onCameraIdle already cleared _camSelf, which
              // used to kill the follow mid-drive and let the puck
              // walk off the screen for good (owner field report,
              // 2026-11-23: «السياره تختفي من شاشه عند التحرك»).
              // A move starting within 700 ms of our own last
              // camera apply is ours, whatever the flags say.
              if (_camSelf) return;
              final lastSelf = _lastSelfCamAt;
              if (lastSelf != null &&
                  DateTime.now().difference(lastSelf).inMilliseconds <
                      700) {
                return;
              }
              // Orbit capture (flag ON, follow engaged): hold the
              // virtual camera and let the gesture move the real
              // one; onCameraIdle classifies pan vs orbit. Flag
              // OFF this branch never runs.
              if (mapOrbitEnabled &&
                  _dispPos != null &&
                  ((_navFollow && _activeRide != null) ||
                      (_online &&
                          !_headingUpPaused &&
                          _activeRide == null))) {
                _orbitCapturing = true;
                _gestureStartTarget = _camNowTarget;
                _gestureStartCar = _dispPos;
                return;
              }
              if (_navFollow || !_headingUpPaused) {
                setState(() {
                  _navFollow = false;
                  _headingUpPaused = true;
                });
              }
            },
            onCameraIdle: () {
              _camSelf = false;
              if (_orbitCapturing) {
                _orbitCapturing = false;
                _finishOrbitGesture();
              }
              _ensureDriverIcons();
            },
            markers: {
              if (_dispPos != null) ..._ownCarMarkers(),
              if (_shownTarget != null)
                gmaps.Marker(
                  markerId: const gmaps.MarkerId('ride-target'),
                  position: gmaps.LatLng(
                      _shownTarget!.latitude, _shownTarget!.longitude),
                  icon: _targetIcon ?? gmaps.BitmapDescriptor.defaultMarker,
                  anchor: const Offset(0.5, 1.0),
                ),
            },
            polylines: {
              if (_shownRoute.length > 1) ...[
                gmaps.Polyline(
                  polylineId: const gmaps.PolylineId('ride-casing'),
                  points: _shownRoute
                      .map((p) => gmaps.LatLng(p.latitude, p.longitude))
                      .toList(),
                  color: S.text,
                  width: 9,
                  zIndex: 1,
                ),
                gmaps.Polyline(
                  polylineId: const gmaps.PolylineId('ride-route'),
                  points: _shownRoute
                      .map((p) => gmaps.LatLng(p.latitude, p.longitude))
                      .toList(),
                  color: T.gold,
                  width: 5,
                  zIndex: 2,
                ),
                // Dashed off-road tail to the target pin when the
                // road ends short of it (owner, 2026-11-19).
                if (_shownTarget != null &&
                    haversineM(_shownRoute.last, _shownTarget!) > 25)
                  gmaps.Polyline(
                    polylineId: const gmaps.PolylineId('ride-tail'),
                    points: [
                      gmaps.LatLng(
                          _shownRoute.last.latitude, _shownRoute.last.longitude),
                      gmaps.LatLng(
                          _shownTarget!.latitude, _shownTarget!.longitude),
                    ],
                    color: T.goldDeep,
                    width: 5,
                    zIndex: 2,
                    patterns: [
                      gmaps.PatternItem.dash(18),
                      gmaps.PatternItem.gap(10)
                    ],
                  ),
              ],
            },
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
          ),
          // Top bar: hamburger + the ambience ticker (like the passenger).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                  children: [
                    FloatBtn(
                      icon: Icons.menu,
                      onPressed: () =>
                          setState(() => _menuOpen = !_menuOpen),
                    ),
                    const SizedBox(width: 10),
                    // Flexible width like the passenger side (owner
                    // position fix, 2026-11-30): the fixed 238
                    // overflowed the top row and pushed the menu
                    // button into the right edge.
                    Expanded(
                      child:
                          TickerPill(phase: _skyPhase, weather: _weather),
                    ),
                    const SizedBox(width: 10),
                    BellButton(onNavigate: _navFromNotification),
                      ],
                    ),
                    if (_activeRide == null && _goalLoaded && _goalTarget > 0) ...[
                      const SizedBox(height: 8),
                      _goalBar(),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // My-location button under the hamburger.
          Positioned(
            top: _activeRide != null ? 66 : 168,
            right: 14,
            child: mapOrbitEnabled
                ? RecenterBtn(
                    paused: _followPaused,
                    orbitActive: _orbit.active,
                    onPressed: _recenter,
                  )
                : FloatBtn(
              icon: Icons.my_location,
              size: 46,
              iconSize: 20,
              onPressed: () {
                if (_myPos != null) {
                    if (_activeRide != null) {
                      // Resume the navigation follow (tilted,
                      // bearing-up) - the next GPS update takes over.
                      setState(() => _navFollow = true);
                      _camHoldUntil = null;
                      _driveNavCamera(force: true);
                    } else {
                      // Resume heading-up too (owner, 2026-11-21).
                      _headingUpPaused = false;
                      _gmap?.animateCamera(gmaps.CameraUpdate.newLatLngZoom(
                          gmaps.LatLng(_myPos!.latitude, _myPos!.longitude),
                          16.5));
                    }
                  }
                },
                    ),
          ),
          // Document alerts ride under the top bar.
          Positioned(
            top: _activeRide != null ? 116 : 196,
            left: 14,
            right: 14,
            child: Column(children: _docAlertCards()),
          ),
          // Errors stay at the top; the ride-RESULT notice moved to
          // the bottom zone as green glass (owner, 2026-11-21).
          if (_error != null)
            Positioned(
              top: _activeRide != null ? 66 : 146,
              left: 14,
              right: 76,
              child: _banner(_error!, T.danger),
            ),
          // Turn-by-turn banner; yields its slot to errors only.
          if (_error == null &&
              _activeRide != null &&
              (_nextStep != null || _offRoute))
            Positioned(
              top: 66,
              left: 14,
              right: 76,
              child: _navBanner(),
            ),
          // Bottom zone: result notice (green glass), offers / active
          // ride, then the SLIDE toggle - the only control at the very
          // bottom. The stats strip left this zone (owner, 2026-11-21:
          // hide the statistics, keep only the connection state).
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Radio mini bar (owner plan + «fix them all»,
                  // 2026-11-29): tops the bottom zone while the
                  // radio is active; empty (zero height) otherwise.
                  MediaBar(
                    bottomGap: 10,
                    onOpenRadio: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const RadioScreen()),
                    ),
                    onOpenMp3: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const Mp3Screen()),
                    ),
                  ),
                  if (_notice != null) ...[
                    _noticeGlass(_notice!),
                    const SizedBox(height: 10),
                  ],
                  if (_activeRide != null)
                    _activeRideCard()
                  else if (_online)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 330),
                      child: SingleChildScrollView(
                        child: Column(children: _offerSection()),
                      ),
                    )
                  else
                    _glassHint('راك غير متصل — اسحب الزر التحتاني باش تتصل'),
                  // The slide toggle leaves during an active ride
                  // (owner fix list, 2026-11-28): meaningless
                  // mid-ride, and it buys back map room.
                  if (_activeRide == null) ...[
                    const SizedBox(height: 10),
                    _slideToggle(),
                  ],
                ],
              ),
            ),
          ),
          if (_menuOpen) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _menuOpen = false),
                child: Container(color: Colors.transparent),
              ),
            ),
            _menuPanel(),
          ],
        ],
      ),
    );
  }

  Future<void> _loadMapAssets() async {
    _warmStyle = await rootBundle.loadString('assets/map_styles/warm.json');
    _nightStyle = await rootBundle.loadString('assets/map_styles/night.json');
    await _ensureDriverIcons();
    if (mounted) setState(() {});
  }

  /// Feed the display a new target position: the puck glides
  /// from wherever it is now to [to] over ~0.9 s (driven by the
  /// frame ticker), so 1 Hz GPS fixes read as continuous motion.
  void _feedDisplay(LatLng to, {double? alongM}) {
    _dispPos ??= to;
    _glideFrom = _dispPos;
    _glideTo = to;
    _glideT0 = DateTime.now();
    _lastFixAt = DateTime.now();
    if (alongM != null) {
      // route-space glide endpoints (road-lock rule): the tick
      // advances the DISPLAYED along between these two values and
      // places the puck on the polyline, bend by bend.
      _glideAlongFrom = _dispAlongM;
      _glideAlongTo = alongM;
    }
  }

  /// Shortest signed arc from [from] to [to] in degrees.
  double _arc(double from, double to) {
    var d = (to - from) % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    return d;
  }

  /// Fuse a heading candidate into the display bearing: fast
  /// candidates weigh fully, slow ones only nudge, so a
  /// standstill never spins the puck.
  void _fuseBearing(double target, double weight) {
    _dispBearing = (_dispBearing + _arc(_dispBearing, target) * weight) % 360;
    if (_dispBearing < 0) _dispBearing += 360;
  }

  /// Frame loop for the puck + follow camera (the engine-puck
  /// pattern of the global apps): glide the display position
  /// between fixes, dead-reckon it along the route while fixes
  /// are starved, and ease the virtual camera toward its follow
  /// state (look-ahead target on the route, route-tangent
  /// bearing, speed-scaled zoom, standstill calm). Runs always;
  /// costs nothing while everything is still.
  void _onTick(Duration _) {
    final now = DateTime.now();
    final dt = _tickLast == null
        ? 0.016
        : now.difference(_tickLast!).inMilliseconds / 1000.0;
    _tickLast = now;
    if (!mounted || _gmap == null) return;
    var dirty = false;

    // --- display position: glide, then dead reckoning --------
    // ROAD-LOCK RULE (owner, 2026-11-21): with an active route
    // and the car on it (_navPos set), the glide runs in ROUTE
    // SPACE - the displayed along-distance eases between fixes
    // and the puck is placed by pointAtDistance, so it follows
    // every bend on the line itself. The straight chord glide
    // below is only for off-route display (no active ride).
    final routeActive =
        _activeRide != null && _rideRoute.length >= 2 && _navPos != null;
    if (routeActive && _glideT0 != null) {
      var t = now.difference(_glideT0!).inMilliseconds / 550.0;
      if (t > 1) t = 1;
      final e = t * t * (3 - 2 * t); // smoothstep
      var along = _glideAlongFrom + (_glideAlongTo - _glideAlongFrom) * e;
      if (t >= 1 &&
          _navFollow &&
          _lastSpeedMps >= 1 &&
          _lastFixAt != null &&
          now.difference(_lastFixAt!).inMilliseconds > 1000) {
        final ahead = _glideAlongTo +
            _lastSpeedMps *
                (now.difference(_lastFixAt!).inMilliseconds / 1000.0);
        along = ahead > _glideAlongTo + 60 ? _glideAlongTo + 60 : ahead;
      }
      _dispAlongM = along;
      final rp = pointAtDistance(_rideRoute, along);
      if (_dispPos == null || haversineM(_dispPos!, rp) > 0.3) {
        _dispPos = rp;
        dirty = true;
      }
    } else {
      final from = _glideFrom;
      final to = _glideTo;
      if (from != null && to != null && _glideT0 != null) {
        var t = now.difference(_glideT0!).inMilliseconds / 550.0;
        if (t > 1) t = 1;
        final e = t * t * (3 - 2 * t); // smoothstep
        final p = LatLng(
          from.latitude + (to.latitude - from.latitude) * e,
          from.longitude + (to.longitude - from.longitude) * e,
        );
        if (_dispPos == null || haversineM(_dispPos!, p) > 0.3) {
          _dispPos = p;
          dirty = true;
        }
        // Fixes starved >1 s while moving on a route: keep the
        // puck rolling along the line at the last known speed
        // (capped 60 m past the last fix).
        if (t >= 1 &&
            _navFollow &&
            _rideRoute.length >= 2 &&
            _lastSpeedMps >= 1 &&
            _lastFixAt != null &&
            now.difference(_lastFixAt!).inMilliseconds > 1000) {
          final ahead = _alongM +
              _lastSpeedMps *
                  (now.difference(_lastFixAt!).inMilliseconds / 1000.0);
          final capped = ahead > _alongM + 60 ? _alongM + 60 : ahead;
          final rp = pointAtDistance(_rideRoute, capped);
          if (haversineM(_dispPos!, rp) > 0.3) {
            _dispPos = rp;
            dirty = true;
          }
        }
      }
    }

    // --- puck rotation: the road's tangent while road-locked ---
    // The icon never shows a heading the road does not have: on
    // route it eases along the tangent at the displayed point
    // (tau ~0.2 s, following the road's own curvature); off route
    // it falls back to the fused GPS bearing.
    final targetBearing = routeActive
        ? bearingAtDistance(_rideRoute, _dispAlongM)
        : _dispBearing;
    if (routeActive) {
      final f = 1 - math.exp(-dt / 0.2);
      final nb =
          (_markerBearing + _arc(_markerBearing, targetBearing) * f) % 360;
      _markerBearing = nb < 0 ? nb + 360 : nb;
    } else {
      _markerBearing = targetBearing;
    }
    if (_arc(_markerBearingPrev, _markerBearing).abs() > 0.2) dirty = true;
    _markerBearingPrev = _markerBearing;

    // --- follow camera ---------------------------------------
    // Ride follow (existing) OR online heading-up (owner,
    // 2026-11-21): while online and searching, the same virtual
    // camera runs with the fused travel bearing and the driver's
    // own zoom, so the car always points screen-up. Online tilt
    // is flat flag-OFF and ride-like flag-ON (555).
    final rideFollow = _navFollow && _activeRide != null;
    final onlineFollow =
        _online && !_headingUpPaused && _activeRide == null;
    // VIP car frame (flag ON): nearest 30-degree frame from the
    // relative bearing. No automatic top view (555): the angled
    // face stands in idle and ride alike. Rebuild only on a
    // frame change, never per frame.
    if (mapOrbitEnabled && _dispPos != null) {
      final frame =
          carFrameFor(_markerBearing - _camNowBearing, _carFrame);
      if (frame != _carFrame) {
        _carFrame = frame;
        dirty = true;
      }
    }
    if (_dispPos != null &&
        (rideFollow || onlineFollow) &&
        !_orbitCapturing) {
      final hold = _camHoldUntil;
      final held = hold != null && now.isBefore(hold);
      if (!held) {
        if (!_vcSeeded) {
          _vcTarget = _camNowTarget ?? _dispPos;
          _vcBearing = _camNowBearing;
          _vcTilt = _camNowTilt;
          _vcZoom = _camNowZoom;
          _vcSeeded = true;
        }
        // Standstill calm: under 0.5 m/s for over 3 s the camera
        // settles (gentle tilt, car centred); motion re-arms it.
        if (_lastSpeedMps < 0.5) {
          _stillSince ??= now;
        } else {
          _stillSince = null;
        }
        final still = _stillSince != null &&
            now.difference(_stillSince!).inSeconds >= 3;
        final heading = _followHeading(rideFollow) +
            (mapOrbitEnabled ? _orbit.bearing : 0);
        // Screen pin (owner voice call, 2026-11-22): the camera
        // target IS the puck, exactly, every frame - no ahead offset
        // and no route look-ahead on the target. Offsets plus a
        // separately eased target are what let the car slide around
        // the screen and sink while the map looked still. The puck
        // renders at the exact screen centre (no padding offset,
        // owner 2026-11-23) and bearing rotation happens around
        // the puck itself, so it never leaves its anchor.
        final dTarget = _dispPos!;
        // Still tilt stays at 35 (above Google's ~30 deg 3D-
        // buildings threshold) so the buildings never flicker
        // in/out between moving and standstill (owner, 2026-11-21).
        // Online searching keeps the driver's zoom; its tilt is
        // flat flag-OFF and ride-like flag-ON (555).
        var dTilt = _desiredTiltBase(rideFollow, still);
        double dZoom;
        if (mapOrbitEnabled) {
          // Orbit layer: user tilt offset on the desired tilt,
          // wider speed zoom on rides (Stage B).
          dTilt = (dTilt + _orbit.tilt).clamp(0, 60).toDouble();
          dZoom = rideFollow
              ? (orbitSpeedZoom(_lastSpeedMps, still: still) + _orbit.zoom)
                  .clamp(14, 19)
                  .toDouble()
              : _camNowZoom;
        } else {
          dZoom = rideFollow
              ? (still ? 17.6 : (_lastSpeedMps >= 12 ? 16.8 : 17.5))
              : _camNowZoom;
        }
        final k = 1 - math.exp(-dt / 0.20); // target + bearing ease
        final kSlow = 1 - math.exp(-dt / 0.55); // tilt + zoom ease
        _vcTarget = dTarget; // pinned: no independent target easing
        _vcBearing = (_vcBearing + _arc(_vcBearing, heading) * k) % 360;
        if (_vcBearing < 0) _vcBearing += 360;
        _vcTilt += (dTilt - _vcTilt) * kSlow;
        _vcZoom += (dZoom - _vcZoom) * kSlow;
        if ((_appliedTarget == null ||
                haversineM(_appliedTarget!, _vcTarget!) > 0.3 ||
                (_vcBearing - _appliedBearing).abs() > 0.2 ||
                (_vcTilt - _appliedTilt).abs() > 0.2 ||
                (_vcZoom - _appliedZoom).abs() > 0.01) &&
            now.difference(_lastCamApplyAt).inMilliseconds >= 33) {
          _markSelfCam();
          _lastCamApplyAt = now;
          _appliedTarget = _vcTarget;
          _appliedBearing = _vcBearing;
          _appliedTilt = _vcTilt;
          _appliedZoom = _vcZoom;
          _gmap!.moveCamera(gmaps.CameraUpdate.newCameraPosition(
            gmaps.CameraPosition(
              target:
                  gmaps.LatLng(_vcTarget!.latitude, _vcTarget!.longitude),
              bearing: _vcBearing,
              tilt: _vcTilt,
              zoom: _vcZoom,
            ),
          ));
          dirty = true;
        }
        // Visibility guard (owner video, 2026-11-22): while follow
        // is engaged the puck must stay inside the safe viewport,
        // whatever the estimates do. Project it to screen space;
        // if it sits outside the safe area for over a second, snap
        // the virtual camera back onto the puck.
        if (_gmap != null &&
            now.difference(_lastGuardAt).inMilliseconds >= 500) {
          _lastGuardAt = now;
          final ctrl = _gmap!;
          final pos = _dispPos!;
          ctrl
              .getScreenCoordinate(
                  gmaps.LatLng(pos.latitude, pos.longitude))
              .then((pt) {
            if (!mounted) return;
            final size = MediaQuery.of(context).size;
            final safe = pt.x >= 24 &&
                pt.x <= size.width - 24 &&
                pt.y >= size.height / 2 - 320 &&
                pt.y <= size.height / 2 + 320;
            if (safe) {
              _puckOutSince = null;
            } else {
              _puckOutSince ??= DateTime.now();
              if (DateTime.now().difference(_puckOutSince!) >=
                  const Duration(seconds: 1)) {
                _vcTarget = _dispPos;
                _appliedTarget = null;
                _puckOutSince = null;
              }
            }
          }).catchError((_) {});
        }
      }
    }
    // Pin guarantee (owner, 2026-11-23): if follow is paused -
    // however it happened - while a ride is active or the driver
    // is online searching, the puck may not STAY lost. Project
    // it; if it sits outside the central box for over 1.5 s,
    // follow re-engages by itself and the car returns to the
    // centre of the screen.
    final wantFollow = _activeRide != null || _online;
    final followOff = _activeRide != null ? !_navFollow : _headingUpPaused;
    // A live phase-fit hold (max 3 s, self-expiring) is a
    // deliberate overview, not a lost puck - leave it alone.
    final fitHeld =
        _camHoldUntil != null && now.isBefore(_camHoldUntil!);
    if (!mapOrbitEnabled &&
        _gmap != null &&
        _dispPos != null &&
        wantFollow &&
        followOff &&
        !fitHeld &&
        now.difference(_lastGuardAt).inMilliseconds >= 500) {
      _lastGuardAt = now;
      final ctrl = _gmap!;
      final pos = _dispPos!;
      ctrl
          .getScreenCoordinate(gmaps.LatLng(pos.latitude, pos.longitude))
          .then((pt) {
        if (!mounted) return;
        final size = MediaQuery.of(context).size;
        final safe = pt.x >= 24 &&
            pt.x <= size.width - 24 &&
            pt.y >= size.height / 2 - 320 &&
            pt.y <= size.height / 2 + 320;
        if (safe) {
          _puckOutSince = null;
        } else {
          _puckOutSince ??= DateTime.now();
          if (DateTime.now().difference(_puckOutSince!) >=
              const Duration(milliseconds: 1500)) {
            _puckOutSince = null;
            setState(() {
              _navFollow = true;
              _headingUpPaused = false;
            });
            _camHoldUntil = null;
            _vcSeeded = false;
          }
        }
      }).catchError((_) {});
    }
    if (dirty && mounted) setState(() {});
  }

  /// The driver's own car markers. Flag OFF: the gold top-view
  /// puck exactly as before. Flag ON: the twelve-frame VIP car,
  /// always standing upright (billboard) in the frame the camera
  /// sees - no automatic top view (555) - over a flat ground
  /// shadow glued to the road; until its sprites load the puck
  /// stands in, never a guessed shape.
  Set<gmaps.Marker> _ownCarMarkers() {
    final pos =
        gmaps.LatLng(_dispPos!.latitude, _dispPos!.longitude);
    if (mapOrbitEnabled) {
      final vip = _vipIcons[_vipKey];
      if (vip != null) {
        return {
          if (_vipShadowIcon != null)
            gmaps.Marker(
              markerId: const gmaps.MarkerId('own-car-shadow'),
              position: pos,
              icon: _vipShadowIcon!,
              anchor: const Offset(0.5, 0.5),
              // The shadow asset's long axis is horizontal; +90
              // lays it along the heading on the map plane.
              rotation: _markerBearing + 90,
              flat: true,
              consumeTapEvents: false,
              zIndexInt: 2,
            ),
          gmaps.Marker(
            markerId: const gmaps.MarkerId('own-car'),
            position: pos,
            icon: vip.$1,
            anchor: vip.$2,
            rotation: 0,
            flat: false,
            zIndexInt: 3,
          ),
        };
      }
    }
    return {
      gmaps.Marker(
        markerId: const gmaps.MarkerId('own-car'),
        position: pos,
        icon: _puckTop ?? gmaps.BitmapDescriptor.defaultMarker,
        anchor: _puckAnchor,
        rotation: _markerBearing,
        flat: true,
        zIndex: 3,
      ),
    };
  }

  /// (Re)render the target pin + own car for the current zoom step
  /// (unified policy) — at load and on camera idle, never mid-gesture.
  Future<void> _ensureDriverIcons() async {
    final step = quantScale(markerScale(_zoom));
    if ((step == _iconStep &&
            _targetIcon != null &&
            _puckNight == S.dark &&
            (!mapOrbitEnabled || _vipStep == step)) ||
        _iconLoading) {
      return;
    }
    _iconLoading = true;
    if (!_pinIconSets.containsKey(step)) {
      final frames = await bouncingPinFrames(scale: pinScaleFor(_zoom));
      if (frames.isNotEmpty) _pinIconSets[step] = frames.first;
    }
    // Puck size law: HALF the settled overlay width (owner's
    // field verdict on the first engine build, 2026-11-21: the
    // car covered several blocks - «صغّرها للنصف»). Width 26-44 dp
    // across zoom, rendered as in-engine marker frames.
    final w =
        (37 * math.pow(2, 0.12 * (_zoom - 15.5))).clamp(26, 44).toDouble();
    _puckNight = S.dark;
    if (_puckNight) {
      final beamed =
          await morphCarIconBeamed('assets/images/car-morph-0.png', w);
      _puckTop = beamed.$1;
      _puckAnchor = Offset(0.5, beamed.$2);
    } else {
      _puckTop = await morphCarIcon('assets/images/car-morph-0.png', w);
      _puckAnchor = const Offset(0.5, 0.5);
    }
    _iconLoading = false;
    _iconStep = step;
    _targetIcon = _pinIconSets[step] ?? _targetIcon;
    if (mounted) setState(() {});
    _ensureVipIcons(step);
  }

  LatLng _ll(Map<String, dynamic> p) =>
      LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble());

  /// Route + framing for the active ride on the driver map (owner,
  /// 2026-11-19: «لم يظهر المسار ولم يظهر الزوم»). Target = pickup
  /// until the trip starts, then the dropoff. Refetched on a phase
  /// change (with a camera fit), after 80 m of movement, or 25 s.
  Future<void> _syncOfferRoute() async {
    if (_activeRide != null || _offers.isEmpty || _myPos == null) {
      if (_offerRoute.isNotEmpty || _offerTarget != null) {
        setState(() {
          _offerRoute = [];
          _offerTarget = null;
          _offerRouteFor = null;
          _offerApproachM = null;
        });
      }
      return;
    }
    final offer = _offers.first as Map<String, dynamic>;
    final offerId = (offer['offerId'] as num).toInt();
    if (_offerRouteFor == offerId) return;
    _offerRouteFor = offerId;
    final ride = offer['ride'] as Map<String, dynamic>;
    final target = _ll(ride['pickup'] as Map<String, dynamic>);
    final me = _myPos!;
    try {
      final r = await fetchRoute(me, target);
      if (!mounted || _offerRouteFor != offerId || _activeRide != null) return;
      setState(() {
        _offerRoute = r.points;
        _offerTarget = target;
        _offerApproachM = r.distanceM;
      });
    } catch (_) {
      if (!mounted || _offerRouteFor != offerId || _activeRide != null) return;
      setState(() {
        _offerRoute = [me, target];
        _offerTarget = target;
        _offerApproachM = null;
      });
    }
  }

  Future<void> _syncRideRoute() async {
    final ride = _activeRide;
    if (ride == null) {
      if (_rideRoute.isNotEmpty || _rideTarget != null) {
        setState(() {
          _rideRoute = [];
          _rideTarget = null;
          _routePhase = null;
          _lastFitKey = null;
          _routeSteps = [];
          _nextStep = null;
          _navPos = null;
          _offRoute = false;
          _trail.clear();
        });
      }
      _lastNavPt = null;
      if (_navFollow) {
        // Ride over: hand the camera back flat + north-up.
        _navFollow = false;
        _navKick?.cancel();
        _routeHeading = null;
        _vcSeeded = false;
        final me = _myPos;
        if (me != null) {
          _markSelfCam();
          _gmap?.animateCamera(gmaps.CameraUpdate.newCameraPosition(
            gmaps.CameraPosition(
              target: gmaps.LatLng(me.latitude, me.longitude),
              bearing: 0,
              tilt: 0,
              zoom: 15.5,
            ),
          ));
        }
      }
      return;
    }
    final me = _myPos;
    if (me == null) return;
    final status = ride['status'] as String;
    final target = _ll(
        (status == 'started' ? ride['dropoff'] : ride['pickup'])
            as Map<String, dynamic>);
    final phase = '${ride['id']}:$status';
    final phaseChanged = phase != _routePhase;
    final moved = _routeFrom == null ||
        Geolocator.distanceBetween(me.latitude, me.longitude,
                _routeFrom!.latitude, _routeFrom!.longitude) >
            80;
    final stale = _routeAt == null ||
        DateTime.now().difference(_routeAt!).inSeconds > 25;
    // Deviation: more than 50 m off the drawn line forces an instant
    // refetch (10 s anti-thrash), on top of the phase/80 m/25 s rules.
    var forced = false;
    if (_rideRoute.length >= 2 &&
        projectOnRoute(_rideRoute, me).offRouteM > 50) {
      forced = _lastForcedRouteAt == null ||
          DateTime.now().difference(_lastForcedRouteAt!).inSeconds > 10;
    }
    if (!phaseChanged && !moved && !stale && !forced) {
      _updateNav();
      return;
    }
    if (forced) _lastForcedRouteAt = DateTime.now();
    _routePhase = phase;
    _routeFrom = me;
    _routeAt = DateTime.now();
    // Fit the camera only when the route TARGET changes (accept ->
    // pickup once, started -> dropoff once); arriving/arrived keep
    // the same pickup target and must not re-frame (2026-11-30).
    final fitKey = '${ride['id']}:${status == 'started' ? 'dropoff' : 'pickup'}';
    final fitNeeded = fitKey != _lastFitKey;
    try {
      final r = await fetchRoute(me, target);
      if (!mounted || _activeRide == null) return;
      setState(() {
        _rideRoute = r.points;
        _routeJustChanged = true;
        _rideTarget = target;
        _routeSteps = r.steps;
      });
      if (fitNeeded) {
        _lastFitKey = fitKey;
        _fitRoute();
      }
      _updateNav();
    } catch (_) {
      // straight-line fallback: the driver still sees a line + framing
      if (!mounted || _activeRide == null) return;
      setState(() {
        _rideRoute = [me, target];
        _routeJustChanged = true;
        _rideTarget = target;
        _routeSteps = [];
      });
      if (fitNeeded) {
        _lastFitKey = fitKey;
        _fitRoute();
      }
      _updateNav();
    }
  }

  /// Recompute the navigation state from the latest GPS position:
  /// the snapped on-road position, the next maneuver + its distance,
  /// the off-route flag, and the driven-trail recording.
  void _updateNav() {
    final me = _myPos;
    if (me == null || _activeRide == null || _rideRoute.length < 2) {
      _lastNavPt = null; // next ride's first fix re-arms the follow
      if (_nextStep != null || _navPos != null || _offRoute) {
        setState(() {
          _nextStep = null;
          _navPos = null;
          _offRoute = false;
        });
      }
      return;
    }
    final pr = projectOnRoute(_rideRoute, me);
    _alongM = pr.distAlongM;
    if (_routeJustChanged) {
      // a new route re-bases route space: the displayed along
      // restarts from the car's projected point on the new line.
      _routeJustChanged = false;
      _dispAlongM = _alongM;
      _glideAlongFrom = _alongM;
      _glideAlongTo = _alongM;
    }
    RouteStep? next;
    var dist = 0.0;
    if (_routeSteps.isNotEmpty) {
      var acc = 0.0;
      for (final s in _routeSteps) {
        if (acc > pr.distAlongM + 3) {
          next = s;
          dist = acc - pr.distAlongM;
          break;
        }
        acc += s.distanceM;
      }
      if (next == null && _routeSteps.last.type == 'arrive') {
        next = _routeSteps.last;
        dist = acc - pr.distAlongM;
        if (dist < 0) dist = 0;
      }
    }
    // trail: one point every 25 m, capped - sent with the completion
    if (_trail.isEmpty ||
        (haversineM(_trail.last, me) >= 25 && _trail.length < 500)) {
      _trail.add(me);
    }
    // Travel bearing from consecutive snapped positions (>=8 m
    // apart, so a standstill never spins the car). The FIRST nav
    // computation of a ride also switches the follow camera on; a
    // manual pan pauses it and only the my-location button (or the
    // next ride) resumes it.
    final snap = pr.offRouteM <= 60 ? pr.point : me;
    // The route's own heading at the snapped point: the stable
    // direction of travel for the follow camera, even standing
    // still (GPS bearing jitters too much at a standstill).
    if (_rideRoute.length >= 2) {
      final i = pr.segIndex.clamp(0, _rideRoute.length - 2);
      _routeHeading = Geolocator.bearingBetween(
          _rideRoute[i].latitude,
          _rideRoute[i].longitude,
          _rideRoute[i + 1].latitude,
          _rideRoute[i + 1].longitude);
    }
    final prevNav = _lastNavPt;
    var movedFar = false;
    if (prevNav != null && haversineM(prevNav, snap) >= 8) {
      _carBearing = Geolocator.bearingBetween(
          prevNav.latitude, prevNav.longitude, snap.latitude, snap.longitude);
      // Derived speed (the backup when the fix carries none).
      final at = DateTime.now();
      if (_lastNavAt != null) {
        final secs = at.difference(_lastNavAt!).inMilliseconds / 1000.0;
        if (secs > 0.3) _lastSpeedMps = haversineM(prevNav, snap) / secs;
      }
      _lastNavAt = at;
      _lastNavPt = snap;
      movedFar = true;
    } else if (prevNav == null) {
      _lastNavPt = snap;
      _lastNavAt = DateTime.now();
      _navFollow = true;
    } else if (_lastNavAt != null &&
        DateTime.now().difference(_lastNavAt!).inSeconds >= 2) {
      _lastSpeedMps = 0; // no real movement for 2 s: we are still
    }
    // Fused display heading: at speed the movement bearing rules;
    // below it the route tangent (stable); at a standstill the
    // bearing simply holds - the puck never spins in place.
    if (movedFar || _lastSpeedMps >= 3) {
      _fuseBearing(_carBearing, 0.45);
    } else if (_routeHeading != null) {
      _fuseBearing(_routeHeading!, 0.15);
    }
    setState(() {
      _navPos = pr.offRouteM <= 60 ? pr.point : null;
      _offRoute = pr.offRouteM > 50;
      _nextStep = next;
      _distToStepM = dist;
    });
    _feedDisplay(snap, alongM: _alongM);
  }

  String _fmtDist(double m) {
    if (m < 1000) return '${(m / 10).round() * 10} م';
    return '${(m / 1000).toStringAsFixed(1)} كم';
  }

  String _instructionAr(RouteStep s) {
    final mod = s.modifier ?? '';
    switch (s.type) {
      case 'turn':
        switch (mod) {
          case 'left':
            return 'انعطف يساراً';
          case 'right':
            return 'انعطف يميناً';
          case 'slight left':
            return 'اتجه قليلاً لليسار';
          case 'slight right':
            return 'اتجه قليلاً لليمين';
          case 'sharp left':
            return 'انعطف بحدة لليسار';
          case 'sharp right':
            return 'انعطف بحدة لليمين';
          case 'uturn':
            return 'اعمل نصف دورة';
          default:
            return 'انعطف';
        }
      case 'roundabout':
      case 'rotary':
        return s.exit != null
            ? 'في الدوار اخرج من المخرج ${s.exit}'
            : 'ادخل الدوار وواصل';
      case 'fork':
        if (mod == 'left') return 'خليك على اليسار';
        if (mod == 'right') return 'خليك على اليمين';
        return 'اتبع الطريق الرئيسي';
      case 'merge':
        return 'اندمج مع الطريق';
      case 'end of road':
        if (mod == 'left') return 'في نهاية الطريق انعطف يساراً';
        if (mod == 'right') return 'في نهاية الطريق انعطف يميناً';
        return 'الطريق يكمل بالانعطاف';
      case 'ramp':
        return 'خذ المنحدر';
      case 'depart':
        return 'انطلق';
      case 'arrive':
        return 'وصلت إلى الوجهة';
      default:
        return 'واصل مستقيماً';
    }
  }

  IconData _stepIcon(RouteStep s) {
    final mod = s.modifier ?? '';
    switch (s.type) {
      case 'turn':
        switch (mod) {
          case 'left':
            return Icons.turn_left;
          case 'right':
            return Icons.turn_right;
          case 'slight left':
            return Icons.turn_slight_left;
          case 'slight right':
            return Icons.turn_slight_right;
          case 'sharp left':
            return Icons.turn_sharp_left;
          case 'sharp right':
            return Icons.turn_sharp_right;
          case 'uturn':
            return Icons.u_turn_left;
          default:
            return Icons.alt_route;
        }
      case 'roundabout':
      case 'rotary':
        return Icons.rotate_right;
      case 'depart':
        return Icons.navigation;
      case 'arrive':
        return Icons.flag;
      default:
        return Icons.arrow_upward;
    }
  }

  Widget _navBanner() {
    if (_offRoute) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: T.ink.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFFB300), width: 1),
        ),
        child: const Row(children: [
          Icon(Icons.alt_route, color: Color(0xFFFFB300), size: 21),
          SizedBox(width: 10),
          Expanded(
            child: Text('راك خارج المسار — نعاودو حساب الطريق…',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5)),
          ),
        ]),
      );
    }
    final s = _nextStep!;
    final text = s.type == 'arrive'
        ? 'الوجهة بعد ${_fmtDist(_distToStepM)}'
        : 'بعد ${_fmtDist(_distToStepM)} ${_instructionAr(s)}'
            '${s.name.isNotEmpty ? ' — ${s.name}' : ''}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: T.ink.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.gold, width: 1),
      ),
      child: Row(children: [
        Icon(_stepIcon(s), color: T.gold, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14)),
        ),
      ]),
    );
  }

  void _fitRoute() {
    final c = _gmap;
    if (c == null || _rideRoute.isEmpty) return;
    var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
    for (final p in [..._rideRoute, if (_myPos != null) _myPos!]) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    _markSelfCam();
    c.animateCamera(gmaps.CameraUpdate.newLatLngBounds(
        gmaps.LatLngBounds(
            southwest: gmaps.LatLng(minLat, minLng),
            northeast: gmaps.LatLng(maxLat, maxLng)),
        90));
    // The phase-change overview holds briefly, then the navigation
    // follow takes the camera back over (owner's two orders, kept).
    _camHoldUntil = DateTime.now().add(const Duration(seconds: 3));
    _vcSeeded = false; // follow re-seeds from the fit's end state
    // When the hold expires, hand the camera to the follow even if
    // no new GPS fix has arrived - a stationary driver must not
    // stay stuck on the overview (field finding 2026-11-20: the
    // fake-ride test never tilted while he tapped through phases).
    _navKick?.cancel();
    _navKick = Timer(const Duration(seconds: 3), () {
      if (mounted && _activeRide != null && _navFollow) {
        _driveNavCamera(force: true);
      }
    });
  }

  /// Engage (or re-engage) the navigation follow: the frame
  /// ticker takes the camera over from wherever it is now and
  /// eases it into the follow state - no animateCamera jump, no
  /// fight with the phase fit (the fit's hold still applies).
  void _driveNavCamera({bool force = false}) {
    if (force) _camHoldUntil = null;
    _vcSeeded = false;
  }

  /// The driver's own position for the map (the publishing stream is
  /// separate and only runs while online).
  /// Staged acceptance for driver fixes (2026-11-21): a fix older
  /// than 30 s is a stale system handout and is never used; the
  /// first placement accepts <=300 m; a coarse placement (>65 m)
  /// is only replaced by a strictly better fix; a precise
  /// placement accepts fixes up to 65 m so the car never freezes
  /// mid-drive waiting for a perfect fix.
  bool _acceptFix(Position pos) {
    if (DateTime.now().difference(pos.timestamp).inSeconds > 30) {
      return false;
    }
    final acc = pos.accuracy;
    if (_myPos == null) return acc <= 300;
    if (_myAcc > 65) return acc <= 300 && acc < _myAcc;
    return acc <= 65;
  }

  Future<void> _initMyPos() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      // Same location-delay fix as the passenger side (2026-11-20):
      // seed from the fresh last-known position, stream first - no
      // blocking high-accuracy await before the map gets a position.
      // distanceFilter 5 m (was 20) feeds the navigation follow
      // camera often enough to glide.
      //
      // STAGED GUARD (2026-11-21, field failure): the seed carried NO
      // accuracy check while the stream rejected every fix >30 m, so
      // indoors a coarse seed (hundreds of metres off, from the
      // system's cached fused position) placed the car far away and
      // no later fix could ever correct it. Now the seed must pass
      // <=300 m too, and the stream runs the staged _acceptFix.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null &&
          last.accuracy <= 300 &&
          DateTime.now().difference(last.timestamp).inMinutes < 5 &&
          mounted) {
        _myAcc = last.accuracy;
        setState(() => _myPos = LatLng(last.latitude, last.longitude));
        _feedDisplay(LatLng(last.latitude, last.longitude));
      }
      _posWatch = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 5),
      ).listen((pos) {
        if (!_acceptFix(pos)) return;
        _myAcc = pos.accuracy;
        if (pos.speed >= 0) {
          _lastSpeedMps = pos.speed;
          _gpsSpeedMps = pos.speed;
        }
        if (mounted) {
          setState(() => _myPos = LatLng(pos.latitude, pos.longitude));
          if (_activeRide == null) {
            // Idle: the puck glides to the raw fix; the heading
            // follows real movement (>=5 m steps, firm weight so
            // the car squares up to the road quickly - owner video
            // 2026-11-21 showed a slow settle).
            final p = LatLng(pos.latitude, pos.longitude);
            final prev = _glideTo;
            if (prev != null && haversineM(prev, p) >= 5) {
              _fuseBearing(bearingDeg(prev, p), 0.55);
            }
            _feedDisplay(p);
          }
          _syncRideRoute();
          _completionPrompts();
        }
      }, onError: (_) {
        // Dead watch stream: resubscribe instead of staying
        // location-blind until a restart (2026-11-24).
        _watchRetry?.cancel();
        _watchRetry = Timer(const Duration(seconds: 5), () {
          if (!mounted) return;
          _posWatch?.cancel();
          _posWatch = null;
          _initMyPos();
        });
      });
    } catch (_) {
      // the map still opens on El Menia centre
    }
  }

  Widget _glassHint(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: S.card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: S.shadow,
      ),
      child: Text(text,
          textAlign: TextAlign.center,
          style:  TextStyle(
              fontSize: 13.5, fontWeight: FontWeight.w700, color: S.text)),
    );
  }

  /// One slim glass strip: today's net, wallet balance, trips,
  /// acceptance - plus the vehicle/rating line and hot zones.
  Widget _statsStrip() {
    final veh = _status?['vehicle'] as Map<String, dynamic>?;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: S.card,
        borderRadius: BorderRadius.circular(18),
        boxShadow: S.shadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              _statCell('صافي اليوم', formatDzd(_netTodayCentimes)),
              _statCell('المحفظة',
                  formatDzd((_wallet?['balanceCentimes'] as num?)?.toInt() ?? 0)),
              _statCell('رحلات اليوم', '${_status?['todayTrips'] ?? 0}'),
              _statCell('القبول',
                  ((_status?['acceptance'] as Map?)?['rate']) == null
                      ? '—'
                      : '${(_status!['acceptance'] as Map)['rate']}%'),
            ],
          ),
          if (veh != null || _rating != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (veh != null)
                  Expanded(
                    child: Text(
                      '${veh['make'] ?? ''} ${veh['model'] ?? ''} • ${veh['color'] ?? ''} • ${veh['plate'] ?? ''}',
                      style:
                           TextStyle(fontSize: 12, color: S.muted),
                    ),
                  ),
                if (_rating != null)
                  Text(
                    '★ ${(_rating!['average'] as num?)?.toStringAsFixed(1) ?? '—'} (${_rating!['count'] ?? 0})',
                    style: const TextStyle(
                        fontSize: 12,
                        color: T.goldDeep,
                        fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ],
          if (_hotZones.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const HeatmapScreen()),
              ),
              child: Row(
                children: [
                  const Icon(Icons.whatshot, size: 15, color: T.danger),
                  const SizedBox(width: 5),
                   Text('طلب مرتفع:',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(_hotZones.join(' · '),
                        style:
                            const TextStyle(fontSize: 12, color: T.goldDeep)),
                  ),
                 ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statCell(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(label,
              style:  TextStyle(fontSize: 11, color: S.muted)),
          const SizedBox(height: 2),
          Text(value,
              style:  TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
        ],
      ),
    );
  }

  /// The ONLY bottom control (owner, 2026-11-18): a SLIDE toggle -
  /// drag the knob across to go online / offline. No tap-to-toggle.
  Widget _slideToggle() {
    final on = _online;
    final enabled = !_busy && _activeRide == null;
    const h = 58.0;
    const knob = 50.0;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: LayoutBuilder(
        builder: (ctx, cons) {
          final maxDx = cons.maxWidth - knob - 8;
          final restP = on ? 1.0 : 0.0;
          final p = (_dragP ?? restP).clamp(0.0, 1.0);
          return GestureDetector(
            onHorizontalDragUpdate: enabled
                ? (d) => setState(() =>
                    _dragP = ((d.localPosition.dx - knob / 2 - 4) / maxDx)
                        .clamp(0.0, 1.0))
                : null,
            onHorizontalDragEnd: enabled
                ? (_) {
                    final target = on ? (p < 0.45 ? false : true) : (p > 0.55 ? true : false);
                    setState(() => _dragP = null);
                    if (target != on) _toggleOnline(target);
                  }
                : null,
            child: Container(
              height: h,
              decoration: BoxDecoration(
                gradient: on
                    ? const LinearGradient(
                        colors: [Color(0xFF00B248), Color(0xFF00E676)])
                    : null,
                color: on ? null : const Color(0xFFE3E6EC),
                borderRadius: BorderRadius.circular(999),
                boxShadow: S.shadow,
              ),
              child: Stack(
                children: [
                  Center(
                    child: Text(
                      on ? 'متصل — اسحب لليسار للإيقاف' : 'اسحب لليمين للاتصال',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: on ? Colors.white : S.muted),
                    ),
                  ),
                  Positioned(
                    left: 4 + p * maxDx,
                    top: 4,
                    child: Container(
                      width: knob,
                      height: knob,
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle),
                      child: Icon(Icons.power_settings_new,
                          size: 24,
                          color: on ? T.emeraldDeep : Colors.grey),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The driver menu under the hamburger (owner, 2026-11-18): the
  /// driver pages live here now - wallet, earnings, heat map,
  /// destination, documents, my rides, logout.
  Widget _menuPanel() {
    Widget item(IconData icon, String label, VoidCallback go,
        {Color? color}) {
      return InkWell(
        onTap: () {
          setState(() => _menuOpen = false);
          go();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color ?? T.goldDeep),
              const SizedBox(width: 12),
              Text(label,
                  style:  TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: color ?? S.text)),
            ],
          ),
        ),
      );
    }

    return Positioned(
      top: 86,
      right: 14,
      width: 248,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: menuGlassDeco(radius: 22),
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
            // The menu outgrew the screen (17 items + strips): cap
            // its height and let it scroll, or the last entries
            // (appearance, logout) fall off-screen (owner, 2026-11-28).
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height - 110),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: SingleChildScrollView(
                child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_champion != null)
                ChampionStrip(champion: _champion!, mine: _championMine),
              if (_demandActive != null || _demandNext != null)
                DemandStrip(active: _demandActive, next: _demandNext),
              item(Icons.account_balance_wallet, 'المحفظة', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverWalletScreen()));
              }),
              item(Icons.bar_chart, 'مداخيلي', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const EarningsScreen()));
              }),
              item(Icons.map, 'خريطة الطلب', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const HeatmapScreen()));
              }),
              item(Icons.navigation, 'وجهتي', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverDestScreen()));
              }),
              item(Icons.folder_open, 'وثائقي', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverDocsScreen()));
              }),
              item(Icons.manage_accounts, 'تعديل معلوماتي', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverProfileEditScreen()));
              }),
              item(Icons.history, 'رحلاتي', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverRidesScreen()));
              }),
              item(Icons.event_available, 'الحجوزات المسبقة', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverBookingsScreen()));
              }),
              item(Icons.card_membership, 'عروض الاشتراكات', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriverOffersScreen()));
              }),
              item(Icons.explore, 'دليل المنيعة', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DirectoryScreen()));
              }),
              item(Icons.location_city, 'مدينتي اليوم', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const CityScreen()));
              }),
              item(Icons.handshake, 'عروض السائقين', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const PartnersScreen()));
              }),
              item(Icons.quiz, 'تحدي المنيعة', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const QuizScreen()));
              }),
              item(Icons.sports_esports, 'السياقة الذهبية', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DriveGameScreen()));
              }),
              item(Icons.auto_awesome, 'علاش وصلني؟', () {
                BenefitsDialog.show(context, 'driver');
              }),
              item(Icons.radio, 'راديو وصلني', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const RadioScreen()));
              }),
              item(Icons.library_music, 'مشغّل MP3', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const Mp3Screen()));
              }),
              // Terms/policy entry REMOVED from this menu (owner,
              // 2026-12-03): reachable from the profile-gate consent
              // link only; wording governed from the admin app.
              // Admin settings REMOVED from the main app for good
              // (owner, 2026-11-20): administration lives only in
              // the separate admin app.
              item(Icons.brightness_6, 'المظهر', () {
                setState(() => _menuOpen = false);
                showAppearanceSheet(context);
              }),
              item(Icons.person_off_outlined, 'حذف الحساب', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        DeleteAccountScreen(onDeleted: widget.onLogout)));
              }, color: T.danger),
              item(Icons.logout, 'تسجيل الخروج', widget.onLogout),
              const VersionLabel(),
            ],
                ),
              ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }


  Widget _header() {
    final veh = _status?['vehicle'] as Map<String, dynamic>?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
             Text('وضع السائق',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: S.text)),
            const Spacer(),
            IconButton(
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout, color: T.danger, size: 21),
            ),
          ],
        ),
        if (veh != null)
          Text(
            '${veh['make'] ?? ''} ${veh['model'] ?? ''} • ${veh['color'] ?? ''} • ${veh['plate'] ?? ''}',
            style:  TextStyle(fontSize: 13, color: S.muted),
          ),
        if (_rating != null && (_rating!['count'] as num? ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              children: [
                const Icon(Icons.star, size: 15, color: T.gold),
                const SizedBox(width: 4),
                Text(
                  '${(_rating!['average'] as num?)?.toStringAsFixed(1) ?? ''} (${_rating!['count']} تقييم)',
                  style:  TextStyle(fontSize: 12.5, color: S.muted, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _banner(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w700)),
    );
  }

  /// The result notice shows for 10 seconds, then disappears on its
  /// own (owner, 2026-11-21). Errors are NOT auto-dismissed.
    // Passenger contact actions (owner, 2026-11-21): one-tap call to
  // the passenger (parity with the passenger side) + the in-app
  // ride chat.
  Future<void> _call(String phone) async {
    final ok = await launchUrl(Uri.parse('tel:$phone'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح الاتصال')));
    }
  }

  /// Notification routing (owner fix list, 2026-11-28): a bell
  /// tap or a tray-push tap lands on what the notification is
  /// about - the chat for the current ride, the wallet for a
  /// top-up result, the home (offers) for everything else.
  void _navFromNotification(String kind, Map<String, dynamic> data) {
    final rideId = int.tryParse('${data['rideId'] ?? ''}');
    if (kind == 'chat_message' &&
        rideId != null &&
        _activeRide != null &&
        (_activeRide!['id'] as num?)?.toInt() == rideId) {
      final passenger =
          _activeRide!['passenger'] as Map<String, dynamic>?;
      _openRideChat(rideId, passenger?['fullName']?.toString() ?? 'الراكب',
          passenger?['phone']?.toString() ?? '');
    } else if (kind.startsWith('topup')) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => const DriverWalletScreen()));
    }
  }

  void _openRideChat(int rideId, String peerName, String peerPhone) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RideChatScreen(
            rideId: rideId,
            peerName: peerName,
            isDriver: true,
            peerPhone: peerPhone)));
  }

  void _armNoticeTimer() {
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  /// The red error banner auto-dismisses after 10 s too (owner,
  /// 2026-11-28: the "ride taken by another driver" banner stayed
  /// on screen forever). Mirrors _armNoticeTimer.
  void _armErrorTimer() {
    _errorTimer?.cancel();
    if (!mounted) return;
    _errorTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _error = null);
    });
  }

  /// The ride-result notice as GREEN GLASSMORPHISM (owner, 2026-11-21):
  /// it moved from the top of the map into the bottom zone, directly
  /// above the searching indicator / ride cards.
  Widget _noticeGlass(String text) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: _lite ? 5 : 14, sigmaY: _lite ? 5 : 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: T.emerald.withValues(alpha: 0.20),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: T.emerald.withValues(alpha: 0.55)),
          ),
          child: Row(
            children: [
              const Icon(Icons.check_circle, color: T.emeraldDeep, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: T.emeraldDeep,
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(18)}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: S.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: S.shadow,
      ),
      child: child,
    );
  }

  Widget _field(TextEditingController c, String label, {TextInputType? kb}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        keyboardType: kb,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: S.bg,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _registerCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
           Text('سجّل كسائق',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 6),
           Text('عمّر بيانات السيارة، والإدارة تراجع الطلب قبل التفعيل.',
              style: TextStyle(fontSize: 13.5, color: S.muted)),
          const SizedBox(height: 16),
          _field(_plate, 'رقم اللوحة *'),
          _field(_make, 'نوع السيارة * (مثال: Hyundai)'),
          _field(_model, 'الموديل * (مثال: Accent)'),
          _field(_color, 'اللون *'),
          _field(_year, 'سنة الصنع *', kb: TextInputType.number),
          const SizedBox(height: 4),
          Container(
            decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(16)),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _busy ? null : _register,
              child:  Text('أرسل الطلب',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
            ),
          ),
        ],
      ),
    );
  }

  // Driver-of-the-week strip for the menu (2026-11-26), with my own
  // rank in the champion's week when I am ranked.
  Map<String, dynamic>? _champion;
  Map<String, dynamic>? _championMine;

  Future<void> _loadChampion() async {
    try {
      final c = await getChampion();
      if (!mounted) return;
      setState(() {
        _champion = (c['champion'] as Map?)?.cast<String, dynamic>();
        _championMine = (c['mine'] as Map?)?.cast<String, dynamic>();
      });
    } catch (_) {
      // an extra - absence is the honest state
    }
  }

  // Demand bulletin strip (2026-11-26): active/next peak windows.
  Map<String, dynamic>? _demandActive;
  Map<String, dynamic>? _demandNext;

  Future<void> _loadDemand() async {
    try {
      final d = await getDemand();
      if (!mounted) return;
      setState(() {
        _demandActive = (d['active'] as Map?)?.cast<String, dynamic>();
        _demandNext = (d['next'] as Map?)?.cast<String, dynamic>();
      });
    } catch (_) {
      // an extra - absence is the honest state
    }
  }

  Future<void> _loadContact() async {
    try {
      final cfg = await api.request('GET', '/me/config');
      final phone =
          ((cfg['contact'] as Map?)?['phone'] ?? '').toString().trim();
      if (phone.isNotEmpty && mounted) {
        setState(() => _adminPhone = phone);
      }
    } catch (_) {
      // the pending card simply keeps its refresh button
    }
  }

  /// Admin contact block for the waiting cards (owner, 2026-11-23):
  /// the administration's number, shown LTR, with a one-tap call -
  /// a driver waiting for activation can ring and speed it up.
  Widget _adminContactBlock(String hint) {
    final phone = _adminPhone;
    if (phone == null || phone.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        const SizedBox(height: 12),
        Text(hint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: S.muted)),
        const SizedBox(height: 8),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(phone,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: S.text)),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
              gradient: T.goldGradient,
              borderRadius: BorderRadius.circular(14)),
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
            ),
            onPressed: () => _call(phone),
            icon: const Icon(Icons.call, size: 19, color: T.ink),
            label: const Text('اتصال بالإدارة',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: T.ink)),
          ),
        ),
      ],
    );
  }

  Widget _pendingCard() {
    return _card(
      child: Column(
        children: [
          const Icon(Icons.hourglass_top, size: 44, color: T.goldDeep),
          const SizedBox(height: 12),
           Text('طلبك قيد المراجعة',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 6),
           Text('الإدارة تراجع في طلبك. كي يتأكد، تولي تقدر تتصل وتستقبل العروض.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: S.muted)),
          _adminContactBlock('باش تسرّع التفعيل، اتصل بالإدارة:'),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _busy ? null : _loadAll,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('تحديث الحالة'),
          ),
        ],
      ),
    );
  }

  Widget _rejectedCard() {
    return _card(
      child: Column(
        children: [
          const Icon(Icons.block, size: 44, color: T.danger),
          const SizedBox(height: 12),
           Text('الطلب ترفض',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: S.text)),
          if (_status?['approvalReason'] != null) ...[
            const SizedBox(height: 6),
            Text(_status!['approvalReason'].toString(),
                textAlign: TextAlign.center,
                style:  TextStyle(fontSize: 13.5, color: S.muted)),
          ],
          const SizedBox(height: 6),
           Text('تواصل مع الإدارة لمزيد من التفاصيل.',
              style: TextStyle(fontSize: 13.5, color: S.muted)),
          _adminContactBlock('رقم الإدارة:'),
        ],
      ),
    );
  }

  List<Widget> _offerSection() {
    if (_offers.isEmpty) {
      return [_SearchingCard(onTap: _openBoard, openCount: _openCount)];
    }
    return _offers.map((o) {
      final offer = (o as Map).cast<String, dynamic>();
      final ride = (offer['ride'] as Map).cast<String, dynamic>();
      final total = ((ride['price'] as Map)['total'] as num).toInt();
      final commission = ((ride['price'] as Map)['commission'] as num?)?.toInt() ?? 0;
      final net = total - commission;
      final distKm = ((ride['distanceM'] as num?)?.toDouble() ?? 0) / 1000;
      final expires = DateTime.tryParse(ride['expiresAt']?.toString() ?? '');
      final offered = DateTime.tryParse(offer['offeredAt']?.toString() ?? '');
      double frac = 1;
      int secsLeft = 0;
      if (expires != null && offered != null) {
        final window = expires.difference(offered).inSeconds;
        final left = expires.difference(DateTime.now()).inSeconds;
        secsLeft = left < 0 ? 0 : left;
        if (window > 0) frac = (left / window).clamp(0.0, 1.0);
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: S.hero,
            borderRadius: BorderRadius.circular(24),
            boxShadow: S.shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('طلب جديد',
                      style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  if (distKm > 8)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(999)),
                      child: Text('رحلة طويلة • ${distKm.toStringAsFixed(0)} كم',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: T.ink)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text('صافي أجرتك',
                  style: TextStyle(color: Colors.white54, fontSize: 12.5, fontWeight: FontWeight.w700)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatDzd(net),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: T.gold)),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('${distKm.toStringAsFixed(1)} كم',
                        style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  ),
                ],
              ),
              Text('الإجمالي ${formatDzd(total)} • العمولة ${formatDzd(commission)}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12)),
              const SizedBox(height: 10),
              _routeLine('من', ride['pickup']['label']?.toString() ?? ''),
              const SizedBox(height: 5),
              _routeLine('إلى', ride['dropoff']['label']?.toString() ?? ''),
              if (offer == _offers.first && _offerApproachM != null) ...[
                const SizedBox(height: 5),
                _routeLine('عنك',
                    'الزبون يبعد ${(_offerApproachM! / 1000).toStringAsFixed(1)} كم — المسار مرسوم في الخريطة'),
              ],
              if (offer == _offers.first && _myPos != null) ...[
                const SizedBox(height: 6),
                _offerDirectionLine(ride),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  SizedBox(
                    width: 58,
                    height: 58,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: frac,
                          strokeWidth: 5,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation(T.gold),
                        ),
                        Text('$secsLeft',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 17)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                          gradient: T.goldGradient,
                          borderRadius: BorderRadius.circular(16)),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          minimumSize: const Size.fromHeight(58),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: _busy ? null : () => _respond(offer, true),
                        child: const Text('قبول الرحلة',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: T.ink)),
                      ),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : () => _respond(offer, false),
                  child: const Text('تجاهل',
                      style: TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  /// Relative direction of the pickup vs the driver's heading
  /// (owner fix list, 2026-11-28: a passenger 400 m BEHIND read as
  /// «0.4 كم» with no hint he had to turn around).
  Widget _offerDirectionLine(Map<String, dynamic> ride) {
    final target = _ll(ride['pickup'] as Map<String, dynamic>);
    final brg = Geolocator.bearingBetween(_myPos!.latitude,
        _myPos!.longitude, target.latitude, target.longitude);
    var rel = (brg - _dispBearing) % 360;
    if (rel < 0) rel += 360;
    final String label;
    if (rel <= 45 || rel >= 315) {
      label = 'الزبون قدّامك';
    } else if (rel >= 135 && rel <= 225) {
      label = 'الزبون خلفك — كمّل ودوّر';
    } else if (rel > 45 && rel < 135) {
      label = 'الزبون على يمينك';
    } else {
      label = 'الزبون على يسارك';
    }
    return Row(
      children: [
        Transform.rotate(
          angle: rel * math.pi / 180,
          child: const Icon(Icons.arrow_upward, size: 15, color: T.gold),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.5,
                fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _routeLine(String tag, String label) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(8)),
          child: Text(tag, style: const TextStyle(color: T.gold, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  Widget _activeRideCard() {
    final ride = _activeRide!;
    final passenger = ride['passenger'] as Map<String, dynamic>?;
    final status = ride['status']?.toString() ?? '';
    final total = ((ride['price'] as Map)['total'] as num).toInt();
    // Cash the passenger actually hands over (551): lower than the
    // fare when points/a promo covered part of it - the platform
    // funds the difference into the driver's wallet.
    final charged =
        ((ride['price'] as Map)['charged'] as num?)?.toInt() ?? total;
    // Exact platform-funded part (charged also carries any waiting
    // fee, so total-charged would understate the support).
    final support = (((ride['price'] as Map)['discount'] as num?)?.toInt() ??
            0) +
        (((ride['price'] as Map)['pointsDiscount'] as num?)?.toInt() ?? 0);
    final rideId = (ride['id'] as num).toInt();
    String statusText;
    String? ctaLabel;
    String? ctaTo;
    switch (status) {
      case 'accepted':
        statusText = 'قبلت الرحلة — توجه للراكب';
        ctaLabel = 'بديت التوجه للراكب';
        ctaTo = 'arriving';
        break;
      case 'arriving':
        statusText = 'في الطريق للراكب';
        ctaLabel = 'وصلت عند الراكب';
        ctaTo = 'arrived';
        break;
      case 'arrived':
        statusText = 'وصلت — الراكب يطلع';
        ctaLabel = 'بدء الرحلة';
        ctaTo = 'started';
        break;
      case 'started':
        statusText = 'الرحلة جارية';
        ctaLabel = 'إنهاء الرحلة';
        ctaTo = 'complete';
        break;
      default:
        statusText = status;
    }
    // Proximity gates (owner, 2026-11-23; completion redesigned
    // 2026-11-29): the server refuses a start farther than 200 m
    // from the pickup. Completion is allowed within 400 m of the
    // dropoff, and beyond it when the recorded trail proves the
    // driver passed the dropoff - mirror both here so the button
    // explains itself instead of failing after the tap.
    bool gateBlocked = false;
    String? gateHint;
    if ((ctaTo == 'started' || ctaTo == 'complete') && _myPos != null) {
      final target = (ctaTo == 'started' ? ride['pickup'] : ride['dropoff'])
          as Map<String, dynamic>?;
      final tLat = (target?['lat'] as num?)?.toDouble();
      final tLng = (target?['lng'] as num?)?.toDouble();
      if (tLat != null && tLng != null) {
        final d = Geolocator.distanceBetween(
            _myPos!.latitude, _myPos!.longitude, tLat, tLng);
        if (ctaTo == 'started') {
          if (d > 200) {
            gateBlocked = true;
            gateHint = 'اقترب من الزبون لبدء الرحلة — باقي ${d.round()} م';
          }
        } else if (d > 400) {
          // Beyond the normal radius the trail decides: if it
          // passed within 50 m of the dropoff, the server accepts
          // a proof completion; otherwise keep the button shut.
          var minTrail = double.infinity;
          for (final tp in _trail) {
            final td = Geolocator.distanceBetween(
                tp.latitude, tp.longitude, tLat, tLng);
            if (td < minTrail) minTrail = td;
          }
          if (_trail.length >= 5 && minTrail <= 50) {
            gateHint =
                'بعيد عن الوجهة (${d.round()} م) — الإنهاء يتم بإثبات مسار الرحلة';
          } else {
            gateBlocked = true;
            gateHint = 'اقترب من وجهة الزبون لإنهاء الرحلة — باقي ${d.round()} م';
          }
        }
      }
    }
    // Compact glass card (owner fix list, 2026-11-28 evening): the
    // old full card ate half the screen and hid the car and the
    // route. Now: glass so the map breathes through it, the price
    // as the biggest element, one route line for the current leg,
    // full من/إلى behind «عرض التفاصيل», and after the start the
    // texting button leaves (a driver must not type) - a small
    // call icon stays. The CTA grows once the 200 m gate opens.
    final expanded = _rideCardExpanded && _rideCardForId == rideId;
    final phone = passenger?['phone']?.toString() ?? '';
    final gated = ctaTo == 'started' || ctaTo == 'complete';
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
            sigmaX: _lite ? 5 : 14, sigmaY: _lite ? 5 : 14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: S.card.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: T.gold, width: 1.6),
            boxShadow: S.shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle (owner, 2026-11-28): pull the sheet up
              // from the bottom for the details; it stays where the
              // driver leaves it until he pulls it back down.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    setState(() => _rideCardExpanded = !expanded),
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -250 && !expanded) {
                    setState(() => _rideCardExpanded = true);
                  } else if (v > 250 && expanded) {
                    setState(() => _rideCardExpanded = false);
                  }
                },
                child: Container(
                  height: 18,
                  alignment: Alignment.topCenter,
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: S.muted.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.directions_car,
                      color: T.goldDeep, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(statusText,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                  ),
                  Text(formatDzd(total),
                      style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                          color: T.goldDeep)),
                ],
              ),
              const SizedBox(height: 10),
              if (charged < total) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: T.gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('النقد المطلوب من الراكب: ${formatDzd(charged)}',
                          style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              color: T.goldDeep)),
                      const SizedBox(height: 2),
                      Text(
                          'دعم وصلني: ${formatDzd(support)} — يصلك في محفظتك',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: S.muted)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (passenger != null) ...[
                Row(
                  children: [
                    Icon(Icons.person, size: 18, color: S.muted),
                    const SizedBox(width: 7),
                    Text(passenger['fullName']?.toString() ?? 'راكب',
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: S.text)),
                    const SizedBox(width: 12),
                    Text(phone,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 13.5, color: S.muted)),
                  ],
                ),
                const SizedBox(height: 10),
                if (status == 'started')
                  Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: T.goldDeep)),
                        child: IconButton(
                          icon: const Icon(Icons.call, size: 18),
                          color: S.text,
                          tooltip: 'اتصال بالراكب',
                          onPressed:
                              phone.isEmpty ? null : () => _call(phone),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('اتصال بالراكب',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: S.muted,
                              fontWeight: FontWeight.w700)),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: S.text,
                            side: const BorderSide(color: T.goldDeep),
                            minimumSize: const Size.fromHeight(42),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: phone.isEmpty
                              ? null
                              : () => _call(phone),
                          icon: const Icon(Icons.call, size: 16),
                          label: const Text('اتصال',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5)),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: S.text,
                            side: const BorderSide(color: T.goldDeep),
                            minimumSize: const Size.fromHeight(42),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => _openRideChat(
                              rideId,
                              passenger['fullName']?.toString() ?? 'الراكب',
                              phone),
                          icon: const Icon(Icons.chat, size: 16),
                          label: const Text('مراسلة',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5)),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
              ],
              if (expanded) ...[
                Text('من: ${ride['pickup']['label']}',
                    style: TextStyle(fontSize: 14, color: S.text)),
                const SizedBox(height: 4),
                Text('إلى: ${ride['dropoff']['label']}',
                    style: TextStyle(fontSize: 14, color: S.text)),
              ] else
                Text(
                    status == 'started'
                        ? 'إلى: ${ride['dropoff']['label']}'
                        : 'الالتقاط: ${ride['pickup']['label']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        color: S.muted,
                        fontWeight: FontWeight.w600)),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _rideCardForId = rideId;
                  _rideCardExpanded = !expanded;
                }),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(expanded ? 'إخفاء التفاصيل' : 'عرض التفاصيل',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: S.muted,
                              fontWeight: FontWeight.w700)),
                      Icon(
                          expanded
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_up,
                          size: 18,
                          color: S.muted),
                    ],
                  ),
                ),
              ),
              if (ctaLabel != null) ...[
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                      gradient: T.goldGradient,
                      borderRadius: BorderRadius.circular(16)),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      minimumSize:
                          Size.fromHeight(gated ? (gateBlocked ? 46 : 58) : 52),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: (_busy || gateBlocked)
                        ? null
                        : () => _advance(ctaTo!),
                    child: Text(ctaLabel,
                        style: TextStyle(
                            fontSize: gated && !gateBlocked ? 17.5 : 16,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                  ),
                ),
                if (gateHint != null) ...[
                  const SizedBox(height: 8),
                  Text(gateHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13,
                          color: S.muted,
                          fontWeight: FontWeight.w600)),
                ],
                if (status != 'started') ...[
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _busy ? null : _cancelActiveRide,
                    child: const Text('إلغاء الرحلة',
                        style: TextStyle(
                            color: T.danger,
                            fontSize: 14,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _hintCard(String text) {
    return _card(
      child: Text(text,
          textAlign: TextAlign.center,
          style:  TextStyle(fontSize: 14, color: S.muted, fontWeight: FontWeight.w600)),
    );
  }

}

/// Dynamic "searching for rides" indicator (owner, 2026-11-21): a
/// pulsing gold sonar + «متصل — أبحث عن رحلات» with cycling dots, so
/// the driver FEELS the app is actively looking for rides. Replaces
/// the static waiting hint in the offers section.
class _SearchingCard extends StatefulWidget {
  const _SearchingCard({this.onTap, this.openCount = 0});

  // Owner, 2026-11-30: this card itself opens the open-rides
  // board; openCount feeds its gold «N مفتوحة» badge.
  final VoidCallback? onTap;
  final int openCount;

  @override
  State<_SearchingCard> createState() => _SearchingCardState();
}

class _SearchingCardState extends State<_SearchingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      decoration: BoxDecoration(
        color: S.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: S.shadow,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                final t = _ctrl.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final delay in [0.0, 0.33, 0.66])
                      Opacity(
                        opacity: (1 - ((t + delay) % 1.0)) * 0.5,
                        child: Container(
                          width: 8 + 24 * ((t + delay) % 1.0),
                          height: 8 + 24 * ((t + delay) % 1.0),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: T.gold,
                          ),
                        ),
                      ),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: T.goldDeep,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          Text('متصل — أبحث عن رحلات',
              style: TextStyle(
                  fontSize: 14.5, color: S.text, fontWeight: FontWeight.w700)),
          SizedBox(
            width: 22,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) => Text(
                '.' * ((_ctrl.value * 3).floor() % 4),
                style: TextStyle(
                    fontSize: 14.5, color: S.text, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (widget.openCount > 0) ...[
            const SizedBox(width: 8),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: T.gold,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text('${widget.openCount} مفتوحة',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: T.ink)),
            ),
          ],
          const SizedBox(width: 6),
          Icon(Icons.keyboard_arrow_up, size: 18, color: S.muted),
        ],
      ),
      ),
    );
  }
}
