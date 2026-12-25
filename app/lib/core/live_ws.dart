import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api_client.dart';

/// WebSocket client for live driver positions (server: src/live.js).
/// Auth is the first frame; reconnects quietly — REST polling stays the
/// fallback, so a dead socket never breaks the ride flow.
///
/// Zombie-socket guard (owner field report 2026-11-25: the driver did
/// not appear to passengers until he toggled offline/online): a mobile
/// socket can die silently — no onDone, no onError — while publish()
/// keeps writing into the void and the server expires the position
/// after 30 s. The client now pings every 20 s ({type:'ping'} ->
/// {type:'pong'}) and a watchdog force-reconnects after 45 s without
/// ANY incoming frame. After every (re)auth it re-sends the ride watch
/// (watchers are per-socket on the server) and fires [onReady] so the
/// driver side can republish its last position at once instead of
/// waiting for the next GPS fix or the 15 s heartbeat.
class LiveWs {
  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  bool _closed = false;
  bool _opening = false;
  int? _watchRideId;
  DateTime _lastRxAt = DateTime.now();
  Timer? _pingTimer;
  Timer? _watchdogTimer;
  Timer? _reconnectTimer;

  /// Called after each successful (re)auth — republish / re-watch.
  void Function()? onReady;

  /// Called when the server pushes {type:'new_offer'} (551): the
  /// driver side fetches its offers immediately instead of waiting
  /// for the fallback poll. Absence of the push is tolerated — the
  /// poll keeps working exactly as before.
  void Function()? onNewOffer;

  final _locCtrl = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get driverLocations => _locCtrl.stream;
  bool get connected => _ch != null;

  void connect() {
    _closed = false;
    _startTimers();
    _open();
  }

  void _startTimers() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _send({'type': 'ping'});
    });
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_closed || _ch == null) return;
      if (DateTime.now().difference(_lastRxAt).inSeconds > 45) {
        _forceReconnect();
      }
    });
  }

  void _open() {
    if (_closed || _opening) return;
    _opening = true;
    try {
      // The socket follows kApiBase (2026-11-21): one endpoint to
      // repoint per environment, http->ws and https->wss.
      final wsBase = kApiBase
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      final ch = WebSocketChannel.connect(Uri.parse('$wsBase/ws'));
      _ch = ch;
      _lastRxAt = DateTime.now();
      _sub?.cancel();
      _sub = ch.stream.listen(
        (raw) {
          _lastRxAt = DateTime.now();
          try {
            final m = jsonDecode(raw as String) as Map<String, dynamic>;
            if (m['type'] == 'driver_loc') {
              _locCtrl.add(m);
            } else if (m['type'] == 'new_offer') {
              onNewOffer?.call();
            } else if (m['type'] == 'auth_ok') {
              final rid = _watchRideId;
              if (rid != null) _send({'type': 'watch', 'rideId': rid});
              onReady?.call();
            }
          } catch (_) {}
        },
        // Only the CURRENT channel may schedule a reconnect: a stale
        // channel's late onDone must not orphan its replacement.
        onDone: () {
          if (identical(_ch, ch)) _scheduleReconnect();
        },
        onError: (_) {
          if (identical(_ch, ch)) _scheduleReconnect();
        },
      );
      final token = api.accessToken;
      if (token != null) {
        ch.sink.add(jsonEncode({'type': 'auth', 'token': token}));
      }
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _opening = false;
    }
  }

  void _send(Map<String, dynamic> obj) {
    try {
      _ch?.sink.add(jsonEncode(obj));
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _ch = null;
    if (_closed) return;
    if (_reconnectTimer?.isActive == true) return;
    _reconnectTimer = Timer(const Duration(seconds: 3), _open);
  }

  void _forceReconnect() {
    _sub?.cancel();
    _sub = null;
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
    _lastRxAt = DateTime.now();
    _open();
  }

  void watch(int rideId) {
    _watchRideId = rideId;
    _send({'type': 'watch', 'rideId': rideId});
  }

  void publish(double lat, double lng, {double? speedMs}) {
    _send({
      'type': 'loc',
      'lat': lat,
      'lng': lng,
      if (speedMs != null && speedMs >= 0) 'speed': speedMs,
    });
  }

  void close() {
    _closed = true;
    _pingTimer?.cancel();
    _watchdogTimer?.cancel();
    _reconnectTimer?.cancel();
    _sub?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
  }
}
