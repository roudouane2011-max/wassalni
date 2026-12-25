import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle, MethodChannel;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/route_observer.dart';
import '../core/sound.dart';
import '../core/push.dart';
import '../core/app_info.dart';
import '../core/landmarks.dart';
import '../core/gazetteer.dart';
import '../core/ride_api.dart';
import '../core/extras_api.dart';
import 'notifications_screen.dart';
import 'ride_chat_screen.dart';
import 'map_pick_screen.dart';
import '../core/booking_api.dart';
import '../core/live_ws.dart';
import '../core/route_math.dart';
import '../core/ambience.dart';
import '../widgets/ambience_overlays.dart';
import '../widgets/ticker_pill.dart';
import '../widgets/champion_strip.dart';
import '../widgets/benefits_dialog.dart';
import '../widgets/version_label.dart';
import '../widgets/media_bar.dart';
import '../widgets/glass.dart';
import '../core/map_icons.dart';
import '../core/app_features.dart';
import '../core/map_orbit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:latlong2/latlong.dart';
import 'bookings_screen.dart';
import 'my_rides_screen.dart';
import 'profile_screen.dart';
import 'intercity_screen.dart';
import 'subscriptions_screen.dart';
import 'passenger_wallet_screen.dart';
import 'points_screen.dart';
import '../core/points_api.dart';
import 'places_screen.dart';
import 'directory_screen.dart';
import 'city_screen.dart';
import 'quiz_screen.dart';
import 'radio_screen.dart';
import 'mp3_screen.dart';

import 'drive_game_screen.dart';
import 'support_screen.dart';
import 'delete_account_screen.dart';


enum _Phase { choosing, quoted, searching, assigned, inTrip, completed }

/// Passenger home: El Menia map, landmark pickup/dropoff, OSRM route,
/// server-priced ride request, live status polling, receipt.
/// The assigned driver's marker follows his live GPS over WebSocket
/// (src/live.js); the pickup point is the fallback until a fix arrives.
class PassengerHome extends StatefulWidget {
  final Map<String, dynamic> user;
  final VoidCallback onLogout;
  // (No driver-surface switch: entry role decides the surface -
  // owner rule 2026-11-18.)
  final bool driverRegistered;
  const PassengerHome({
    super.key,
    required this.user,
    required this.onLogout,
    this.driverRegistered = false,
  });

  @override
  State<PassengerHome> createState() => _PassengerHomeState();
}

