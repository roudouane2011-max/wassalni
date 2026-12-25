import 'dart:async';
import '../widgets/glass.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:geolocator/geolocator.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';

/// «السياقة الذهبية» (engagement plan idea 8, 2026-11-26): an
/// endless lane-dodger drawn entirely with CustomPainter - zero
/// assets, zero engine. Drag to steer the gold car, dodge traffic,
/// collect coins, 75 seconds a run. The run itself works offline;
/// points (250 score = 1 point, shared 10/day games cap) need the
/// server session, whose plausibility checks live in games.js.
/// Safety rules from the plan: a real GPS speed over 3 m/s ends the
/// run instantly («ما تلعبش وانت تسوق»), and the admin holds a
/// server kill-switch (features.drive_game).
class _Car {
  double x;
  double y;
  double vy;
  Color color;
  _Car(this.x, this.y, this.vy, this.color);
}

class _Coin {
  double x;
  double y;
  _Coin(this.x, this.y);
}

class _World {
  double w = 0, h = 0;
  double roadLeft = 0, roadW = 0, laneW = 0;
  double px = 0, targetX = 0;
  double speed = 250, dash = 0, distPx = 0;
  int coinsGot = 0;
  bool crashed = false;
  bool liteFx = false;
  final List<_Car> cars = [];
  final List<_Coin> coins = [];

  double get carW => laneW * 0.60;
  double get carH => carW * 1.85;
  double get playerY => h * 0.74;
  int get score => (distPx / 12).floor() + coinsGot * 25;
  double laneCenter(int i) => roadLeft + laneW * (i + 0.5);
}

const _runSeconds = 75;

class DriveGameScreen extends StatefulWidget {
  const DriveGameScreen({super.key});

  @override
  State<DriveGameScreen> createState() => _DriveGameScreenState();
}

class _DriveGameScreenState extends State<DriveGameScreen>
    with SingleTickerProviderStateMixin {
  String _phase = 'intro'; // intro | countdown | playing | over
  bool _busy = false;
  bool _enabled = true;
  bool _offline = false;
  String? _error;
  int _remaining = 10;
  List<dynamic> _board = [];

  final _World _world = _World();
  final ValueNotifier<int> _frame = ValueNotifier(0);
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _timeLeft = _runSeconds.toDouble();
  double _spawnIn = 0.6;
  double _coinIn = 2.2;
  int _countdown = 3;
  Timer? _cdTimer;
  final math.Random _rng = math.Random();
  int? _sessionId;
  DateTime? _runStart;
  StreamSubscription<Position>? _gpsSub;
  double _dtEma = 16;
  bool _overByCrash = false;
  bool _overByMovement = false;
  int? _pointsAwarded;
  bool _paused = false;

  static const _trafficColors = [
    Color(0xFFD8DCE2),
    Color(0xFF8FA3BF),
    Color(0xFFB0655A),
    Color(0xFF7D8C74),
    Color(0xFFC2B280),
  ];

  @override
  void initState() {
    super.initState();
    _loadIntro();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _cdTimer?.cancel();
    _gpsSub?.cancel();
    _frame.dispose();
    super.dispose();
  }

  Future<void> _loadIntro() async {
    try {
      final t = await getGameToday();
      final b = await getLeaderboard('drive');
      if (!mounted) return;
      setState(() {
        _remaining = (t['remaining'] as num?)?.toInt() ?? 0;
        _enabled = t['driveEnabled'] != false;
        _board = (b['board'] as List?) ?? [];
      });
    } catch (_) {
      // intro still renders; starting surfaces real errors
    }
  }

  // --- run lifecycle -------------------------------------------------

  Future<void> _startRun() async {
    setState(() {
      _busy = true;
      _error = null;
      _offline = false;
    });
    int? sid;
    try {
      final s = await startDrive();
      sid = (s['sessionId'] as num).toInt();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _busy = false;
          if (e.code == 'GAME_DISABLED') _enabled = false;
        });
      }
      return;
    } catch (_) {
      _offline = true; // no connection: play without points
    }
    if (!mounted) return;
    _sessionId = sid;
    _resetWorld();
    setState(() {
      _phase = 'countdown';
      _countdown = 3;
      _busy = false;
    });
    _cdTimer?.cancel();
    _cdTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_countdown <= 1) {
        t.cancel();
        _beginPlay();
      } else {
        setState(() => _countdown--);
      }
    });
  }

  void _resetWorld() {
    final w = _world;
    w.cars.clear();
    w.coins.clear();
    w.speed = 250;
    w.dash = 0;
    w.distPx = 0;
    w.coinsGot = 0;
    w.crashed = false;
    w.liteFx = false;
    if (w.w > 0) {
      w.px = w.laneCenter(1);
      w.targetX = w.px;
    }
    _timeLeft = _runSeconds.toDouble();
    _spawnIn = 0.7;
    _coinIn = 2.0;
    _dtEma = 16;
    _overByCrash = false;
    _overByMovement = false;
    _pointsAwarded = null;
    _paused = false;
  }

  void _beginPlay() {
    _runStart = DateTime.now();
    _last = Duration.zero;
    _ticker?.dispose();
    _ticker = createTicker(_onTick)..start();
    _watchMovement();
    setState(() => _phase = 'playing');
  }

  Future<void> _watchMovement() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always &&
          perm != LocationPermission.whileInUse) return;
      _gpsSub?.cancel();
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 5),
      ).listen((p) {
        if (p.speed > 3 && _phase == 'playing' && !_paused) {
          _overByMovement = true;
          _endRun();
        }
      }, onError: (_) {});
    } catch (_) {
      // no permission, no lock - the run simply is not watched
    }
  }

  void _onTick(Duration elapsed) {
    if (_paused || _phase != 'playing') return;
    final dtMs = _last == Duration.zero
        ? 16.0
        : (elapsed - _last).inMicroseconds / 1000.0;
    _last = elapsed;
    final dt = (dtMs / 1000.0).clamp(0.001, 0.05);
    _dtEma = _dtEma * 0.95 + dtMs * 0.05;
    if (_dtEma > 26) _world.liteFx = true;

    final w = _world;
    _timeLeft -= dt;
    if (_timeLeft <= 0) {
      _timeLeft = 0;
      _endRun();
      return;
    }
    w.speed = math.min(540, w.speed + 5 * dt);
    w.dash = (w.dash + w.speed * dt) % 48;
    w.distPx += w.speed * dt;
    // steer: glide toward the finger
    w.px += (w.targetX - w.px) * math.min(1, dt * 10);
    final minX = w.roadLeft + w.carW / 2 + 2;
    final maxX = w.roadLeft + w.roadW - w.carW / 2 - 2;
    w.px = w.px.clamp(minX, maxX);

    // traffic
    _spawnIn -= dt;
    if (_spawnIn <= 0) {
      _spawnIn = 0.85 + _rng.nextDouble() * 0.6;
      _spawnCar();
    }
    for (final c in w.cars) {
      c.y += c.vy * dt + w.speed * 0.35 * dt;
    }
    w.cars.removeWhere((c) => c.y > w.h + w.carH * 1.6);
    // coins
    _coinIn -= dt;
    if (_coinIn <= 0) {
      _coinIn = 1.6 + _rng.nextDouble() * 2.2;
      w.coins.add(_Coin(w.laneCenter(_rng.nextInt(3)), -30));
    }
    for (final c in w.coins) {
      c.y += w.speed * dt;
    }
    w.coins.removeWhere((c) => c.y > w.h + 40);

    // collisions + pickups
    final pr = Rect.fromCenter(
        center: Offset(w.px, w.playerY + w.carH / 2),
        width: w.carW * 0.74,
        height: w.carH * 0.86);
    for (final c in w.cars) {
      final cr = Rect.fromLTWH(
          c.x - w.carW * 0.37, c.y, w.carW * 0.74, w.carH * 0.86);
      if (pr.overlaps(cr)) {
        w.crashed = true;
        _overByCrash = true;
        _endRun();
        return;
      }
    }
    w.coins.removeWhere((c) {
      final hit = (c.x - w.px).abs() < w.carW * 0.62 &&
          (c.y - (w.playerY + w.carH / 2)).abs() < w.carH * 0.55;
      if (hit) w.coinsGot++;
      return hit;
    });
    _frame.value++;
    if (mounted) setState(() {});
  }

  void _spawnCar() {
    final w = _world;
    final lane = _rng.nextInt(3);
    final x = w.laneCenter(lane);
    // never wall off the road: skip if both other lanes are busy
    // near the top at the same time
    final nearTop = w.cars.where((c) => c.y < 170).toList();
    if (nearTop.length >= 2) return;
    if (nearTop.any((c) => (c.x - x).abs() < 4)) return;
    w.cars.add(_Car(x, -w.carH * 1.4, 60 + _rng.nextDouble() * 90,
        _trafficColors[_rng.nextInt(_trafficColors.length)]));
  }

  Future<void> _endRun() async {
    _ticker?.stop();
    _gpsSub?.cancel();
    final score = _world.score;
    final durationMs = _runStart == null
        ? 0
        : DateTime.now().difference(_runStart!).inMilliseconds;
    if (!mounted) return;
    setState(() => _phase = 'over');
    if (_sessionId != null && !_overByMovement) {
      try {
        final r = await finishDrive(
            _sessionId!, score, math.max(4000, durationMs));
        if (mounted) {
          setState(() =>
              _pointsAwarded = (r['pointsAwarded'] as num?)?.toInt());
        }
      } catch (_) {
        // score stands without points (server rejected or offline)
      }
    }
    try {
      final b = await getLeaderboard('drive');
      if (mounted) {
        setState(() => _board = (b['board'] as List?) ?? _board);
      }
    } catch (_) {
      // board refresh is best-effort on the game-over screen
    }
    _loadIntro();
  }

  void _togglePause() {
    if (_phase != 'playing') return;
    setState(() => _paused = !_paused);
    _last = Duration.zero;
  }

  // --- UI ------------------------------------------------------------

  Widget _boardList() {
    if (_board.isEmpty) {
      return Text('لا نتائج هذا الأسبوع بعد — كون أول واحد',
          style: TextStyle(fontSize: 13.5, color: S.muted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final raw in _board)
          Builder(builder: (_) {
            final b = (raw as Map).cast<String, dynamic>();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text('#${b['rank']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, color: T.goldDeep)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(b['name']?.toString() ?? '',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: S.text)),
                  ),
                  Text('${b['best']}',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _intro() => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: S.card,
              borderRadius: BorderRadius.circular(24),
              boxShadow: S.shadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.directions_car,
                        color: T.goldDeep, size: 26),
                    const SizedBox(width: 10),
                    Text('السياقة الذهبية',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                    'اسحب بصبعك وبدّل الحارات، تفادى السيارات واجمع العملات الذهبية (+25). الجولة 75 ثانية، وكل 250 في النتيجة = نقطة — مازالك حتى $_remaining نقطة اليوم (السقف 10 بين اللعبتين).',
                    style:
                        TextStyle(fontSize: 14, color: S.text, height: 1.5)),
                const SizedBox(height: 8),
                Text(
                    '⚠️ اللعبة تتوقف وحدها إذا تحركت بالصح (GPS) — ما تلعبش وانت تسوق.',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: S.muted)),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      style: const TextStyle(
                          color: T.danger,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700)),
                ],
                const SizedBox(height: 14),
                if (!_enabled)
                  Text('اللعبة موقوفة مؤقتاً من الإدارة',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: S.muted))
                else
                  Container(
                    decoration: BoxDecoration(
                        gradient: T.goldGradient,
                        borderRadius: BorderRadius.circular(14)),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : _startRun,
                      child: Text('ابدأ الجولة',
                          style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('🏆 أفضل نتائج الأسبوع',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: S.card,
              borderRadius: BorderRadius.circular(20),
              boxShadow: S.shadow,
            ),
            child: _boardList(),
          ),
        ],
      );

  Widget _playArea() => LayoutBuilder(builder: (context, box) {
        final w = _world;
        if (w.w != box.maxWidth || w.h != box.maxHeight) {
          w.w = box.maxWidth;
          w.h = box.maxHeight;
          w.roadW = math.min(w.w * 0.84, 400);
          w.roadLeft = (w.w - w.roadW) / 2;
          w.laneW = w.roadW / 3;
          if (_phase == 'intro' || _phase == 'countdown') {
            w.px = w.laneCenter(1);
            w.targetX = w.px;
          }
        }
        return GestureDetector(
          onPanDown: (d) => w.targetX = d.localPosition.dx,
          onPanUpdate: (d) => w.targetX = d.localPosition.dx,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                    painter: _RoadPainter(w, repaint: _frame)),
              ),
              // HUD
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    _hudChip('⏱ ${_timeLeft.ceil()} ث'),
                    const SizedBox(width: 8),
                    _hudChip('النتيجة ${_world.score}'),
                    const SizedBox(width: 8),
                    _hudChip('🪙 ${_world.coinsGot}'),
                    const Spacer(),
                    IconButton(
                      onPressed: _togglePause,
                      icon: Icon(_paused ? Icons.play_arrow : Icons.pause,
                          color: Colors.white),
                      style: IconButton.styleFrom(
                          backgroundColor: Colors.black45),
                    ),
                  ],
                ),
              ),
              if (_offline)
                Positioned(
                  top: 58,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(10)),
                      child: const Text('بلا اتصال — تلعب بلا نقاط',
                          style: TextStyle(
                              color: Colors.white, fontSize: 12)),
                    ),
                  ),
                ),
              if (_phase == 'countdown')
                Center(
                  child: Text('$_countdown',
                      style: const TextStyle(
                          fontSize: 84,
                          fontWeight: FontWeight.w900,
                          color: T.gold)),
                ),
              if (_paused)
                Positioned.fill(
                  child: Container(
                    color: Colors.black54,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('وقفة',
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white)),
                          const SizedBox(height: 14),
                          ElevatedButton(
                            onPressed: _togglePause,
                            child: const Text('كمّل',
                                style:
                                    TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          TextButton(
                            onPressed: () {
                              _paused = false;
                              _endRun();
                            },
                            child: const Text('انهي الجولة',
                                style: TextStyle(color: Colors.white70)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      });

  Widget _hudChip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
            color: Colors.black45, borderRadius: BorderRadius.circular(12)),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w800)),
      );

  Widget _over() => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: S.card,
              borderRadius: BorderRadius.circular(24),
              boxShadow: S.shadow,
            ),
            child: Column(
              children: [
                Icon(
                    _overByMovement
                        ? Icons.directions_run
                        : _overByCrash
                            ? Icons.car_crash
                            : Icons.flag,
                    color: T.goldDeep,
                    size: 44),
                const SizedBox(height: 10),
                Text(
                    _overByMovement
                        ? 'اللعبة توقفت — راك تتحرك بالصح'
                        : _overByCrash
                            ? 'اصطدمت!'
                            : 'كملت الجولة!',
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
                const SizedBox(height: 8),
                Text('النتيجة: ${_world.score} • عملات: ${_world.coinsGot}',
                    style: TextStyle(fontSize: 15, color: S.text)),
                const SizedBox(height: 6),
                Text(
                    _overByMovement
                        ? 'السلامة قبل اللعب — النتيجة ما تحسبتش'
                        : _offline
                            ? 'لعبت بلا اتصال — النقاط تحتاج اتصال'
                            : _pointsAwarded != null && _pointsAwarded! > 0
                                ? 'ربحت $_pointsAwarded نقطة 🎉'
                                : 'النقاط تجي من 250 في النتيجة',
                    style: TextStyle(fontSize: 13.5, color: S.muted)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('رجوع للخريطة',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: T.gold,
                          foregroundColor: S.text,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _busy ? null : _startRun,
                        child: const Text('جولة أخرى',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('🏆 أفضل نتائج الأسبوع',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: S.card,
              borderRadius: BorderRadius.circular(20),
              boxShadow: S.shadow,
            ),
            child: _boardList(),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'السياقة الذهبية'),
      body: _phase == 'intro'
          ? _intro()
          : _phase == 'over'
              ? _over()
              : _playArea(),
    );
  }
}

/// The whole scene, vector-drawn: dark roadside, asphalt with gold
/// edges, scrolling dashes, simple car shapes (the player's is the
/// brand gold), coins as gold discs. liteFx drops the roadside
/// texture when frames run long (30 fps fallback).
class _RoadPainter extends CustomPainter {
  final _World w;
  _RoadPainter(this.w, {required Listenable repaint})
      : super(repaint: repaint);

  void _car(Canvas canvas, double cx, double top, Color body,
      {bool gold = false}) {
    final cw = w.carW;
    final ch = w.carH;
    final rect = Rect.fromLTWH(cx - cw / 2, top, cw, ch);
    // wheels
    final wheel = Paint()..color = const Color(0xFF101216);
    final ww = cw * 0.13;
    final wh = ch * 0.16;
    for (final dx in [-cw / 2 - ww * 0.4, cw / 2 - ww * 0.6]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(cx + dx, top + ch * 0.10, ww, wh),
              const Radius.circular(3)),
          wheel);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(cx + dx, top + ch * 0.72, ww, wh),
              const Radius.circular(3)),
          wheel);
    }
    // body
    final paint = Paint();
    if (gold) {
      paint.shader = const LinearGradient(
        colors: [Color(0xFFFFCE3D), Color(0xFFD99A00)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(rect);
    } else {
      paint.color = body;
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(cw * 0.24)), paint);
    // windshield + rear window
    final glass = Paint()..color = const Color(0xFF1B2530);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - cw * 0.36, top + ch * 0.20, cw * 0.72,
                ch * 0.17),
            const Radius.circular(6)),
        glass);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - cw * 0.36, top + ch * 0.62, cw * 0.72,
                ch * 0.13),
            const Radius.circular(6)),
        glass);
    // lights: headlights up (front), red tails down
    final head = Paint()..color = const Color(0xFFFFF6C9);
    final tail = Paint()..color = const Color(0xFFE5484D);
    for (final s in [-1.0, 1.0]) {
      canvas.drawCircle(
          Offset(cx + s * cw * 0.32, top + ch * 0.05), cw * 0.07, head);
      canvas.drawCircle(
          Offset(cx + s * cw * 0.32, top + ch * 0.95), cw * 0.06, tail);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // roadside
    canvas.drawRect(Offset.zero & size,
        Paint()..color = const Color(0xFF1C2620));
    if (!w.liteFx) {
      final dot = Paint()..color = const Color(0xFF27362C);
      for (var i = 0; i < 14; i++) {
        final y = ((i * 173.0 + w.dash * 6) % (size.height + 60)) - 30;
        canvas.drawCircle(Offset(18 + (i % 3) * 9, y), 7, dot);
        canvas.drawCircle(
            Offset(size.width - 18 - (i % 3) * 9, y + 40), 7, dot);
      }
    }
    // asphalt
    final road = Rect.fromLTWH(w.roadLeft, 0, w.roadW, size.height);
    canvas.drawRect(road, Paint()..color = const Color(0xFF2E3238));
    // gold edges
    final edge = Paint()
      ..color = T.gold
      ..strokeWidth = 3;
    canvas.drawLine(
        Offset(w.roadLeft + 2, 0), Offset(w.roadLeft + 2, size.height), edge);
    canvas.drawLine(Offset(w.roadLeft + w.roadW - 2, 0),
        Offset(w.roadLeft + w.roadW - 2, size.height), edge);
    // lane dashes
    final dashPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 4;
    for (var lane = 1; lane <= 2; lane++) {
      final x = w.roadLeft + w.laneW * lane;
      for (var y = -48.0 + w.dash; y < size.height; y += 48) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 26), dashPaint);
      }
    }
    // coins
    for (final c in w.coins) {
      canvas.drawCircle(
          Offset(c.x, c.y), 13, Paint()..color = T.gold);
      canvas.drawCircle(Offset(c.x, c.y), 8.5,
          Paint()..color = const Color(0xFFFFE082));
    }
    // traffic
    for (final c in w.cars) {
      _car(canvas, c.x, c.y, c.color);
    }
    // player
    _car(canvas, w.px, w.playerY, T.gold, gold: true);
  }

  @override
  bool shouldRepaint(covariant _RoadPainter oldDelegate) => true;
}