class _PassengerHomeState extends State<PassengerHome>
    with WidgetsBindingObserver, RouteAware, TickerProviderStateMixin {
  gmaps.GoogleMapController? _gmap;
  String? _warmStyle;
  String? _nightStyle;
  // Marker sizes follow the UNIFIED zoom policy (owner-approved
  // 2026-11-19): scale = 2^(0.3 x (zoom - 15.5)), clamped per kind,
  // quantized to 0.05 steps (map_icons.dart). Pin sets are rendered
  // on demand and kept in a small LRU cache (5 sets); car sets are
  // heavier, so they re-render when the camera goes idle.
  final Map<double, List<gmaps.BitmapDescriptor>> _pinSets = {};
  final List<double> _pinLru = [];
  double _pinScale = 1.0;
  bool _pinLoading = false;
  int _pinFrame = 0;
  double _zoom = 13.5;
  double _carStep = 0;
  bool _carLoading = false;
  final Map<double, List<gmaps.BitmapDescriptor>> _liveDaySets = {};
  final Map<double, List<gmaps.BitmapDescriptor>> _liveNightSets = {};
  final Map<double, gmaps.BitmapDescriptor> _greyIconSets = {};
  final Map<double, gmaps.BitmapDescriptor> _goldIconSets = {};

  // Orbit layer + virtual follow camera (Stage B, 2026-12-19,
  // behind features.map_orbit): parity with the driver side -
  // eased bearing/tilt/zoom, forward offset so the car sits in
  // the lower third, free orbit, pause-on-pan + recenter.
  // Flag OFF none of this runs: _pinCamera keeps today's
  // animateCamera pin exactly.
  final OrbitOffset _orbit = OrbitOffset();
  bool _orbitCapturing = false;
  bool _followPaused = false;
  bool _wasInTrip = false;
  LatLng? _gestureStartTarget;
  LatLng? _gestureStartCar;
  Timer? _flagTimer;
  Ticker? _orbitTicker;
  DateTime? _orbitTickLast;
  DateTime? _lastSelfCamAt;
  DateTime? _stillSince;
  LatLng? _camNowTarget;
  double _camNowBearing = 0;
  double _camNowTilt = 0;
  double _camNowZoom = 13.5;
  LatLng? _vcTarget;
  double _vcBearing = 0;
  double _vcTilt = 0;
  double _vcZoom = 15.5;
  bool _vcSeeded = false;
  LatLng? _appliedTarget;
  double _appliedBearing = -999;
  double _appliedTilt = -1;
  double _appliedZoom = -1;
  DateTime _lastCamApplyAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _vipFrame = 0;
  double _vipStep = 0;
  bool _vipLoading = false;
  final Map<String, (gmaps.BitmapDescriptor, Offset)> _vipIcons = {};
  gmaps.BitmapDescriptor? _vipShadowIcon;

  String get _vipKey => '$_vipFrame';

  double get _driverSpeedMps => (_driverSpeedKmh ?? 0) / 3.6;

  bool get _tripStill =>
      _stillSince != null &&
      DateTime.now().difference(_stillSince!).inSeconds >= 3;

  double _desiredTiltBase(bool still) =>
      _lite ? 0.0 : (still ? 35.0 : 45.0);

  /// Load the twelve VIP frames + shadow for the current
  /// zoom step (flag ON);
  /// length from the unified policy (liveCarHFor), scaled like
  /// the driver side so both surfaces show the same car.
  Future<void> _ensureVipIcons(double step) async {
    if (!mapOrbitEnabled || _vipStep == step || _vipLoading) return;
    _vipLoading = true;
    try {
    final length = liveCarHFor(_zoom) * 0.75;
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

  /// Gesture end (flag ON, in trip): pan pauses follow and the
  /// recenter button goes prominent gold; rotate/tilt/pinch
  /// around the car becomes the persistent orbit offset.
  void _finishOrbitGesture() {
    final startT = _gestureStartTarget;
    final startC = _gestureStartCar;
    _gestureStartTarget = null;
    _gestureStartCar = null;
    if (!mapOrbitEnabled ||
        startT == null ||
        startC == null ||
        _driverPos == null ||
        _camNowTarget == null) {
      return;
    }
    final pan = gesturePanDeltaM(
      startTarget: startT,
      endTarget: _camNowTarget!,
      startCar: startC,
      endCar: _driverPos!,
    );
    if (pan > panThresholdM) {
      if (mounted) setState(() => _followPaused = true);
      return;
    }
    _orbit.bearing = arcDelta(_driverBearing, _camNowBearing);
    _orbit.tilt = _camNowTilt - _desiredTiltBase(_tripStill);
    _orbit.zoom =
        _camNowZoom - orbitSpeedZoom(_driverSpeedMps, still: _tripStill);
    _vcSeeded = false;
    if (mounted) setState(() {});
  }

  /// Recenter (flag ON, in trip): reset the orbit offset and
  /// ease back into follow from wherever the camera sits.
  void _recenterTrip() {
    _orbit.reset();
    _followPaused = false;
    _vcSeeded = false;
    if (mounted) setState(() {});
  }

  /// Virtual follow camera (flag ON, in trip): the driver-side
  /// pattern - ease bearing/tilt/zoom/target every frame toward
  /// the desired state instead of animateCamera jumps. Target
  /// sits ahead of the car (lower-third framing, passenger
  /// only). Idle cost when the flag is off or no trip runs.
  void _orbitTick(Duration _) {
    final now = DateTime.now();
    final dt = _orbitTickLast == null
        ? 0.016
        : now.difference(_orbitTickLast!).inMilliseconds / 1000.0;
    _orbitTickLast = now;
    if (!mounted || _gmap == null) return;
    final inTrip = _phase == _Phase.inTrip;
    if (inTrip && !_wasInTrip) {
      // Fresh trip: no inherited orbit or pause.
      _orbit.reset();
      _followPaused = false;
      _vcSeeded = false;
    }
    _wasInTrip = inTrip;
    if (!mapOrbitEnabled || !inTrip || _driverPos == null) return;
    // VIP car frame (rebuild only on change; no automatic top
    // view since 555 - the angled face always stands).
    final frame = carFrameFor(_driverBearing - _camNowBearing, _vipFrame);
    if (frame != _vipFrame) {
      _vipFrame = frame;
      setState(() {});
    }
    if (_followPaused || _orbitCapturing) return;
    if (_driverSpeedMps < 0.5) {
      _stillSince ??= now;
    } else {
      _stillSince = null;
    }
    final still = _tripStill;
    if (!_vcSeeded) {
      _vcTarget = _camNowTarget ?? _driverPos;
      _vcBearing = _camNowBearing;
      _vcTilt = _camNowTilt;
      _vcZoom = _camNowZoom;
      _vcSeeded = true;
    }
    final dBearing = _driverBearing + _orbit.bearing;
    final dTilt =
        (_desiredTiltBase(still) + _orbit.tilt).clamp(0, 60).toDouble();
    final dZoom =
        (orbitSpeedZoom(_driverSpeedMps, still: still) + _orbit.zoom)
            .clamp(14, 19)
            .toDouble();
    final k = 1 - math.exp(-dt / 0.20);
    final kSlow = 1 - math.exp(-dt / 0.55);
    _vcBearing = norm360(_vcBearing + arcDelta(_vcBearing, dBearing) * k);
    _vcTilt += (dTilt - _vcTilt) * kSlow;
    _vcZoom += (dZoom - _vcZoom) * kSlow;
    final dTarget = forwardOffsetTarget(
      car: _driverPos!,
      camBearing: _vcBearing,
      zoom: _vcZoom,
      tilt: _vcTilt,
      screenHeightDp: MediaQuery.of(context).size.height,
    );
    final from = _vcTarget ?? dTarget;
    _vcTarget = LatLng(
      from.latitude + (dTarget.latitude - from.latitude) * k,
      from.longitude + (dTarget.longitude - from.longitude) * k,
    );
    if ((_appliedTarget == null ||
            haversineM(_appliedTarget!, _vcTarget!) > 0.3 ||
            (_vcBearing - _appliedBearing).abs() > 0.2 ||
            (_vcTilt - _appliedTilt).abs() > 0.2 ||
            (_vcZoom - _appliedZoom).abs() > 0.01) &&
        now.difference(_lastCamApplyAt).inMilliseconds >= 33) {
      _lastSelfCamAt = now;
      _lastCamApplyAt = now;
      _appliedTarget = _vcTarget;
      _appliedBearing = _vcBearing;
      _appliedTilt = _vcTilt;
      _appliedZoom = _vcZoom;
      _gmap!.moveCamera(gmaps.CameraUpdate.newCameraPosition(
        gmaps.CameraPosition(
          target: _g(_vcTarget!),
          bearing: _vcBearing,
          tilt: _vcTilt,
          zoom: _vcZoom,
        ),
      ));
    }
  }

  Future<void> _ensurePinSet(double q) async {
    if (_pinSets.containsKey(q) || _pinLoading) return;
    _pinLoading = true;
    final frames = await bouncingPinFrames(scale: q);
    _pinLoading = false;
    _pinSets[q] = frames;
    _pinLru.remove(q);
    _pinLru.add(q);
    while (_pinLru.length > 5) {
      final evict = _pinLru.firstWhere((k) => k != _pinScale,
          orElse: () => _pinLru.first);
      _pinLru.remove(evict);
      _pinSets.remove(evict);
    }
    if (mounted && q == _pinScale) setState(() {});
  }

  /// The destination wears the SAME pin as the pickup (owner,
  /// 2026-11-18) but standing still: frame 0 of the jump cycle.
  gmaps.BitmapDescriptor _staticPinIcon() {
    final set = _pinSets[_pinScale] ??
        (_pinSets.isNotEmpty ? _pinSets.values.first : null);
    if (set != null && set.isNotEmpty) return set.first;
    return _flagIcon ?? gmaps.BitmapDescriptor.defaultMarker;
  }

  gmaps.BitmapDescriptor _currentPinIcon() {
    final set = _pinSets[_pinScale] ??
        (_pinSets.isNotEmpty ? _pinSets.values.first : null);
    if (set != null && set.isNotEmpty) {
      return set[_pinFrame % set.length];
    }
    return gmaps.BitmapDescriptor.defaultMarker;
  }
  Timer? _pinTimer;
  gmaps.BitmapDescriptor? _carIcon;
  gmaps.BitmapDescriptor? _carGreyIcon;
  gmaps.BitmapDescriptor? _glowIcon;
  gmaps.BitmapDescriptor? _flagIcon;

  // Online-drivers layer (searching phase toggle).
  bool _showDrivers = false;
  List<dynamic> _onlineDrivers = [];
  Timer? _driversTimer;

  // Live route driver->pickup (arrival) or driver->dropoff (in-trip),
  // refreshed throttled; drives the ETA chip + the drawn route.
  RouteResult? _liveRoute;
  LatLng? _liveRouteFrom;
  DateTime? _liveRouteAt;

  // Animated live car marker (ping + shadow + night beams), rotated by
  // the real driving bearing; real GPS speed from the driver's phone.
  // Frame sets live in _liveDaySets/_liveNightSets keyed by the
  // quantized zoom step (unified policy).
  int _carFrame = 0;
  Timer? _carTimer;
  double _driverBearing = 0;
  // Lite mode (owner, 2026-11-22): OS low-RAM flag - lighter blur.
  bool _lite = false;
  int? _driverSpeedKmh;

  // Receipt: compliment badges + tip.
  final Set<String> _badges = {};
  int? _tipSelected;
  bool _tipped = false;
  bool _tipBusy = false;

  static gmaps.LatLng _g(LatLng p) => gmaps.LatLng(p.latitude, p.longitude);

  /// (Re)render the car icon sets for the current zoom step
  /// (unified policy). Live frames are 12 bitmaps x 2 (day/night),
  /// so this runs at load and on camera idle, never mid-gesture.
  Future<void> _ensureCarSets() async {
    final step = quantScale(markerScale(_zoom));
    if ((step == _carStep &&
            (!mapOrbitEnabled || _vipStep == step)) ||
        _carLoading) {
      return;
    }
    _carLoading = true;
    final liveH = liveCarHFor(_zoom);
    if (!_liveDaySets.containsKey(step)) {
      _liveDaySets[step] = await liveCarFrames(night: false, carH: liveH);
      _liveNightSets[step] =
          await liveCarFrames(night: true, carH: liveH);
      _greyIconSets[step] = await carMarkerIcon(
          'assets/images/car-marker-grey.png', greyCarHFor(_zoom));
      _goldIconSets[step] = await carMarkerIcon(
          'assets/images/car-marker-gold.png', liveH);
    }
    _carLoading = false;
    _carStep = step;
    _carIcon = _goldIconSets[step];
    _carGreyIcon = _greyIconSets[step];
    if (mounted) setState(() {});
    _ensureVipIcons(step);
  }

  Future<void> _loadMapAssets() async {
    _warmStyle = await rootBundle.loadString('assets/map_styles/warm.json');
    _nightStyle = await rootBundle.loadString('assets/map_styles/night.json');
    _ensurePinSet(pinScaleFor(_zoom));
    _pinScale = pinScaleFor(_zoom);
    await _ensureCarSets();
    _glowIcon = await glowIcon();
    _flagIcon = await flagIcon();
    if (!mounted) return;
    setState(() {});
    _pinTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (mounted && _pinSets.isNotEmpty) {
        setState(() => _pinFrame = (_pinFrame + 1) % 21);
      }
    });
  }

  void _moveCam(LatLng p, double zoom) {
    _gmap?.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(_g(p), zoom));
  }
  _Phase _phase = _Phase.choosing;
  Landmark _pickup = kLandmarks[0];
  Landmark? _dropoff;
  RouteResult? _route;
  bool _quoting = false;
  String? _error;
  Map<String, dynamic>? _ride;
  Timer? _poll;
  int _secondsLeft = 0;
  List<Landmark> _savedPlaces = [];
  int _myStars = 0;
  bool _rated = false;
  bool _ratingBusy = false;
  String _payMethod = 'cash';
  int? _subRidesLeft;
  LiveWs? _live;
  StreamSubscription? _locSub;
  LatLng? _driverPos;
  // Smooth glide: the marker interpolates from its displayed position
  // toward the latest real GPS point instead of teleporting (owner,
  // 2026-11-19). _driverTarget is the real position; _driverPos is
  // what is drawn.
  LatLng? _driverTarget;
  // The driver's last REAL GPS point (route decisions + deviation
  // checks read this; _driverTarget is the display point, snapped
  // onto the route line when the car is near it).
  LatLng? _driverReal;
  LatLng? _glideFrom;
  DateTime? _glideStart;
  static const int _glideMs = 600;
  StreamSubscription<Position>? _posSub;
  Landmark? _gpsPlace;
  // Accuracy (m) of the fix that placed the pin; >65 means the
  // placement is still approximate and better fixes may refine it
  // (staged first-fix, owner-approved location-delay fix 2026-11-20).
  double _gpsAcc = 9999;
  Timer? _locWatchdog;
  Timer? _locRetry;
  bool _posStreamDead = false;
  // Best coarse fix seen while waiting for a placeable one; the
  // watchdog falls back to it instead of showing no location at
  // all (owner field report 2026-11-24).
  Position? _bestCoarse;
  final _sheetCtrl = DraggableScrollableController();
  final _destCtrl = TextEditingController();
  // Forked-plugin side channel for POI taps (name + position).
  static const _poiChannel = MethodChannel('wassalni/poi_details');
  final _destFocus = FocusNode();
  String _destQuery = '';
  bool _menuOpen = false;
  bool _intercityEnabled = false;
  // Online-drivers counter pill (owner, 2026-11-24): admin flag
  // from /me/config features; ON unless switched off.
  bool _driversCountOn = true;
  DayPhase _skyPhase = phaseFor(DateTime.now());
  WeatherNow? _weather;
  Timer? _ambTimer;
  DateTime _weatherAt = DateTime.fromMillisecondsSinceEpoch(0);
  final _promoCtrl = TextEditingController();
  int _promoDiscount = 0;
  String? _promoMsg;
  bool _promoBusy = false;
  // points («نقاطي»): available balance, loaded with the config; the
  // spend switch lives in the quoted phase (cash only, no promo).
  int _pointsAvailable = 0;
  int _pointsToNext = 50;
  bool _pointsLoaded = false;
  bool _usePoints = false;

  int get _pointsUsableNow {
    if (!_usePoints || _payMethod != 'cash' || _promoDiscount > 0) return 0;
    if (_route == null) return 0;
    final total = quoteCentimes(_route!.distanceM);
    final cap = (total * 0.5 / 100).floor();
    final usable = _pointsAvailable < cap ? _pointsAvailable : cap;
    return usable >= 50 ? usable : 0;
  }

  List<Landmark> get _allPlaces =>
      [if (_gpsPlace != null) _gpsPlace!, ...Gazetteer.places, ..._savedPlaces];

  @override
  void initState() {
    super.initState();
    PushService.onOpenMessage =
        (data) => _navFromNotification('${data['kind'] ?? ''}', data);
    PushService.onForegroundMessage = (title, body, data) {
      if (!mounted) return;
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
    WidgetsBinding.instance.addObserver(this);
    _destFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _loadPlaces();
    Gazetteer.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    _loadSubscription();
    _loadConfig();
    _loadMapAssets();
    _initLocation();
    // POI taps (owner batch, 2026-11-20): the forked maps plugin
    // reports the native POI name + position on this side channel -
    // see third_party/FORK-README.md.
    _poiChannel.setMethodCallHandler((call) async {
      if (call.method != 'poiTap') return;
      final a = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
      final lat = (a['lat'] as num?)?.toDouble();
      final lng = (a['lng'] as num?)?.toDouble();
      if (lat == null || lng == null || !mounted) return;
      _onPoiDetails(a['name']?.toString(), LatLng(lat, lng));
    });
    // All online cars visible from the home map (owner, 2026-11-19);
    // the layer stops by itself once his own driver is assigned.
    _startDriversLayer();
    // Benefits popup at first use (owner, 2026-11-28).
    BenefitsDialog.showIfFirstTime(context, 'passenger');
    _restoreSession();
    _refreshAmbience();
    _ambTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) _refreshAmbience();
    });
    // Map-pack kill switch + virtual follow camera (Stage B).
    _orbitTicker = createTicker(_orbitTick)..start();
    refreshMapOrbitFlag().then((_) {
      if (mounted) {
        _ensureCarSets();
        setState(() {});
      }
    });
    _flagTimer = Timer.periodic(const Duration(minutes: 1), (_) async {
      final changed = await refreshMapOrbitFlag();
      if (!changed || !mounted) return;
      if (!mapOrbitEnabled) {
        _orbit.reset();
        _orbitCapturing = false;
        _followPaused = false;
      }
      _ensureCarSets();
      setState(() {});
    });
  }

  // Feature flags from the server (admin-controlled): intercity stays
  // hidden until an admin enables it (owner spec 2026-11-18).
  Future<void> _loadConfig() async {
    try {
      final j = await api.request('GET', '/me/config');
      final f = (j['features'] as Map?)?.cast<String, dynamic>();
      final p = (j['pricing'] as Map?)?.cast<String, dynamic>();
      if (p != null) setQuotePricing(p);
      final sg = (j['surge'] as Map?)?.cast<String, dynamic>();
      setQuoteSurge((sg?['active'] as Map?)?.cast<String, dynamic>());
      if (mounted && f != null) {
        setState(() {
          _intercityEnabled = f['intercity'] == true;
          _driversCountOn = f['drivers_count'] != false;
        });
      }
    } catch (_) {
      // hidden by default - exactly the owner's "hide it for now"
    }
    await _loadPoints();
    _loadChampion();
    _loadEvent();
  }

  // City-event banner (2026-11-26): the nearest event within 3 days,
  // dismissible per event. No event / a failure = no banner.
  Map<String, dynamic>? _event;
  int _eventDismissed = 0;

  Future<void> _loadEvent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _eventDismissed = prefs.getInt('event_dismissed_id') ?? 0;
      final j = await getEvents();
      if (!mounted) return;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      for (final raw in (j['events'] as List?) ?? []) {
        final e = (raw as Map).cast<String, dynamic>();
        final dt = DateTime.tryParse(e['date']?.toString() ?? '');
        if (dt == null) continue;
        final diff = DateTime(dt.year, dt.month, dt.day).difference(today).inDays;
        if (diff >= 0 && diff <= 3) {
          setState(() => _event = e);
          return;
        }
      }
    } catch (_) {
      // an extra - absence is the honest state
    }
  }

  Future<void> _dismissEvent() async {
    final id = (_event?['id'] as num?)?.toInt() ?? 0;
    setState(() => _eventDismissed = id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('event_dismissed_id', id);
  }

  Widget _eventBanner() {
    final e = _event!;
    final dt = DateTime.tryParse(e['date']?.toString() ?? '');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = dt == null
        ? 99
        : DateTime(dt.year, dt.month, dt.day).difference(today).inDays;
    final when = diff == 0
        ? 'اليوم'
        : diff == 1
            ? 'غدوة'
            : diff == 2
                ? 'بعد غدوة'
                : (e['date']?.toString() ?? '');
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: S.glass,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: T.gold.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.celebration, color: T.goldDeep, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e['titleAr']?.toString() ?? '',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                    Text('$when — احجز رحلتك من دروك',
                        style: TextStyle(fontSize: 12, color: S.muted)),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BookingsScreen()),
                ),
                child: const Text('احجز',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: T.goldDeep)),
              ),
              IconButton(
                onPressed: _dismissEvent,
                icon: Icon(Icons.close, size: 18, color: S.muted),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Driver-of-the-week strip for the menu (2026-11-26). A failure or
  // an unconfirmed week just leaves the strip out - never faked.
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

  // Points summary for the glass bar under the ticker (owner-chosen
  // model 1, 2026-11-22) and the spend switch. A failure just hides
  // the bar - numbers are never faked.
  Future<void> _loadPoints() async {
    try {
      final pts = await getPoints();
      if (!mounted) return;
      final prog = (pts['progress'] as Map?)?.cast<String, dynamic>();
      setState(() {
        _pointsAvailable = (pts['available'] as num?)?.toInt() ?? 0;
        _pointsToNext = (prog?['toNext'] as num?)?.toInt() ?? 50;
        _pointsLoaded = true;
      });
    } catch (_) {
      // points are an extra - a failure just hides the bar and switch
    }
  }

  // ---- My location: GPS position, the bouncing golden pin, and the
  // pickup starts from where I actually am (owner spec 2026-11-18).
  // Every failure is VISIBLE - never a silent fallback.
  void _locSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _initLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _locSnack('شغّل خدمة الموقع في هاتفك باش نحدد مكانك');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _locSnack('اسمح بالوصول للموقع باش يظهر مكانك على الخريطة');
        return;
      }
      // Location-delay fix (owner, 2026-11-20): the old flow awaited
      // a blocking high-accuracy getCurrentPosition (up to 12 s)
      // BEFORE subscribing to the stream, so nothing showed while
      // GPS warmed up - and a timeout meant no location at all.
      // Now: seed instantly from the OS last-known position when it
      // is fresh (<5 min), then start the stream first and let the
      // staged guard in _onGps refine the placement as fixes improve.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null &&
          DateTime.now().difference(last.timestamp).inMinutes < 5) {
        _onGps(last);
      }
      _startPosStream();
      // Visible state if no usable fix arrives at all: after
      // 15 s fall back to the best coarse fix seen (approximate
      // beats none), else say so plainly.
      _locWatchdog?.cancel();
      _locWatchdog = Timer(const Duration(seconds: 15), () {
        if (!mounted || _gpsPlace != null) return;
        final coarse = _bestCoarse;
        if (coarse != null) {
          _placeCoarse(coarse);
          _locSnack('موقعك تقريبي الآن — نكمل تحديده بدقة');
        } else {
          _locSnack('تعذّر تحديد موقعك الآن — الخريطة على وسط المدينة');
        }
      });
    } catch (_) {
      _locSnack('تعذّر تحديد موقعك الآن — الخريطة على وسط المدينة');
    }
  }

  // The position stream, (re)started by _initLocation, the
  // error path below, and the app-resume hook. A stream error
  // used to kill location for the whole session - no fix until
  // the user killed and reopened the app (owner field report
  // 2026-11-24). Now the error marks the stream dead and a
  // resubscribe is scheduled; starting always cancels the old
  // subscription first, so retries never stack.
  void _startPosStream() {
    _posSub?.cancel();
    _posStreamDead = false;
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high, distanceFilter: 12),
    ).listen(_onGps, onError: (_) {
      _posStreamDead = true;
      _locRetry?.cancel();
      _locRetry = Timer(const Duration(seconds: 5), () {
        if (mounted) _startPosStream();
      });
    });
  }

  // Watchdog fallback: place the pin on the best coarse fix.
  // _gpsAcc keeps it in the refinement branch of _onGps, so a
  // better fix still tightens the pin when it arrives.
  void _placeCoarse(Position pos) {
    _gpsAcc = pos.accuracy;
    final pt = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _gpsPlace = Landmark(_gpsDisplayName(pt), pt);
      if (_phase == _Phase.choosing) _pickup = _gpsPlace!;
    });
    _moveCam(pt, 15.5);
  }

  void _onGps(Position pos) {
    if (!mounted) return;
    // GPS jitter guard (owner, 2026-11-19: the pin jumped several
    // metres and came back). Every fix used to be accepted blindly,
    // so a noisy fix (fused GPS/Wi-Fi/cell switching) dragged the
    // pin away and the next good fix dragged it back. Now: a fix
    // with a wide error radius never moves the pin, and a "move"
    // smaller than half its own error circle is treated as noise.
    final acc = pos.accuracy;
    final cur = _gpsPlace?.point;
    if (cur == null) {
      // Staged first fix (2026-11-20): place the pin immediately on
      // a coarse fix (<=300 m) instead of waiting for a precise one;
      // the refinement branch below tightens it as fixes improve.
      // Coarser fixes are remembered (best one wins) for the
      // watchdog's approximate fallback instead of being lost.
      if (acc > 300) {
        if (_bestCoarse == null || acc < _bestCoarse!.accuracy) {
          _bestCoarse = pos;
        }
        return;
      }
      _gpsAcc = acc;
      _locWatchdog?.cancel();
    } else if (_gpsAcc > 65) {
      // Placement is still approximate: accept only a better fix,
      // and let it jump (the coarse point may be off by its radius).
      if (acc > 300 || acc >= _gpsAcc) return;
      _gpsAcc = acc;
    } else {
      if (acc > 30) return;
      if (haversineM(cur, LatLng(pos.latitude, pos.longitude)) <
          acc * 0.5) {
        return;
      }
      _gpsAcc = acc;
    }
    final first = _gpsPlace == null;
    final oldGps = _gpsPlace;
    final pt = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _gpsPlace = Landmark(_gpsDisplayName(pt), pt);
      // The pickup follows the GPS place while it IS the GPS place
      // (object identity - the display name now varies, see below).
      if ((first && _phase == _Phase.choosing) ||
          (oldGps != null && identical(_pickup, oldGps))) {
        _pickup = _gpsPlace!;
      }
    });
    if (first) _moveCam(_gpsPlace!.point, 15.5);
  }

  /// Point naming (owner, 2026-11-20): the pickup pin carries the
  /// nearest verified place's name - the place itself when very
  /// close, «بجانب X» a bit further - so the driver reads where the
  /// customer is instead of guessing from «موقعي الحالي». The
  /// server re-resolves the label at ride creation regardless.
  String _gpsDisplayName(LatLng pt) {
    Landmark? best;
    var bestD = 150.0;
    for (final g in Gazetteer.places) {
      final d = haversineM(pt, g.point);
      if (d < bestD) {
        bestD = d;
        best = g;
      }
    }
    if (best == null) return 'موقعي الحالي';
    return bestD <= 40 ? best.name : 'بجانب ${best.name}';
  }

  /// A Google POI icon was tapped (via the fork's side channel):
  /// a verified gazetteer place within 75 m still wins; otherwise
  /// the POI's own Google name + position become the destination.
  void _onPoiDetails(String? name, LatLng pt) {
    if (_phase != _Phase.choosing && _phase != _Phase.quoted) return;
    Landmark? best;
    var bestD = 75.0;
    for (final p in Gazetteer.places) {
      final d = haversineM(pt, p.point);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    final lm = best ??
        Landmark(
          (name != null && name.trim().isNotEmpty) ? name.trim() : 'نقطة على الخريطة',
          pt,
        );
    _pickDestination(lm);
  }

  Future<void> _refreshAmbience() async {
    final p = phaseFor(DateTime.now());
    if (p != _skyPhase && mounted) {
      setState(() => _skyPhase = p);
    }
    if (DateTime.now().difference(_weatherAt).inMinutes >= 30) {
      _weatherAt = DateTime.now();
      final w = await fetchWeather();
      if (w != null && mounted) setState(() => _weather = w);
    }
  }

  Future<void> _loadSubscription() async {
    try {
      final subs = await getMySubscriptions();
      if (!mounted) return;
      Map? active;
      for (final s in subs) {
        final m = (s as Map).cast<String, dynamic>();
        if (m['status'] == 'active') {
          active = m;
          break;
        }
      }
      setState(() =>
          _subRidesLeft = (active?['ridesLeft'] as num?)?.toInt());
    } catch (_) {
      // the subscription chip simply stays hidden
    }
  }

  void _startLiveWatch(int rideId) {
    if (_live != null) return;
    final live = LiveWs();
    _live = live;
    live.connect();
    live.watch(rideId);
    _carTimer ??= Timer.periodic(const Duration(milliseconds: 130), (_) {
      if (mounted && (_phase == _Phase.assigned || _phase == _Phase.inTrip)) {
        _advanceGlide();
        setState(() => _carFrame++);
      }
    });
    _locSub = live.driverLocations.listen((m) {
      if (!mounted) return;
      if (m['rideId'] == _ride?['id']) {
        final np = LatLng(
            (m['lat'] as num).toDouble(), (m['lng'] as num).toDouble());
        final prev = _driverPos;
        if (prev != null &&
            Geolocator.distanceBetween(prev.latitude, prev.longitude,
                    np.latitude, np.longitude) >
                4) {
          _driverBearing = (Geolocator.bearingBetween(prev.latitude,
                      prev.longitude, np.latitude, np.longitude) +
                  360) %
              360;
        }
        final spd = (m['speed'] as num?)?.toDouble();
        _driverReal = np;
        // Snap the DISPLAY point onto the live route when the car is
        // near the line - it rides the street, not the rooftops. The
        // real point above still drives routes and deviation checks.
        var disp = np;
        final lr = _liveRoute;
        if (lr != null && lr.points.length >= 2) {
          final pr = projectOnRoute(lr.points, np);
          if (pr.offRouteM <= 60) disp = pr.point;
        }
        setState(() {
          _driverTarget = disp;
          if (prev == null) {
            // first fix: place the car immediately, no glide from nowhere
            _driverPos = disp;
            _glideFrom = null;
            _glideStart = null;
          } else {
            // glide from wherever the marker is drawn right now
            _glideFrom = prev;
            _glideStart = DateTime.now();
          }
          if (spd != null) _driverSpeedKmh = (spd * 3.6).round();
        });
        _onDriverMoved();
      }
    });
  }

  void _stopLive() {
    _locSub?.cancel();
    _locSub = null;
    _carTimer?.cancel();
    _carTimer = null;
    _live?.close();
    _live = null;
    _driverPos = null;
    _driverTarget = null;
    _driverReal = null;
    _glideFrom = null;
    _glideStart = null;
    _driverSpeedKmh = null;
    _liveRoute = null;
    _liveRouteFrom = null;
    _liveRouteAt = null;
  }

  /// Advance the marker glide one tick (called from the 130 ms car
  /// timer, right before its setState). The follow-camera rides the
  /// DISPLAYED position so it glides with the car.
  void _advanceGlide() {
    final from = _glideFrom;
    final target = _driverTarget;
    final start = _glideStart;
    if (from == null || target == null || start == null) return;
    final t =
        DateTime.now().difference(start).inMilliseconds / _glideMs;
    if (t >= 1) {
      _driverPos = target;
      _glideFrom = null;
      _glideStart = null;
    } else {
      _driverPos = LatLng(
        from.latitude + (target.latitude - from.latitude) * t,
        from.longitude + (target.longitude - from.longitude) * t,
      );
    }
    if (_phase == _Phase.inTrip && _driverPos != null) {
      _pinCamera();
    }
  }

  /// Screen pin (owner, 2026-11-22; centred 2026-11-23): during
  /// the trip the camera target IS the driver's displayed car,
  /// exactly, and the camera bearing follows the car's bearing -
  /// the car sits at the exact centre of the screen pointing
  /// screen-up while the map flows and rotates beneath it. The
  /// old ahead-of-car target let the car wander and slide on
  /// screen.
  void _pinCamera([LatLng? at]) {
    // Flag ON: the virtual follow camera (_orbitTick) owns the
    // in-trip camera; the animateCamera pin stands down.
    if (mapOrbitEnabled) return;
    final p = at ?? _driverPos;
    if (p == null) return;
    _gmap?.animateCamera(gmaps.CameraUpdate.newCameraPosition(
      gmaps.CameraPosition(
        target: _g(p),
        bearing: _driverBearing,
        tilt: 0,
        zoom: _zoom,
      ),
    ));
  }

  /// Live-route refresh on every fresh driver position (decisions use
  /// the REAL target position, not the gliding display position). The
  /// follow-camera is driven by the glide ticks; only a first fix
  /// snaps it immediately.
  void _onDriverMoved() {
    final pos = _driverReal ?? _driverTarget ?? _driverPos;
    if (pos == null) return;
    if (_phase == _Phase.inTrip && _glideStart == null) {
      _pinCamera(pos);
    }
    _maybeRefreshLiveRoute();
  }

  Future<void> _maybeRefreshLiveRoute() async {
    final pos = _driverReal ?? _driverTarget ?? _driverPos;
    if (pos == null || _ride == null) return;
    final status = _ride!['status'];
    final LatLng target;
    if (status == 'accepted' || status == 'arriving') {
      target = _pickup.point;
    } else if (status == 'started') {
      target = _dropoff?.point ?? _pickup.point;
    } else {
      return;
    }
    final now = DateTime.now();
    final from = _liveRouteFrom;
    // Deviation: the real position leaving the drawn corridor by
    // more than 50 m refreshes the route immediately, on top of the
    // 80 m / 25 s cadence.
    final lrNow = _liveRoute;
    final deviated = from != null &&
        lrNow != null &&
        lrNow.points.length >= 2 &&
        projectOnRoute(lrNow.points, pos).offRouteM > 50;
    final due = from == null ||
        _liveRouteAt == null ||
        now.difference(_liveRouteAt!).inSeconds > 25 ||
        Geolocator.distanceBetween(
                pos.latitude, pos.longitude, from.latitude, from.longitude) >
            80 ||
        deviated;
    if (!due) return;
    _liveRouteFrom = pos;
    _liveRouteAt = now;
    final r = await fetchRoute(pos, target);
    if (mounted) setState(() => _liveRoute = r);
  }

  // --- Online drivers layer (searching) ---

  Future<void> _refreshOnlineDrivers() async {
    try {
      final d = await fetchOnlineDrivers();
      if (mounted) setState(() => _onlineDrivers = d);
    } catch (_) {
      // keep the last list; the toggle stays honest via the count badge
    }
  }

  void _startDriversLayer() {
    if (!_showDrivers) setState(() => _showDrivers = true);
    _driversTimer?.cancel();
    _refreshOnlineDrivers();
    _driversTimer = Timer.periodic(
        const Duration(seconds: 5), (_) => _refreshOnlineDrivers());
  }

  void _stopDriversLayer() {
    _driversTimer?.cancel();
    _driversTimer = null;
    if (_showDrivers) {
      _showDrivers = false;
      _onlineDrivers = [];
    }
  }

  // --- Driver contact actions ---

  Future<void> _call(String phone) async {
    final ok = await launchUrl(Uri.parse('tel:$phone'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح الاتصال')));
    }
  }

  // In-app chat with the assigned driver (owner, 2026-11-21). This
  // replaced the old WhatsApp deep link on the مراسلة button: the
  // conversation now stays inside the app.
  /// Notification routing (owner fix list, 2026-11-28): a bell
  /// tap or a tray-push tap lands on what the notification is
  /// about. Chat opens for the CURRENT ride only - a finished
  /// ride's chat is closed server-side anyway.
  void _navFromNotification(String kind, Map<String, dynamic> data) {
    final rideId = int.tryParse('${data['rideId'] ?? ''}');
    if (kind == 'chat_message' &&
        rideId != null &&
        _ride != null &&
        (_ride!['id'] as num?)?.toInt() == rideId) {
      final driver = _ride!['driver'] as Map?;
      _openRideChat(driver?['fullName']?.toString() ?? 'السائق',
          driver?['phone']?.toString() ?? '');
    }
  }

  void _openRideChat(String peerName, String peerPhone) {
    final id = _ride?['id'] as int?;
    if (id == null) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RideChatScreen(
            rideId: id,
            peerName: peerName,
            isDriver: false,
            peerPhone: peerPhone)));
  }

  Widget _etaChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        gradient: T.goldGradient,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: const TextStyle(
              fontSize: 12.5, fontWeight: FontWeight.w800, color: T.ink)),
    );
  }

  /// Algerian plate: white plate, black frame, bold LTR digits.
  Widget _plateWidget(String? plate) {
    if (plate == null || plate.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.black, width: 1.4),
      ),
      child: Text(
        plate,
        textDirection: TextDirection.ltr,
        style: const TextStyle(
            color: Colors.black,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1),
      ),
    );
  }

  Future<void> _submitTip() async {
    final rideId = _ride?['id'] as int?;
    final amount = _tipSelected;
    if (rideId == null || amount == null || _tipBusy) return;
    setState(() => _tipBusy = true);
    try {
      await tipRide(rideId, amount);
      if (!mounted) return;
      setState(() {
        _tipped = true;
        _tipBusy = false;
      });
      } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _tipBusy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
    }
  }


  Future<void> _applyPromo() async {
    if (_route == null || _promoCtrl.text.trim().isEmpty) return;
    setState(() {
      _promoBusy = true;
      _promoMsg = null;
    });
    try {
      final r = await validatePromo(
        _promoCtrl.text.trim(),
        quoteCentimes(_route!.distanceM),
      );
      if (!mounted) return;
      setState(() {
        _promoDiscount = (r['discountCentimes'] as num?)?.toInt() ?? 0;
        _promoMsg = 'تطبق الخصم: −${formatDzd(_promoDiscount)}';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _promoDiscount = 0;
        _promoMsg = e.messageAr;
      });
    } finally {
      if (mounted) setState(() => _promoBusy = false);
    }
  }

  Future<void> _loadPlaces() async {
    try {
      final places = await getPlaces();
      if (!mounted) return;
      setState(() {
        _savedPlaces = places.map((p) {
          final m = (p as Map).cast<String, dynamic>();
          return Landmark(
            m['label']?.toString() ?? '',
            LatLng(
              (m['lat'] as num?)?.toDouble() ?? 0,
              (m['lng'] as num?)?.toDouble() ?? 0,
            ),
          );
        }).toList();
      });
    } catch (_) {
      // saved places are an enhancement; the base landmarks always work
    }
  }

  Future<void> _submitRating() async {
    final rideId = _ride?['id'] as int?;
    if (rideId == null || _myStars == 0) return;
    setState(() => _ratingBusy = true);
    try {
      await rateRide(rideId, _myStars,
          comment: _badges.isEmpty ? null : _badges.join(' · '));
      if (mounted) setState(() => _rated = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _ratingBusy = false);
    }
  }

  @override
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the background: catch up the ride state at once
    // instead of waiting for the next poll tick (owner field report
    // 2026-11-22: the acceptance felt invisible after watching the
    // driver phone).
    if (state == AppLifecycleState.resumed) {
      if (_ride != null) _refreshRide();
      _loadPoints();
      // Location recovery (2026-11-24): no fix yet or a dead
      // stream - retry on return instead of making the user
      // kill and reopen the app.
      if (_gpsPlace == null || _posStreamDead) _initLocation();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
  }

  /// Menu discipline (owner report 2026-11-29, the driver side was
  /// fixed earlier): EVERY return to this home — from a pushed page,
  /// a dialog or a sheet, whichever entry opened it — lands on the
  /// plain map with the ☰ menu closed. No path may leave the menu
  /// still up over the map.
  @override
  void didPopNext() {
    if (_menuOpen) setState(() => _menuOpen = false);
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _poiChannel.setMethodCallHandler(null);
    _poll?.cancel();
    _ambTimer?.cancel();
    _flagTimer?.cancel();
    _orbitTicker?.dispose();
    _posSub?.cancel();
    _locRetry?.cancel();
    _locWatchdog?.cancel();
    _pinTimer?.cancel();
    _driversTimer?.cancel();
    _revealTimer?.cancel();
    _stopLive();
    _promoCtrl.dispose();
    _destCtrl.dispose();
    _destFocus.dispose();
    _sheetCtrl.dispose();
    super.dispose();
  }

  Future<void> _chooseDropoff(Landmark lm) async {
    setState(() {
      _dropoff = lm;
      _quoting = true;
      _error = null;
    });
    _saveDest(lm);
    final route = await fetchRoute(_pickup.point, lm.point);
    if (!mounted) return;
    setState(() {
      _route = route;
      _quoting = false;
      _phase = _Phase.quoted;
    });
    _startReveal();
    try {
      // Automatic ROUTE OVERVIEW (owner, 2026-11-19, shown by video:
      // he framed the whole route by hand and wants it automatic).
      // The frame is computed from the ROUTE GEOMETRY itself - the
      // old endpoint-only fit could sit at one end or crop a road
      // that bows outside its endpoints. Sheet-aware: the bounds
      // extend south so no part of the line hides behind the sheet.
      final pts = route.points;
      if (pts.length >= 2 && route.distanceM >= 1200) {
        var minLat = double.infinity, maxLat = -double.infinity;
        var minLng = double.infinity, maxLng = -double.infinity;
        for (final p in pts) {
          if (p.latitude < minLat) minLat = p.latitude;
          if (p.latitude > maxLat) maxLat = p.latitude;
          if (p.longitude < minLng) minLng = p.longitude;
          if (p.longitude > maxLng) maxLng = p.longitude;
        }
        final spanLat = maxLat - minLat;
        final bounds = gmaps.LatLngBounds(
          southwest: gmaps.LatLng(minLat - spanLat * 0.45, minLng),
          northeast: gmaps.LatLng(maxLat, maxLng),
        );
        _gmap?.animateCamera(gmaps.CameraUpdate.newLatLngBounds(bounds, 70));
      } else if (pts.isNotEmpty) {
        // Short route: centre on the route's own midpoint at a
        // fixed street zoom, shifted south of the sheet.
        final mid = pts[pts.length ~/ 2];
        final c = LatLng(mid.latitude - 0.0012, mid.longitude);
        _gmap?.animateCamera(gmaps.CameraUpdate.newLatLngZoom(_g(c), 16));
      }
    } catch (_) {}
  }

  /// Adjust an endpoint on the map (owner, 2026-11-22): opens the
  /// full-screen picker seeded with the current point; the customer
  /// drags the map under the fixed pin and confirms. A nudge (under
  /// 100 m) keeps the place's name - it is the same place, placed
  /// right. A bigger move renames honestly: a verified gazetteer
  /// place right there wins, else a generic point the server names
  /// from the ground (nearest place / reverse geocode).
  Future<void> _adjustPoint({
    required Landmark current,
    required String title,
    required void Function(Landmark adjusted) apply,
  }) async {
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => MapPickScreen(initial: current.point, title: title),
      ),
    );
    if (picked == null || !mounted) return;
    if (haversineM(current.point, picked) < 10) return;
    var name = current.name;
    if (haversineM(current.point, picked) > 100) {
      name = 'نقطة على الخريطة';
      for (final pl in Gazetteer.places) {
        if (haversineM(picked, pl.point) <= 40) {
          name = pl.name;
          break;
        }
      }
    }
    apply(Landmark(name, picked));
  }

  Future<void> _request() async {
    if (_dropoff == null || _route == null) return;
    setState(() {
      _error = null;
      _phase = _Phase.searching;
    });
    try {
      final ride = await createRide(
        pickup: _pickup.point,
        pickupLabel: _pickup.name,
        dropoff: _dropoff!.point,
        dropoffLabel: _dropoff!.name,
        distanceM: _route!.distanceM,
        paymentMethod: _payMethod,
        promoCode: _promoDiscount > 0 ? _promoCtrl.text.trim() : null,
        pointsToUse: _pointsUsableNow > 0 ? _pointsUsableNow : null,
        routePoints: _route!.points,
      );
      if (!mounted) return;
      setState(() => _ride = ride);
      _persistActiveRide(ride['id'] as int);
      _startPolling();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _phase = _Phase.quoted;
      });
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refreshRide());
    _refreshRide();
  }

  Future<void> _refreshRide() async {
    final id = _ride?['id'];
    if (id == null) return;
    try {
      final ride = await getRide(id as int);
      if (!mounted) return;
      // Alert tones on real transitions only (owner, 2026-11-22).
      final prevStatus = _ride?['status'] as String?;
      final newStatus = ride['status'] as String?;
      if (prevStatus != null && newStatus != null && prevStatus != newStatus) {
        if (newStatus == 'arriving' || newStatus == 'arrived') {
          SoundService.arrival();
        } else if (newStatus == 'accepted' || newStatus == 'completed') {
          SoundService.general();
        }
      }
      // Sheet auto-collapse when the trip starts (owner fix list,
      // 2026-11-28): the map and the driver's car matter now; the
      // sheet rests at its smallest snap until dragged back up.
      if (prevStatus != 'started' &&
          newStatus == 'started' &&
          _sheetCtrl.isAttached) {
        _sheetCtrl.animateTo(0.18,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut);
      }
      setState(() {
        _ride = ride;
        switch (ride['status']) {
          case 'accepted':
          case 'arriving':
          case 'arrived':
            _phase = _Phase.assigned;
            _stopDriversLayer();
            _startLiveWatch(ride['id'] as int);
            break;
          case 'started':
            _phase = _Phase.inTrip;
            _stopDriversLayer();
            _startLiveWatch(ride['id'] as int);
            break;
          case 'completed':
            _phase = _Phase.completed;
            _poll?.cancel();
            _stopLive();
            _clearActiveRide();
                    _loadSubscription();
            _loadPoints();
            break;
          case 'expired':
            _phase = _Phase.choosing;
            _error = 'انتهت صلاحية الطلب بلا سائق متاح، حاول مرة أخرى';
            _poll?.cancel();
            _stopLive();
            _clearActiveRide();
            break;
          case 'cancelled':
            _phase = _Phase.choosing;
            _poll?.cancel();
            _stopLive();
            _clearActiveRide();
            break;
          default:
            if (ride['expiresAt'] != null) {
              final exp = DateTime.parse(ride['expiresAt'] as String);
              _secondsLeft = exp.difference(DateTime.now()).inSeconds;
            }
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.messageAr);
    }
  }

  // --- Session restore (owner, 2026-11-19): closing and reopening
  // the app returns to the LAST state instead of starting fresh -
  // a live ride resumes its own screen; otherwise the last chosen
  // destination is re-quoted. The driver home already restores its
  // active ride the same way (active_ride_id).
  Future<void> _persistActiveRide(int id) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('pax_active_ride_id', id);
    await p.remove('pax_last_dest');
  }

  Future<void> _clearActiveRide() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('pax_active_ride_id');
  }

  Future<void> _saveDest(Landmark lm) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('pax_last_dest',
        '${lm.name}|${lm.point.latitude}|${lm.point.longitude}');
  }

  Future<void> _restoreSession() async {
    final p = await SharedPreferences.getInstance();
    // Server-first restore (owner fix, 2026-11-29): ask the server
    // for the active ride, with one retry, BEFORE trusting the
    // cached id. The old design made ONE getRide attempt on the
    // cached id and swallowed any failure - a cold start after the
    // OS killed the app (e.g. during a phone call) lost a live
    // ride from the passenger's side while it ran on unaffected.
    Map<String, dynamic>? ride;
    var serverAnswered = false;
    for (var attempt = 0; attempt < 2 && !serverAnswered; attempt++) {
      try {
        ride = await fetchActiveRide(as: 'passenger');
        serverAnswered = true;
      } catch (_) {
        if (attempt == 0) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
    if (!serverAnswered) {
      // Server unreachable: fall back to the cached id, one attempt.
      final id = p.getInt('pax_active_ride_id');
      if (id != null) {
        try {
          ride = await getRide(id);
        } catch (_) {
          // stay on the plain home; never crash the launch
        }
      }
    }
    if (!mounted) return;
    if (ride != null &&
        ['requested', 'searching', 'accepted', 'arriving', 'arrived', 'started']
            .contains(ride['status'])) {
      await p.setInt('pax_active_ride_id', ride['id'] as int);
      final restoredStatus = ride['status'];
      final r = ride;
      setState(() {
        _ride = r;
        // Repopulate the map pins from the ride itself (2026-11-30):
        // without this a mid-ride cold start left the pickup pin on
        // the default landmark and no dropoff pin at all. Guarded -
        // missing/invalid coordinates keep the current behaviour.
        final rp = (r['pickup'] as Map?)?.cast<String, dynamic>();
        final rd = (r['dropoff'] as Map?)?.cast<String, dynamic>();
        final rpLat = (rp?['lat'] as num?)?.toDouble();
        final rpLng = (rp?['lng'] as num?)?.toDouble();
        if (rpLat != null && rpLng != null) {
          _pickup = Landmark(
              '${rp?['label'] ?? 'نقطة الانطلاق'}', LatLng(rpLat, rpLng));
        }
        final rdLat = (rd?['lat'] as num?)?.toDouble();
        final rdLng = (rd?['lng'] as num?)?.toDouble();
        if (rdLat != null && rdLng != null) {
          _dropoff =
              Landmark('${rd?['label'] ?? 'الوجهة'}', LatLng(rdLat, rdLng));
        }
        if (restoredStatus == 'searching' || restoredStatus == 'requested') {
          _phase = _Phase.searching;
        }
      });
      _startPolling();
      return;
    }
    if (serverAnswered) await p.remove('pax_active_ride_id');
    final s = p.getString('pax_last_dest');
    if (s == null) return;
    final parts = s.split('|');
    if (parts.length != 3) return;
    final lat = double.tryParse(parts[1]);
    final lng = double.tryParse(parts[2]);
    if (lat == null || lng == null) return;
    // Wait briefly for the first GPS fix so the restored quote uses
    // the real pickup, not the centre fallback.
    for (var i = 0; i < 14 && _gpsPlace == null && mounted; i++) {
      await Future.delayed(const Duration(milliseconds: 300));
    }
    if (!mounted || _phase != _Phase.choosing) return;
    _chooseDropoff(Landmark(parts[0], LatLng(lat, lng)));
  }

  Future<void> _share() async {
    final id = _ride?['id'];
    if (id == null) return;
    try {
      final r = await shareRide(id as int);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('رابط متابعة رحلتك'),
          content: SelectableText(
            '$kApiBase${r['path']}',
            style: const TextStyle(fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('تم'),
            ),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
    }
  }

  Future<void> _sos() async {
    final id = _ride?['id'];
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تنبيه طوارئ SOS'),
        content: const Text(
            'تبعث تنبيه طوارئ لفريق وصلني مع تفاصيل رحلتك الحالية؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لا'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('نعم، ابعث التنبيه',
                style: TextStyle(color: T.danger, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await sendSos(id as int);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('وصلنا تنبيهك — الفريق يتابعه دروك')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
    }
  }

  Future<void> _cancelWith(String reason) async {
    final id = _ride?['id'];
    if (id == null) return;
    try {
      await cancelRide(id as int, reason);
    } catch (_) {}
    _poll?.cancel();
    _stopLive();
    if (!mounted) return;
    setState(() {
      _ride = null;
      _phase = _Phase.choosing;
    });
  }

  /// Cancellation sheet (owner spec): real driver summary, a reason
  /// list and an optional note - the chosen reason + note are what the
  /// API stores. The banner states the fee honestly (policy adopted
  /// 2026-11-29): free inside 2 minutes of the request; once a
  /// driver has accepted, a 100 DZD fee (plus any waiting past the
  /// free 5 minutes after arrival) is charged to the wallet. The
  /// amounts mirror the server pricing settings - the SERVER is
  /// what actually charges; this is the passenger's fair warning.
  void _showCancelSheet() {
    final driver = _ride?['driver'] as Map?;
    final status = _ride?['status'] as String?;
    final requestedAt = DateTime.tryParse('${_ride?['requestedAt'] ?? ''}');
    final arrivedAt = DateTime.tryParse('${_ride?['arrivedAt'] ?? ''}');
    final now = DateTime.now();
    var feeDzd = 0;
    if (driver != null &&
        (status == 'accepted' || status == 'arriving' || status == 'arrived') &&
        requestedAt != null &&
        now.difference(requestedAt).inSeconds > 120) {
      feeDzd = 100;
      if (status == 'arrived' && arrivedAt != null) {
        final waited = now.difference(arrivedAt).inMinutes;
        if (waited > 5) feeDzd += (waited - 5) * 10;
      }
    }
    final vehicle = driver?['vehicle'] as Map?;
    final rating = driver?['rating'] as Map?;
    final ratingAvg = (rating?['average'] as num?)?.toDouble();
    const reasons = [
      'تغيّرت خططي / لم أعد بحاجة للرحلة',
      'تأخر السائق أو يسير في مسار غير ملائم',
      'أريد تغيير وجهة الرحلة',
      'وفّرت وسيلة نقل بديلة',
      'طلب السائق الإلغاء شخصياً',
      'سبب آخر',
    ];
    var selected = 0;
    final noteCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                color: S.card,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                       Text('إلغاء الرحلة',
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: feeDzd > 0
                              ? T.danger.withValues(alpha: 0.12)
                              : T.emerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                                feeDzd > 0
                                    ? Icons.info_outline
                                    : Icons.check_circle,
                                size: 17,
                                color: feeDzd > 0
                                    ? T.danger
                                    : T.emeraldDeep),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                  feeDzd > 0
                                      ? 'الإلغاء الآن عليه رسم $feeDzd دج يُخصم من محفظتك (السائق قبل وانطلق)'
                                      : 'الإلغاء الآن بدون أي رسوم',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: feeDzd > 0
                                          ? T.danger
                                          : T.emeraldDeep)),
                            ),
                          ],
                        ),
                      ),
                      if (driver != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Image.asset('assets/images/car-hero-gold.png',
                                width: 62, height: 42, fit: BoxFit.contain),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(driver['fullName'] ?? 'السائق',
                                      style:  TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: S.text)),
                                  Text(
                                    vehicle != null
                                        ? '${vehicle['make'] ?? ''} ${vehicle['model'] ?? ''} • ${vehicle['plate'] ?? ''}'
                                        : '',
                                    style:  TextStyle(
                                        fontSize: 12.5, color: S.muted),
                                  ),
                                ],
                              ),
                            ),
                            if (ratingAvg != null)
                              Row(
                                children: [
                                  const Icon(Icons.star,
                                      size: 15, color: T.gold),
                                  Text(' ${ratingAvg.toStringAsFixed(2)}',
                                      style:  TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: S.text)),
                                ],
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                       Text('علاش راك تلغي؟',
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: S.text)),
                      const SizedBox(height: 6),
                      for (var i = 0; i < reasons.length; i++)
                        InkWell(
                          onTap: () => setSheet(() => selected = i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                Icon(
                                  selected == i
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 20,
                                  color: selected == i
                                      ? T.goldDeep
                                      : S.muted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(reasons[i],
                                      style:  TextStyle(
                                          fontSize: 14, color: S.text)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: noteCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: 'ملاحظة إضافية (اختياري)...',
                          filled: true,
                          fillColor: S.field,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide:
                                const BorderSide(color: Colors.black12),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide:
                                const BorderSide(color: Colors.black12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: T.danger,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: () {
                            final note = noteCtrl.text.trim();
                            Navigator.of(ctx).pop();
                            _cancelWith(note.isEmpty
                                ? reasons[selected]
                                : '${reasons[selected]} — $note');
                          },
                          child: const Text('تأكيد الإلغاء',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child:  Text('لا، خلي الرحلة',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: S.muted)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Cancel the chosen destination and its route (owner, 2026-11-19:
  /// an X to undo a place pick). Also forgets the saved destination
  /// so a relaunch does not resurrect a pick he cancelled.
  void _clearDestination() {
    _destCtrl.clear();
    setState(() {
      _destQuery = '';
      _route = null;
      _dropoff = null;
      _error = null;
      _promoDiscount = 0;
      _promoMsg = null;
      _promoCtrl.clear();
      _usePoints = false;
      _phase = _Phase.choosing;
    });
    _clearSavedDest();
  }

  Future<void> _clearSavedDest() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('pax_last_dest');
  }

  void _reset() {
    _poll?.cancel();
    _stopDriversLayer();
    _destCtrl.clear();
    setState(() {
      _destQuery = '';
      _ride = null;
      _route = null;
      _dropoff = null;
      _error = null;
      _myStars = 0;
      _rated = false;
      _badges.clear();
      _tipSelected = null;
      _tipped = false;
      _promoDiscount = 0;
      _promoMsg = null;
      _promoCtrl.clear();
      _usePoints = false;
      _phase = _Phase.choosing;
    });
  }

  Widget _fareLine(String label, int centimes) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style:  TextStyle(fontSize: 13.5, color: S.muted)),
          Text(formatDzd(centimes),
              style:  TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w700, color: S.text)),
        ],
      ),
    );
  }

  String _arrivalText() {
    final c =
        DateTime.tryParse(_ride?['completedAt']?.toString() ?? '')?.toLocal();
    if (c == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return ' · وصلت ${two(c.hour)}:${two(c.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Back press closes the menu before it can exit the app
          // (owner, 2026-11-28: customers were thrown out of the app
          // by the back gesture while the menu was open and felt
          // trapped away from the map).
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
              target: _g(kElMeniaCenter),
              zoom: 13.5,
            ),
            // Map style follows the APPEARANCE (owner, 2026-11-28):
            // الليل in المظهر makes the map night too. In auto mode
            // S.dark IS the clock phase, so nothing changes there.
            style: S.dark ? _nightStyle : _warmStyle,
            // Screen pin (owner, 2026-11-23, restating the
            // 2026-11-22 agreement): during a trip the driver's
            // car - the camera target itself - stays at the EXACT
            // centre of the screen while the map moves beneath
            // it. No padding offset (the first pin build's 28%
            // top padding put the car in the lower third).
            padding: EdgeInsets.zero,
            onMapCreated: (c) {
              _gmap = c;
            },
            onCameraMove: (pos) {
              // Unified zoom policy: the pin follows on the move
              // (light sets, LRU-cached); the heavier car sets wait
              // for camera idle (see onCameraIdle).
              _zoom = pos.zoom;
              _camNowTarget =
                  LatLng(pos.target.latitude, pos.target.longitude);
              _camNowBearing = pos.bearing;
              _camNowTilt = pos.tilt;
              _camNowZoom = pos.zoom;
              // VIP frame while assigned (no follow ticker there):
              // the frame follows the camera as the user rotates.
              if (mapOrbitEnabled &&
                  _phase == _Phase.assigned &&
                  _driverPos != null) {
                final frame = carFrameFor(
                    _driverBearing - pos.bearing, _vipFrame);
                if (frame != _vipFrame) {
                  _vipFrame = frame;
                  if (mounted) setState(() {});
                }
              }
              final q = pinScaleFor(pos.zoom);
              if (q != _pinScale) {
                _pinScale = q;
                _ensurePinSet(q);
                if (mounted && _pinSets.containsKey(q)) setState(() {});
              }
            },
            onCameraMoveStarted: () {
              // Orbit capture (flag ON, in trip, follow engaged):
              // hold the virtual camera; onCameraIdle classifies
              // pan vs orbit. Our own applies never count - the
              // 700 ms guard mirrors the driver side.
              if (!mapOrbitEnabled ||
                  _phase != _Phase.inTrip ||
                  _followPaused ||
                  _driverPos == null) {
                return;
              }
              final lastSelf = _lastSelfCamAt;
              if (lastSelf != null &&
                  DateTime.now().difference(lastSelf).inMilliseconds <
                      700) {
                return;
              }
              _orbitCapturing = true;
              _gestureStartTarget = _camNowTarget;
              _gestureStartCar = _driverPos;
            },
            onCameraIdle: () {
              if (_orbitCapturing) {
                _orbitCapturing = false;
                _finishOrbitGesture();
              }
              _ensureCarSets();
            },
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            onTap: (gp) {
              // Owner spec: the destination can be picked by tapping
              // the map, not only by typing. Tap-a-landmark (owner,
              // 2026-11-19): a tap near a gazetteer place selects
              // THAT place - its verified name and point - directly.
              if (_phase == _Phase.choosing || _phase == _Phase.quoted) {
                final tap = LatLng(gp.latitude, gp.longitude);
                Landmark? best;
                var bestD = 75.0;
                for (final p in Gazetteer.places) {
                  final d = haversineM(tap, p.point);
                  if (d < bestD) {
                    bestD = d;
                    best = p;
                  }
                }
                final lm = best ?? Landmark('نقطة على الخريطة', tap);
                _destCtrl.clear();
                setState(() => _destQuery = '');
                _chooseDropoff(lm);
              }
            },
            // POI taps (2026-11-20): the stock callback delivers
            // only a place ID and the Places API is billing-blocked,
            // so POI taps arrive through the FORKED plugin's side
            // channel (wassalni/poi_details - name + position from
            // the native PointOfInterest), registered in initState
            // and handled by _onPoiDetails. Plain map taps still
            // resolve through the gazetteer in onTap above.
            markers: _markers(),
            polylines: _polylines(),
          ),
          Positioned.fill(
            child: SkyOverlay(
              phase: _skyPhase,
              weather: _weather?.kind ?? WeatherKind.unknown,
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 122,
            right: 14,
            child: (mapOrbitEnabled && _phase == _Phase.inTrip)
                ? RecenterBtn(
                    paused: _followPaused,
                    orbitActive: _orbit.active,
                    onPressed: _recenterTrip,
                  )
                : FloatBtn(
              icon: Icons.my_location,
              size: 46,
              iconSize: 20,
              onPressed: () {
                if (_gpsPlace != null) {
                  _moveCam(_gpsPlace!.point, 15.5);
                  if (_phase == _Phase.choosing) {
                    setState(() => _pickup = _gpsPlace!);
                  }
                } else {
                  _initLocation();
                }
              },
                    ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            right: 14,
            left: 14,
            child: Row(
              children: [
                FloatBtn(
                  icon: Icons.menu,
                  onPressed: () => setState(() => _menuOpen = !_menuOpen),
                ),
                const SizedBox(width: 10),
                _ambiencePill(),
                const SizedBox(width: 10),
                BellButton(onNavigate: _navFromNotification),
              ],
            ),
          ),
          if (!_menuOpen && _pointsLoaded && _ride == null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 58,
              right: 14,
              left: 14,
              child: _pointsBar(),
            ),
          if (!_menuOpen && _ride == null && _driversCountOn)
            Positioned(
              top: MediaQuery.of(context).padding.top +
                  (_pointsLoaded ? 108 : 58),
              left: 14,
              right: 14,
              // Centred (owner, 2026-11-30): on the right it sat
              // directly over the my-location button.
              child: Center(child: _driversPill()),
            ),
          if (!_menuOpen &&
              _ride == null &&
              _event != null &&
              _eventDismissed != (_event!['id'] as num?)?.toInt())
            Positioned(
              top: MediaQuery.of(context).padding.top +
                  (_pointsLoaded ? 108 : 58) +
                  46,
              right: 14,
              left: 14,
              child: _eventBanner(),
            ),
          // Radio mini bar (owner plan + «fix them all»,
          // 2026-11-29): docks just above the sheet's collapsed
          // size; the sheet slides over it while dragged up.
          // Renders nothing while the radio is off.
          Positioned(
            left: 14,
            right: 14,
            bottom: MediaQuery.of(context).size.height * 0.185 + 8,
            child: MediaBar(
              onOpenRadio: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RadioScreen()),
              ),
              onOpenMp3: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const Mp3Screen()),
              ),
            ),
          ),
          _sheet(),
          if (_menuOpen) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _menuOpen = false),
                child: Container(color: Colors.transparent),
              ),
            ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 60,
              right: 14,
              child: _menuPanel(),
            ),
          ],
        ],
      ),
    );
  }


  // Online drivers right now, counted from the SAME fresh
  // positions the map draws as grey cars (owner, 2026-11-24) -
  // within 10 km of where the passenger is / starts from, so the
  // number always matches what he sees on the map.
  int get _onlineCount {
    final ref = _gpsPlace?.point ?? _pickup.point;
    return _onlineDrivers.where((d) {
      final m = (d as Map).cast<String, dynamic>();
      final lat = (m['lat'] as num?)?.toDouble();
      final lng = (m['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return false;
      return Geolocator.distanceBetween(
              ref.latitude, ref.longitude, lat, lng) <=
          10000;
    }).length;
  }

  // The counter pill (owner, 2026-11-24): always visible while
  // searching - including at zero, by his explicit choice - with
  // a pulsing green dot when at least one driver is online.
  Widget _driversPill() {
    final n = _onlineCount;
    final text = n == 0
        ? 'لا سائق متصل الآن'
        : n == 1
            ? 'سائق واحد متصل'
            : '$n سائقين متصلين';
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter:
            ui.ImageFilter.blur(sigmaX: _lite ? 5 : 14, sigmaY: _lite ? 5 : 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: S.glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: S.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.directions_car, size: 17, color: T.goldDeep),
              const SizedBox(width: 7),
              if (n > 0)
                const _PulseDot()
              else
                Container(
                  width: 9,
                  height: 9,
                  decoration:
                      BoxDecoration(color: S.muted, shape: BoxShape.circle),
                ),
              const SizedBox(width: 7),
              Text(text,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: S.text)),
            ],
          ),
        ),
      ),
    );
  }

  // The glass points bar under the ticker (owner-chosen model 1,
  // 2026-11-22): gold star disc, «نقاطي» + progress to the 50-point
  // discount, the available balance big at the end. At 50+ it turns
  // emerald: «خصمك جاهز». Tap opens the points screen.
  Widget _pointsBar() {
    final avail = _pointsAvailable;
    final ready = avail >= 50;
    final frac = (avail / 50).clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: _lite ? 5 : 14, sigmaY: _lite ? 5 : 14),
        child: GestureDetector(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PointsScreen()),
            );
            _loadPoints();
          },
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
                    gradient: ready ? null : T.goldGradient,
                    color: ready ? T.emerald : null,
                  ),
                  child: Icon(Icons.star,
                      size: 17, color: ready ? Colors.white : T.ink),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('نقاطي',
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
                          color: ready ? T.emerald : T.goldDeep,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$avail',
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: S.text)),
                    Text(ready ? 'خصمك جاهز' : 'باقي $_pointsToNext للخصم',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: ready ? T.emeraldDeep : S.muted)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The floating ambience pill (beside the menu button): a scrolling
  // ticker since 2026-11-18 (owner) - greeting, city, date, time and
  // the real weather drift left -> right inside the capsule.
  Widget _ambiencePill() {
    // Flexible width (owner position fix, 2026-11-30): the fixed
    // 238 made the top row wider than the screen (238 + 2x50
    // buttons + gaps = 358 > 332 available), so the row overflowed
    // and the menu button crept into the right edge. Expanded lets
    // the pill take only what is left between the two buttons.
    return Expanded(
      child: TickerPill(phase: _skyPhase, weather: _weather),
    );
  }

  // The glass menu under the hamburger button (owner spec 2026-11-18):
  // bookings, subscriptions, saved places, support - and intercity ONLY
  // when an admin has enabled it.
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

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: 232,
          decoration: menuGlassDeco(radius: 22),
          child: ConstrainedBox(
            // Same overflow as the driver menu: cap the height and
            // scroll, or appearance/logout fall off-screen
            // (owner, 2026-11-28).
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height - 110),
            child: SingleChildScrollView(
              child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_champion != null)
                ChampionStrip(champion: _champion!, mine: _championMine),
              item(Icons.person, 'البروفيل', () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ProfileScreen(user: widget.user, fromMenu: true),
                  ),
                );
              }),
              item(Icons.history, 'رحلاتي', () async {
                // Trip History re-book: the screen pops a
                // {pickup, dropoff} pair; apply it and load a fresh
                // quote (the passenger still confirms the request).
                final res = await Navigator.of(context)
                    .push<Map<String, dynamic>>(
                  MaterialPageRoute(builder: (_) => const MyRidesScreen()),
                );
                if (!mounted || res == null) return;
                final p = (res['pickup'] as Map?)?.cast<String, dynamic>();
                final d = (res['dropoff'] as Map?)?.cast<String, dynamic>();
                final pLat = (p?['lat'] as num?)?.toDouble();
                final pLng = (p?['lng'] as num?)?.toDouble();
                final dLat = (d?['lat'] as num?)?.toDouble();
                final dLng = (d?['lng'] as num?)?.toDouble();
                if (pLat == null || pLng == null || dLat == null || dLng == null) {
                  return;
                }
                setState(() {
                  _pickup = Landmark(
                      '${p?['label'] ?? 'نقطة الانطلاق'}', LatLng(pLat, pLng));
                });
                _pickDestination(Landmark(
                    '${d?['label'] ?? 'الوجهة'}', LatLng(dLat, dLng)));
              }),
              item(Icons.event, 'حجز مسبق', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BookingsScreen()),
                );
              }),
              item(Icons.card_membership, 'الاشتراكات', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SubscriptionsScreen()),
                );
              }),
              item(Icons.account_balance_wallet, 'محفظتي', () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const PassengerWalletScreen()),
                );
              }),
              item(Icons.stars, 'نقاطي', () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PointsScreen()),
                );
                _loadPoints();
              }),
              item(Icons.bookmark, 'أماكني', () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PlacesScreen()),
                );
                _loadPlaces();
              }),
              item(Icons.explore, 'دليل المنيعة', () async {
                final lm = await Navigator.of(context).push<Landmark>(
                  MaterialPageRoute(
                      builder: (_) => const DirectoryScreen(pickMode: true)),
                );
                if (lm != null && mounted) _chooseDropoff(lm);
              }),
              item(Icons.location_city, 'مدينتي اليوم', () async {
                final lm = await Navigator.of(context).push<Landmark>(
                  MaterialPageRoute(
                      builder: (_) => const CityScreen(pickMode: true)),
                );
                if (lm != null && mounted) _chooseDropoff(lm);
              }),
              item(Icons.quiz, 'تحدي المنيعة', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const QuizScreen()),
                );
              }),
              item(Icons.sports_esports, 'السياقة الذهبية', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DriveGameScreen()),
                );
              }),
              item(Icons.auto_awesome, 'علاش وصلني؟', () {
                BenefitsDialog.show(context, 'passenger');
              }),
              item(Icons.radio, 'راديو وصلني', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RadioScreen()),
                );
              }),
              item(Icons.library_music, 'مشغّل MP3', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const Mp3Screen()),
                );
              }),
              item(Icons.support_agent, 'الدعم', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SupportScreen()),
                );
              }),
              // Terms/policy entry REMOVED from this menu (owner,
              // 2026-12-03): the text stays reachable from the
              // profile-gate consent link only, and its wording is
              // governed from the admin app (settings key 'policy').
              // Admin settings REMOVED from the main app for good
              // (owner, 2026-11-20): administration lives only in
              // the separate admin app.
              // Driver mode stays OUT of this menu (owner, 2026-11-18).
              // The WALLET entry came BACK on 2026-11-21: since the
              // audit fix, subscriptions are paid from the passenger
              // wallet, so passengers need the topup path the removal
              // had closed off. (Owner's blanket go-ahead, 2026-11-21;
              // flagged to him as a deliberate reversal.)
              if (_intercityEnabled)
                item(Icons.directions_bus, 'بين المدن', () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const IntercityScreen()),
                  );
                }),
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
    );
  }

  Set<gmaps.Marker> _markers() {
    final out = <gmaps.Marker>{};
    out.add(gmaps.Marker(
      markerId: const gmaps.MarkerId('pickup'),
      position: _g(_pickup.point),
      icon: _currentPinIcon(),
      anchor: const Offset(0.5, 1.0),
    ));
    if (_dropoff != null) {
      out.add(gmaps.Marker(
        markerId: const gmaps.MarkerId('dropoff'),
        position: _g(_dropoff!.point),
        icon: _staticPinIcon(),
        anchor: const Offset(0.5, 1.0),
      ));
    }
    if ((_phase == _Phase.assigned || _phase == _Phase.inTrip) &&
        _driverPos != null) {
      // NEVER draw the car at a guessed position: before the driver's
      // first real fix the marker stays hidden (owner field report
      // 2026-11-22: the car sat on the pickup pin - "arrived" - while
      // the driver had not moved; the old fallback faked his position
      // with the pickup point).
      final dp = _driverPos!;
      final frames =
          S.dark ? _liveNightSets[_carStep] : _liveDaySets[_carStep];
      if (frames == null && S.dark && _glowIcon != null) {
        out.add(gmaps.Marker(
          markerId: const gmaps.MarkerId('driverGlow'),
          position: _g(dp),
          icon: _glowIcon!,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 1,
        ));
      }
      final vip = mapOrbitEnabled ? _vipIcons[_vipKey] : null;
      if (vip != null) {
        // Twelve-frame VIP car (flag ON): always the standing
        // angled face (no automatic top view since 555), over a
        // flat ground shadow glued to the road. The ping/beams
        // frames stand down - the sprite carries its own lights.
        if (_vipShadowIcon != null) {
          out.add(gmaps.Marker(
            markerId: const gmaps.MarkerId('driver-shadow'),
            position: _g(dp),
            icon: _vipShadowIcon!,
            anchor: const Offset(0.5, 0.5),
            // The shadow asset's long axis is horizontal; +90
            // lays it along the heading on the map plane.
            rotation: _driverBearing + 90,
            flat: true,
            consumeTapEvents: false,
            zIndexInt: 2,
          ));
        }
        out.add(gmaps.Marker(
          markerId: const gmaps.MarkerId('driver'),
          position: _g(dp),
          icon: vip.$1,
          anchor: vip.$2,
          rotation: 0,
          flat: false,
          zIndexInt: 3,
        ));
      } else {
        out.add(gmaps.Marker(
          markerId: const gmaps.MarkerId('driver'),
          position: _g(dp),
          icon: frames != null
              ? frames[_carFrame % frames.length]
              : (_carIcon ?? gmaps.BitmapDescriptor.defaultMarker),
          anchor: const Offset(0.5, 0.5),
          rotation: _driverBearing,
          flat: true,
          zIndexInt: 2,
        ));
      }
    }
    if (_showDrivers && _carGreyIcon != null) {
      for (final d in _onlineDrivers) {
        final m = (d as Map).cast<String, dynamic>();
        if (m['id'] == _ride?['driverId']) continue;
        final lat = (m['lat'] as num?)?.toDouble();
        final lng = (m['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        out.add(gmaps.Marker(
          markerId: gmaps.MarkerId('online-${m['id']}'),
          position: gmaps.LatLng(lat, lng),
          icon: _carGreyIcon!,
          anchor: const Offset(0.5, 0.5),
        ));
      }
    }
    return out;
  }

  // Progressive reveal of the QUOTE route (owner-approved polish,
  // 2026-11-19, taken from the morphing scenario WITHOUT touching
  // his pin): the line draws itself pickup -> dropoff over ~800 ms
  // when a quote arrives. Live routes are never animated - they are
  // safety information and appear instantly.
  double _reveal = 1;
  Timer? _revealTimer;

  void _startReveal() {
    _revealTimer?.cancel();
    _reveal = 0;
    _revealTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      setState(() => _reveal = math.min(1, _reveal + 1 / 16));
      if (_reveal >= 1) _revealTimer?.cancel();
    });
  }

  List<LatLng> _truncateReveal(List<LatLng> pts) {
    if (_reveal >= 1 || pts.length < 2) return pts;
    var total = 0.0;
    final seg = <double>[];
    for (var i = 0; i < pts.length - 1; i++) {
      final d = haversineM(pts[i], pts[i + 1]);
      seg.add(d);
      total += d;
    }
    if (total == 0) return pts;
    var target = total * _reveal;
    final out = <LatLng>[pts.first];
    for (var i = 0; i < seg.length; i++) {
      if (target <= 0) break;
      if (seg[i] <= target) {
        out.add(pts[i + 1]);
        target -= seg[i];
      } else {
        final f = target / seg[i];
        out.add(LatLng(
          pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * f,
          pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * f,
        ));
        target = 0;
      }
    }
    return out;
  }

  Set<gmaps.Polyline> _polylines() {
    // While the driver is coming / the trip is live, the drawn route is
    // the LIVE one (driver -> pickup, then driver -> dropoff).
    final status = _ride?['status'];
    final useLive = _liveRoute != null &&
        (status == 'accepted' || status == 'arriving' || status == 'started');
    final routePoints = useLive ? _liveRoute!.points : _route?.points;
    if (routePoints == null) return const {};
    final effPts = useLive ? routePoints : _truncateReveal(routePoints);
    final pts = effPts.map(_g).toList();
    final out = <gmaps.Polyline>{
      gmaps.Polyline(
        polylineId: const gmaps.PolylineId('route-casing'),
        points: pts,
        color: S.text,
        width: 7,
        zIndex: 1,
      ),
      gmaps.Polyline(
        polylineId: const gmaps.PolylineId('route'),
        points: pts,
        color: T.gold,
        width: 4,
        zIndex: 2,
      ),
    };
    // Dashed off-road connectors (owner, 2026-11-19): the router
    // stops at the nearest paved road, so the line can end short of
    // the pin (the airport pin sits 218 m past the road's end). A
    // dashed segment honestly bridges any gap over 25 m - the eye
    // sees the trip reach its place, marked as off-road.
    // The tail bridges to the end of the DRAWN route: while the
    // driver is coming (accepted/arriving) the live route ends at
    // the pickup, so the tail reaches the pickup; once started -
    // and in the quote display - it reaches the dropoff.
    final tailTarget =
        (useLive && status != 'started') ? _pickup.point : _dropoff?.point;
    if (tailTarget != null && effPts.isNotEmpty) {
      final tailGap = haversineM(effPts.last, tailTarget);
      if (tailGap > 25 && (useLive || _reveal >= 1)) {
        out.add(gmaps.Polyline(
          polylineId: const gmaps.PolylineId('route-tail'),
          points: [_g(effPts.last), _g(tailTarget)],
          color: T.goldDeep,
          width: 4,
          zIndex: 2,
          patterns: [gmaps.PatternItem.dash(18), gmaps.PatternItem.gap(10)],
        ));
      }
    }
    if (!useLive && effPts.isNotEmpty) {
      final headGap = haversineM(_pickup.point, effPts.first);
      if (headGap > 25) {
        out.add(gmaps.Polyline(
          polylineId: const gmaps.PolylineId('route-head'),
          points: [_g(_pickup.point), _g(effPts.first)],
          color: T.goldDeep,
          width: 4,
          zIndex: 2,
          patterns: [gmaps.PatternItem.dash(18), gmaps.PatternItem.gap(10)],
        ));
      }
    }
    return out;
  }

  // The bottom sheet: GLASS over a full-screen map, draggable with snap
  // sizes (owner spec 2026-11-18) - what is under it stays visible.
  Widget _sheet() {
    return DraggableScrollableSheet(
      // FREEZE FIX (2026-11-30, reproduced on the owner's phone with
      // the exception captured in logcat): the sheet MUST carry a
      // stable key. Without it, opening the menu hides the points /
      // drivers bars that sit BEFORE the sheet in the Stack, the
      // unkeyed sheet element is destroyed and recreated by
      // updateChildren, the new State attaches the shared controller
      // and the old State's deferred dispose then detaches it -
      // every later rebuild throws a null-check inside
      // DraggableScrollableController._onExtentReplaced, the Stack's
      // child update aborts before the menu overlay is removed, and
      // the home never repaints again (the "stuck menu" freeze).
      key: const ValueKey('pax-sheet'),
      controller: _sheetCtrl,
      initialChildSize: 0.34,
      minChildSize: 0.18,
      maxChildSize: 0.93,
      snap: true,
      snapSizes: const [0.18, 0.34, 0.93],
      builder: (context, scrollCtrl) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: S.glass,
              border: Border(
                  top: BorderSide(color: S.border)),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 18),
              ],
            ),
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: S.text.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDECEA),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_error!,
                        style: const TextStyle(color: T.danger, fontSize: 13.5)),
                  ),
                  const SizedBox(height: 12),
                ],
                ..._phaseWidgets(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _phaseWidgets() {
    switch (_phase) {
      case _Phase.choosing:
      case _Phase.quoted:
        return [
          Row(
            children: [
               Text('إلى أين؟',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: S.text)),
              const Spacer(),
              if (_phase == _Phase.quoted)
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  color: S.muted,
                  tooltip: 'إلغاء الوجهة',
                  onPressed: _clearDestination,
                ),
            ],
          ),
          if (_phase == _Phase.quoted) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: S.field,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: S.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.my_location, size: 18, color: T.goldDeep),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text('من: ${_pickup.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: S.text)),
                  ),
                  TextButton.icon(
                    onPressed: () => _adjustPoint(
                      current: _pickup,
                      title: 'عدّل نقطة الانطلاق',
                      apply: (lm) {
                        setState(() => _pickup = lm);
                        if (_dropoff != null) _chooseDropoff(_dropoff!);
                      },
                    ),
                    icon: const Icon(Icons.edit_location_alt, size: 17),
                    label: const Text('عدّل'),
                    style: TextButton.styleFrom(
                      foregroundColor: T.goldDeep,
                      textStyle: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_phase == _Phase.quoted && _dropoff != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: T.gold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T.gold.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.place, size: 19, color: T.goldDeep),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text('الوجهة: ${_dropoff!.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                  ),
                  TextButton.icon(
                    onPressed: () => _adjustPoint(
                      current: _dropoff!,
                      title: 'عدّل مكان الوجهة',
                      apply: (lm) => _chooseDropoff(lm),
                    ),
                    icon: const Icon(Icons.edit_location_alt, size: 17),
                    label: const Text('عدّل'),
                    style: TextButton.styleFrom(
                      foregroundColor: T.goldDeep,
                      textStyle: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _destCtrl,
            focusNode: _destFocus,
            onChanged: (v) => setState(() => _destQuery = v.trim()),
            onTap: () {
              if (_sheetCtrl.isAttached) {
                _sheetCtrl.animateTo(0.93,
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOut);
              }
            },
            decoration: InputDecoration(
              hintText: 'إلى وين؟ اكتب المكان…',
              hintStyle: const TextStyle(fontSize: 14.5),
              prefixIcon: const Icon(Icons.search, color: T.goldDeep),
              filled: true,
              fillColor: S.field,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            ),
          ),
          const SizedBox(height: 4),
           Text('ولا اضغط على الخريطة باش تختار نقطة بنفسك',
              style: TextStyle(fontSize: 12, color: S.muted)),
          ..._suggestionRows(),
          if (_quoting) ...[
            const SizedBox(height: 14),
            const Center(
                child: CircularProgressIndicator(color: T.goldDeep, strokeWidth: 2.5)),
          ],
          if (_phase == _Phase.quoted && _route != null) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'المسافة ${(_route!.distanceM / 1000).toStringAsFixed(1)} كم'
                  '${_route!.approximate ? ' (تقريبي)' : ''}',
                  style:  TextStyle(fontSize: 14, color: S.muted),
                ),
                Text(
                  formatDzd(quoteCentimes(_route!.distanceM)),
                  style:  TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800, color: S.text),
                ),
              ],
            ),
            if (quoteSurgePercent > 0) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.schedule, size: 15, color: T.goldDeep),
                  const SizedBox(width: 5),
                  Text(
                    'تشمل زيادة ${quoteSurgeName ?? 'وقتية'} +$quoteSurgePercent%',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: T.goldDeep),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                 Text('الدفع:',
                    style: TextStyle(fontSize: 13.5, color: S.muted, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('نقداً'),
                  selected: _payMethod == 'cash',
                  selectedColor: T.gold,
                  onSelected: (_) => setState(() => _payMethod = 'cash'),
                ),
                // No wallet payment for passengers (owner, 2026-11-18:
                // the wallet is the DRIVER's) - cash, or subscription.
                if (_subRidesLeft != null && _subRidesLeft! > 0) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('الاشتراك (بقي $_subRidesLeft)'),
                    selected: _payMethod == 'subscription',
                    selectedColor: T.gold,
                    onSelected: (_) =>
                        setState(() => _payMethod = 'subscription'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promoCtrl,
                    decoration: InputDecoration(
                      hintText: 'عندك كود خصم؟ اكتبو هنا',
                      hintStyle: const TextStyle(fontSize: 13),
                      isDense: true,
                      filled: true,
                      fillColor: S.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: T.goldDeep,
                    side: const BorderSide(color: T.goldDeep),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _promoBusy ? null : _applyPromo,
                  child: const Text('طبّق', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            if (_promoMsg != null) ...[
              const SizedBox(height: 6),
              Text(_promoMsg!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _promoDiscount > 0 ? T.emeraldDeep : T.danger,
                  )),
            ],
            if (_promoDiscount > 0) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                   Text('تدفع بعد الخصم',
                      style: TextStyle(fontSize: 14, color: S.muted)),
                  Text(
                    formatDzd(quoteCentimes(_route!.distanceM) - _promoDiscount),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: T.emeraldDeep),
                  ),
                ],
              ),
            ],
            // points spend (cash only, never with a promo): the switch
            // applies the most the rules allow - min(available, half
            // the fare) - and the server re-checks everything anyway.
            if (_payMethod == 'cash' &&
                _promoDiscount == 0 &&
                _pointsAvailable >= 50 &&
                _route != null &&
                (quoteCentimes(_route!.distanceM) * 0.5 / 100).floor() >=
                    50) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.stars, size: 19, color: T.goldDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _usePoints
                          ? 'تستعمل $_pointsUsableNow نقطة (−${formatDzd(_pointsUsableNow * 100)}) من رصيدك $_pointsAvailable'
                          : 'استعمل نقاطي (رصيدك $_pointsAvailable نقطة)',
                      style: TextStyle(fontSize: 13, color: S.muted, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Switch(
                    value: _usePoints,
                    activeColor: T.goldDeep,
                    onChanged: (v) => setState(() => _usePoints = v),
                  ),
                ],
              ),
              if (_usePoints && _pointsUsableNow > 0)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('تدفع نقداً',
                        style: TextStyle(fontSize: 14, color: S.muted)),
                    Text(
                      formatDzd(quoteCentimes(_route!.distanceM) -
                          _pointsUsableNow * 100),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: T.emeraldDeep),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 12),
            _goldButton('اطلب وصلني', _request),
          ],
        ];
      case _Phase.searching:
        return [
          Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(color: T.goldDeep, strokeWidth: 2.5),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'نبحث على سائق... (${_ride?['offersSent'] ?? 0} سائق وصلهم الطلب)',
                  style:  TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: S.text),
                ),
              ),
              if (_secondsLeft > 0)
                Text('$_secondsLeft ث',
                    style:  TextStyle(fontSize: 15, color: S.muted)),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: T.danger,
              side: const BorderSide(color: T.danger),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _showCancelSheet,
            child: const Text('إلغاء الطلب', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ];
      case _Phase.assigned:
      case _Phase.inTrip:
        final driver = _ride?['driver'] as Map?;
        final vehicle = driver?['vehicle'] as Map?;
        final rating = driver?['rating'] as Map?;
        final ratingAvg = (rating?['average'] as num?)?.toDouble();
        final status = _ride?['status'] as String?;
        final statusText = switch (status) {
          'accepted' => 'السائق قبل طلبك ويتحرك نحوك',
          'arriving' => 'السائق في الطريق إليك',
          'arrived' => 'السائق وصل — راه يستنى فيك',
          'started' => 'أنت في الرحلة — طريق السلامة',
          _ => '',
        };
        final etaMin = _liveRoute == null
            ? null
            : (_liveRoute!.durationS / 60).ceil();
        final remainKm =
            _liveRoute == null ? null : _liveRoute!.distanceM / 1000;
        final phone = (driver?['phone'] as String?) ?? '';
        final photoRef = driver?['photoRef'] as String?;
        return [
          Row(
            children: [
              Expanded(
                child: Text(statusText,
                    style:  TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: S.text)),
              ),
              if (etaMin != null &&
                  (status == 'accepted' || status == 'arriving'))
                _etaChip('يصل خلال ~$etaMin دقيقة'),
              if (etaMin != null && status == 'started')
                _etaChip(
                    'الوصول خلال $etaMin دقيقة • ${remainKm!.toStringAsFixed(1)} كم'),
              if (_driverSpeedKmh != null && status == 'started') ...[
                const SizedBox(width: 6),
                _etaChip('السرعة الآن: $_driverSpeedKmh كم/س'),
              ],
            ],
          ),
          const SizedBox(height: 12),
          // Luxury driver card (owner spec): verified driver photo,
          // REAL rating, vehicle and the Algerian plate, with call /
          // WhatsApp / safety-share actions.
          Container(
            padding: EdgeInsets.all(status == 'started' ? 12 : 16),
            decoration: BoxDecoration(
              color: S.hero,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                  color: T.gold.withValues(alpha: 0.55), width: 1.2),
              boxShadow: S.shadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: status == 'started' ? 20 : 29,
                      backgroundColor: const Color(0xFF232833),
                      backgroundImage: photoRef != null
                          ? NetworkImage('$kApiBase/uploads/$photoRef')
                          : null,
                      child: photoRef == null
                          ? Padding(
                              padding: const EdgeInsets.all(7),
                              child: Image.asset(
                                  'assets/images/car-hero-gold.png'),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  driver?['fullName'] ?? 'سائق وصلني',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.verified,
                                  size: 16, color: T.gold),
                              const SizedBox(width: 3),
                              const Text('معتمد',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: T.gold)),
                            ],
                          ),
                          if (ratingAvg != null && status != 'started')
                            Row(
                              children: [
                                const Icon(Icons.star,
                                    size: 15, color: T.gold),
                                Text(' ${ratingAvg.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5)),
                                Text(' (${rating?['count'] ?? 0} تقييم)',
                                    style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 12)),
                              ],
                            ),
                          if (status != 'started')
                            Text(
                              vehicle != null
                                  ? '${vehicle['make'] ?? ''} ${vehicle['model'] ?? ''} • ${vehicle['color'] ?? ''}'
                                  : '',
                              style: const TextStyle(
                                  fontSize: 12.5, color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if ((vehicle?['plate']?.toString() ?? '').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _plateWidget(vehicle?['plate']?.toString()),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: T.goldGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed:
                              phone.isEmpty ? null : () => _call(phone),
                          icon: const Icon(Icons.call,
                              size: 16, color: T.ink),
                          label: const Text('اتصال',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: T.ink)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          padding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed:
                            () => _openRideChat(driver?['fullName']?.toString() ?? 'السائق', phone),
                        icon: const Icon(Icons.chat,
                            size: 16, color: Colors.white),
                        label: const Text('مراسلة',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          padding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _share,
                        icon: const Icon(Icons.shield,
                            size: 16, color: T.gold),
                        label: const Text('أمان',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
               Text('الأجرة',
                  style: TextStyle(fontSize: 14, color: S.muted)),
              const Spacer(),
              Text(
                formatDzd((_ride?['price']?['total'] as num?)?.toInt() ?? 0),
                style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: T.goldDeep),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: T.danger,
              side: const BorderSide(color: T.danger),
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _sos,
            icon: const Icon(Icons.sos, size: 17, color: Colors.white),
            label: const Text('SOS — طوارئ',
                style:
                    TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
          ),
          if (_phase == _Phase.assigned) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: T.danger,
                side: const BorderSide(color: T.danger),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _showCancelSheet,
              child: const Text('إلغاء الرحلة',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ];
      case _Phase.completed:
        final price = _ride?['price'] as Map?;
        return [
          const Center(
            child: Icon(Icons.check_circle, color: T.emerald, size: 46),
          ),
          const SizedBox(height: 8),
           Center(
            child: Text('وصلت بالسلامة إلى وجهتك',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: S.text)),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              'إيصال #${_ride?['id'] ?? ''}${_arrivalText()}',
              style:  TextStyle(fontSize: 12.5, color: S.muted),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'المسافة ${((_ride?['distanceM'] as num? ?? 0) / 1000).toStringAsFixed(1)} كم',
                style:  TextStyle(fontSize: 14, color: S.muted),
              ),
              Text(
                formatDzd((price?['total'] as num?)?.toInt() ?? 0),
                style:  TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w800, color: S.text),
              ),
            ],
          ),
          if (((price?['waiting'] as num?)?.toInt() ?? 0) > 0) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'رسم انتظار (السائق وصلك واستناك)',
                  style: TextStyle(fontSize: 14, color: S.muted),
                ),
                Text(
                  formatDzd((price?['waiting'] as num?)?.toInt() ?? 0),
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: S.text),
                ),
              ],
            ),
          ],
          // Fare breakdown hidden (owner, 2026-11-23): the
          // passenger sees distance + total only; the rating and
          // the optional tip follow below. The discount/paid block
          // stays - it is what he actually paid, not a fare detail.
          if (((price?['discount'] as num?)?.toInt() ?? 0) > 0) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                 Text('خصم الكود',
                    style: TextStyle(fontSize: 14, color: S.muted)),
                Text(
                  '−${formatDzd((price!['discount'] as num).toInt())}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: T.emeraldDeep),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                 Text('المدفوع',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
                Text(
                  formatDzd((price['charged'] as num?)?.toInt() ?? 0),
                  style:  TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: S.text),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          if (!_rated) ...[
             Center(
              child: Text('قيّم سائقك',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: S.text)),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (i) {
                final filled = i < _myStars;
                return IconButton(
                  iconSize: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    filled ? Icons.star : Icons.star_border,
                    color: T.gold,
                  ),
                  onPressed: _ratingBusy
                      ? null
                      : () => setState(() => _myStars = i + 1),
                );
              }),
            ),
            if (_myStars > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final b in const [
                    'قيادة هادئة',
                    'سيارة نظيفة',
                    'احترام المواعيد',
                    'ضيافة ممتازة'
                  ])
                    ChoiceChip(
                      label: Text(b),
                      selected: _badges.contains(b),
                      onSelected: _ratingBusy
                          ? null
                          : (sel) => setState(() =>
                              sel ? _badges.add(b) : _badges.remove(b)),
                      selectedColor: T.gold,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _badges.contains(b) ? T.ink : S.muted,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _goldButton('تأكيد التقييم وإنهاء الرحلة', _submitRating),
              const SizedBox(height: 10),
            ],
          ] else ...[
            const Center(
              child: Text('شكراً على تقييمك',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: T.emeraldDeep)),
            ),
            const SizedBox(height: 12),
          ],
          if (_ride?['driverId'] != null && !_tipped) ...[
            const Divider(height: 22),
             Center(
              child: Text('إكرامية للسائق — من محفظتك',
                  style: TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w700, color: S.text)),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final amt in  [10000, 20000, 50000]) ...[
                  ChoiceChip(
                    label: Text('+${amt ~/ 100} دج'),
                    selected: _tipSelected == amt,
                    onSelected: _tipBusy
                        ? null
                        : (_) => setState(() => _tipSelected = amt),
                    selectedColor: T.gold,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _tipSelected == amt ? T.ink : S.muted,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            if (_tipSelected != null) ...[
              const SizedBox(height: 10),
              _goldButton(
                  _tipBusy ? 'جارٍ الإرسال...' : 'أرسل الإكرامية', _submitTip),
              const SizedBox(height: 10),
            ],
          ],
          if (_tipped) ...[
            const Center(
              child: Text('شكراً — وصلت إكراميتك للسائق',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: T.emeraldDeep)),
            ),
            const SizedBox(height: 12),
          ],
          _goldButton('رحلة جديدة', _reset),
        ];
    }
  }

  // Destination choices: the landmarks live ONLY here, inside the
  // "إلى وين؟" field - they appear when the passenger taps the field
  // (focus) and filter while typing (owner spec 2026-11-18). Nothing
  // stands on the page at rest, and the GPS place is never a
  // destination. The pickup is always the GPS location (the old "من"
  // chips row is gone).
  List<Widget> _suggestionRows() {
    if (!_destFocus.hasFocus) return const [];
    final q = _destQuery;
    final pool = _allPlaces
        .where((lm) => lm != _gpsPlace && (q.isEmpty || placeMatches(lm.name, q)))
        .take(8)
        .toList();
    if (pool.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('ما لقينا حتى مكان بهذا الاسم — جرّب تضغط على الخريطة',
              style: TextStyle(fontSize: 12.5, color: T.danger)),
        ),
      ];
    }
    return [
      for (final lm in pool)
        InkWell(
          onTap: () => _pickDestination(lm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                const Icon(Icons.place, size: 19, color: T.goldDeep),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(lm.name,
                      style:  TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: S.text)),
                ),
                 Icon(Icons.north_west, size: 15, color: S.muted),
              ],
            ),
          ),
        ),
    ];
  }

  void _pickDestination(Landmark lm) {
    // The field is a pure search box (owner, 2026-11-20): a chosen
    // place NEVER sits in it as text - it shows in its own row.
    _destCtrl.clear();
    setState(() => _destQuery = '');
    FocusScope.of(context).unfocus();
    if (_sheetCtrl.isAttached) {
      _sheetCtrl.animateTo(0.55,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
    _chooseDropoff(lm);
  }

  Widget _goldButton(String label, VoidCallback onTap) {
    return SizedBox(
      height: 54,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: T.goldGradient,
          borderRadius: BorderRadius.circular(16),
        ),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: onTap,
          child: Text(label,
              style:  TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
        ),
      ),
    );
  }
}

// Pulsing live dot for the drivers counter pill.
class _PulseDot extends StatefulWidget {
  const _PulseDot();

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 1, end: 0.3).animate(_c),
      child: Container(
        width: 9,
        height: 9,
        decoration:
            const BoxDecoration(color: T.success, shape: BoxShape.circle),
      ),
    );
  }
}
